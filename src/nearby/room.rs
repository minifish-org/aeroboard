//! Match selection and lifetimes for a single Nearby activity. Until both
//! players confirm, discovery results are candidates, never trusted contacts.
use std::time::{Duration, Instant};

use anyhow::{Context, Result, ensure};
use crossbeam_channel::{Receiver, tick};

use super::{Callback, Event, Link, Radio};
use crate::{
    game::{Match, Step},
    pairing::{Peer, Secret},
    protocol::{Message, Packet, Phase, Session},
    store::Store,
};

// In the physical iPhone/Mac run the direct route vanished after just
// 2.1–2.6 s of inactivity. Use the existing worker timer, not another thread.
const TICK: Duration = Duration::from_secs(1);

struct Pending {
    step: Step,
    sent: Instant,
    retried: bool,
}

#[derive(Debug, PartialEq, Eq)]
enum Maintenance {
    Wait,
    Ping,
    Retry,
    Reconnect,
}

fn maintenance(
    silent: Duration,
    path_down: Option<Duration>,
    pending: Option<(Duration, bool)>,
) -> Maintenance {
    if silent >= Duration::from_secs(5) {
        return Maintenance::Reconnect;
    }
    if let Some(down) = path_down {
        // Don't send on a known bad route. A short handover can recover
        // before the next check without losing the TLS session.
        return if down >= Duration::from_millis(250) {
            Maintenance::Reconnect
        } else {
            Maintenance::Wait
        };
    }
    if let Some((age, retried)) = pending {
        if age >= Duration::from_secs(4) {
            return Maintenance::Reconnect;
        }
        if !retried && age >= TICK {
            return Maintenance::Retry;
        }
    }
    // Recent incoming traffic (including the other player's ping) already
    // exercised the path. A skipped tick leaves at most ~1.5 s between probes.
    if silent < TICK / 2 {
        Maintenance::Wait
    } else {
        Maintenance::Ping
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    Browsing {
        me: Peer,
        players: Vec<Peer>,
    },
    Contacting(Peer),
    Comparing {
        peer: Peer,
        code: String,
        incoming: bool,
        confirmed: bool,
    },
    Reconnecting,
    Synchronizing,
    Connected(Phase),
    Paused,
}

pub struct Room {
    radio: Radio,
    key: Secret,
    resuming: bool,
    chosen: Option<(Link, Peer)>,
    session: Option<Session>,
    code: String,
    started: Instant,
    last_read: Instant,
    path_down: Option<Instant>,
    retry: Option<Pending>,
    pub clock: Receiver<Instant>,
}

#[derive(PartialEq, Eq)]
pub enum Progress {
    Stay,
    Interrupted,
}

impl Room {
    pub fn start(saved: Option<&Match>) -> Result<Self> {
        let (key, pin) = if let Some(game) = saved {
            (
                game.key().context("Offline game")?.clone(),
                Some(game.setup().pin(game.us().other())?),
            )
        } else {
            (Secret::generate()?, None)
        };
        let radio = Radio::start(key.clone(), pin)?;
        let now = Instant::now();
        Ok(Self {
            radio,
            key,
            resuming: saved.is_some(),
            chosen: None,
            session: None,
            code: String::new(),
            started: now,
            last_read: now,
            path_down: None,
            retry: None,
            clock: tick(TICK),
        })
    }

    pub fn inbox(&self) -> &Receiver<Callback> {
        self.radio.inbox()
    }

    pub fn status(&self) -> Status {
        if self.path_down.is_some() && self.was_playing() {
            return Status::Reconnecting;
        }
        let Some((_, peer)) = self.chosen else {
            return if self.resuming {
                Status::Reconnecting
            } else {
                Status::Browsing {
                    me: self.radio.me(),
                    players: self.radio.peers(),
                }
            };
        };
        match self.session.as_ref().map(Session::phase) {
            Some(Phase::Verify {
                incoming,
                confirmed,
            }) => Status::Comparing {
                peer,
                code: self.code.clone(),
                incoming,
                confirmed,
            },
            Some(Phase::Starting | Phase::Recovering) => Status::Synchronizing,
            Some(phase @ (Phase::Playing | Phase::Offered | Phase::Offering)) => {
                Status::Connected(phase)
            }
            _ if self.resuming => Status::Reconnecting,
            _ => Status::Contacting(peer),
        }
    }

    pub fn playing(&self) -> bool {
        self.path_down.is_none() && self.was_playing()
    }

    pub(crate) fn was_playing(&self) -> bool {
        self.session
            .as_ref()
            .is_some_and(|s| s.phase() == Phase::Playing)
    }

    pub fn invite(&mut self, peer: Peer) -> Result<()> {
        if self.chosen.is_none() {
            self.chosen = Some((self.radio.dial(peer)?, peer));
            self.last_read = Instant::now();
        }
        Ok(())
    }

    fn session(&mut self) -> Result<&mut Session> {
        self.session.as_mut().context("No connection")
    }
    fn send(&mut self, message: Message) -> Result<()> {
        let (link, _) = self.chosen.context("No player selected")?;
        self.radio.send(link, &Packet::from(message))
    }

    pub fn confirm(&mut self, code: &str, store: &Store, game: &mut Option<Match>) -> Result<()> {
        // A queued button press from a superseded connection cannot approve
        // the replacement channel even if both players have the same alias.
        if self.code != code
            || !matches!(
                self.status(),
                Status::Comparing {
                    confirmed: false,
                    ..
                }
            )
        {
            return Ok(());
        }
        for message in self.session()?.confirm(store, game)? {
            self.send(message)?;
        }
        self.lock_if_paired();
        Ok(())
    }

    fn lock_if_paired(&mut self) {
        if let Some((link, _)) = self.chosen
            && self
                .session
                .as_ref()
                .is_some_and(|s| matches!(s.phase(), Phase::Starting | Phase::Playing))
        {
            self.radio.exclusive(link);
        }
    }

    pub fn rematch(&mut self, store: &Store, game: &mut Option<Match>) -> Result<()> {
        let message = self.session()?.rematch(store, game)?;
        self.started = Instant::now();
        self.send(message)
    }
    pub fn decline_rematch(&mut self) -> Result<()> {
        let message = self.session()?.decline_rematch()?;
        self.send(message)
    }
    pub fn leave(&mut self) {
        let _ = self.send(if matches!(self.status(), Status::Comparing { .. }) {
            Message::Decline
        } else {
            Message::Leave
        });
    }

    pub fn action(&mut self, step: Step) -> Result<()> {
        ensure!(self.playing(), "Game is paused");
        self.retry = Some(Pending {
            step: step.clone(),
            sent: Instant::now(),
            retried: false,
        });
        self.send(Message::Action(step))
    }

    pub fn input(
        &mut self,
        input: Callback,
        store: &Store,
        game: &mut Option<Match>,
    ) -> Result<Progress> {
        for event in self.radio.handle::<Packet>(input)? {
            match event {
                Event::Problem(message) => anyhow::bail!(message),
                Event::Peers => {}
                Event::Viability(id, viable) if self.selected(id) => {
                    if viable {
                        self.path_down = None;
                    } else {
                        self.path_down.get_or_insert_with(Instant::now);
                    }
                }
                Event::Lost(id, reason) if self.selected(id) => {
                    if self.seeking_opponent() {
                        self.reset_dial();
                        continue;
                    }
                    if game.is_some() {
                        return Ok(Progress::Interrupted);
                    }
                    anyhow::bail!("Invitation ended. {reason}")
                }
                Event::Secured {
                    link,
                    peer,
                    pin,
                    code,
                    outgoing,
                } => {
                    if let Some((old, chosen)) = self.chosen
                        && old != link
                    {
                        // Incoming during a simultaneous outbound invitation.
                        // Never let another peer displace a selection.
                        if peer != chosen
                            || outgoing
                            || self.session.as_ref().is_some_and(|s| {
                                !matches!(
                                    s.phase(),
                                    Phase::Verify {
                                        incoming: false,
                                        ..
                                    }
                                )
                            })
                        {
                            self.radio.close(link);
                            continue;
                        }
                        if self.radio.me().prefers_outgoing(peer) {
                            // Ignore the losing stream. Closing it here can
                            // reach the other player before our winning TLS
                            // handshake does. They close it when switching
                            // below, or exclusive() does so after pairing.
                            continue;
                        }
                        self.radio.close(old);
                    }
                    if outgoing && !self.selected(link) {
                        self.radio.close(link);
                        continue;
                    }
                    self.chosen = Some((link, peer));
                    self.code = code;
                    self.path_down = None;
                    self.last_read = Instant::now();
                    if !self.resuming {
                        self.started = self.last_read;
                    }
                    let (session, first) =
                        Session::open(self.key.clone(), pin, outgoing, game.as_ref())?;
                    self.session = Some(session);
                    if let Some(message) = first {
                        self.send(message)?;
                    }
                    self.lock_if_paired();
                }
                Event::Message(id, packet) if self.selected(id) => {
                    self.last_read = Instant::now();
                    let reply = self.session()?.receive(store, game, packet)?;
                    if let Some(message) = reply {
                        self.send(message)?;
                    }
                    if game.as_ref().is_some_and(|g| !g.pending()) {
                        self.retry = None;
                    }
                    self.lock_if_paired();
                }
                _ => {}
            }
        }
        Ok(Progress::Stay)
    }

    fn selected(&self, id: Link) -> bool {
        self.chosen.is_some_and(|(chosen, _)| chosen == id)
    }

    // Bonjour updates are asynchronous. The first peer to rediscover the
    // other may finish client TLS before the listener has a matching entry.
    // Keep the same advertisement and retry until we receive a valid
    // authenticated history. Invalid histories still fail immediately.
    fn seeking_opponent(&self) -> bool {
        self.resuming
            && self
                .session
                .as_ref()
                .is_none_or(|s| s.phase() == Phase::Recovering)
    }

    fn reset_dial(&mut self) {
        if let Some((link, _)) = self.chosen.take() {
            self.radio.close(link);
        }
        self.session = None;
        self.path_down = None;
        self.code.clear();
    }

    pub fn tick(&mut self) -> Result<Progress> {
        for expired in self.radio.expired() {
            if self.selected(expired) {
                if self.seeking_opponent() {
                    self.reset_dial();
                    continue;
                }
                return Ok(Progress::Interrupted);
            }
        }
        if self.seeking_opponent() {
            ensure!(
                self.started.elapsed() < Duration::from_secs(45),
                "Opponent not found. Open the same save on both devices."
            );
            if self.last_read.elapsed() >= Duration::from_secs(12) {
                self.reset_dial();
            }
        }
        if self.chosen.is_none() {
            if self.resuming {
                // Only one side dials a reconnect. Give the other browser a
                // chance to discover our ephemeral key before mutual TLS.
                if let Some(peer) = self
                    .radio
                    .peers()
                    .into_iter()
                    .find(|p| self.radio.me().prefers_outgoing(*p))
                {
                    self.invite(peer)?;
                }
            }
            return Ok(Progress::Stay);
        }
        let Some(session) = &self.session else {
            return Ok(Progress::Stay);
        };
        if matches!(
            session.phase(),
            Phase::Verify { .. } | Phase::AwaitInvite | Phase::Starting | Phase::Recovering
        ) {
            ensure!(
                self.started.elapsed() < Duration::from_secs(90),
                "Invitation or sync timed out"
            );
        }
        let pending = self.retry.as_ref().map(|p| (p.sent.elapsed(), p.retried));
        match maintenance(
            self.last_read.elapsed(),
            self.path_down.map(|t| t.elapsed()),
            pending,
        ) {
            Maintenance::Wait => {}
            Maintenance::Ping => self.send(Message::Ping)?,
            Maintenance::Retry => {
                let pending = self.retry.as_mut().expect("waiting for receipt");
                pending.retried = true;
                let step = pending.step.clone();
                self.send(Message::Action(step))?;
            }
            Maintenance::Reconnect if self.seeking_opponent() => self.reset_dial(),
            Maintenance::Reconnect => {
                return Ok(Progress::Interrupted);
            }
        }
        Ok(Progress::Stay)
    }
}

#[cfg(test)]
mod tests {
    use super::{Maintenance::*, *};
    use std::time::Duration as D;

    #[test]
    fn heartbeat_covers_the_shortest_observed_idle_window() {
        // Let the last peer packet land anywhere between two worker ticks.
        // Even a peer using the original six-second cadence gets a timely ping.
        for offset in 0..1000 {
            let idle = D::from_millis(offset);
            let delay = match maintenance(idle, None, None) {
                Ping => D::ZERO,
                Wait => {
                    assert_eq!(maintenance(idle + TICK, None, None), Ping);
                    TICK
                }
                other => panic!("unexpected {other:?}"),
            };
            assert!(idle + delay <= D::from_millis(1500));
        }
        assert_eq!(maintenance(D::ZERO, None, None), Wait);
    }

    #[test]
    fn path_loss_blocks_retransmits_and_allows_a_brief_handover() {
        let pending = Some((TICK, false));
        assert_eq!(maintenance(TICK, Some(D::ZERO), pending), Wait);
        assert_eq!(maintenance(TICK, Some(D::from_millis(249)), pending), Wait);
        assert_eq!(maintenance(TICK, None, pending), Retry);
        assert_eq!(
            maintenance(TICK, Some(D::from_millis(250)), pending),
            Reconnect
        );
        assert_eq!(maintenance(TICK, Some(TICK), None), Reconnect);
    }

    #[test]
    fn missing_receipt_and_total_silence_have_separate_deadlines() {
        // Pongs cannot acknowledge a move or extend its retry budget.
        let pending = |age, retried| maintenance(D::ZERO, None, Some((D::from_secs(age), retried)));
        assert_eq!(pending(0, false), Wait);
        assert_eq!(pending(1, false), Retry);
        assert_eq!(pending(2, true), Wait);
        assert_eq!(pending(4, true), Reconnect);
        assert_eq!(pending(5, false), Reconnect);
        assert_eq!(maintenance(D::from_secs(4), None, None), Ping);
        assert_eq!(maintenance(D::from_secs(5), None, None), Reconnect);
    }

    #[test]
    #[ignore = "starts Bonjour and a pair of local Network.framework connections"]
    fn idle_session_and_path_changes() -> Result<()> {
        use crate::{game::Setup, rules::Side};

        let dir = tempfile::tempdir()?;
        let black = Secret::generate()?;
        let white = Secret::generate()?;
        let pins = [black.pin()?, white.pin()?];
        let setup = Setup::new(Some(pins))?;
        let start = |name: &str, us, key, peer| -> Result<_> {
            let store = Store::new(dir.path().join(name));
            let game = Match::shared(setup, us, key, peer)?;
            store.create(&game)?;
            Ok((Room::start(Some(&game))?, store, Some(game)))
        };
        let mut pair = [
            start("black", Side::Black, black, pins[1])?,
            start("white", Side::White, white, pins[0])?,
        ];
        fn connected_for(pair: &mut [(Room, Store, Option<Match>)], idle: D) -> Result<D> {
            let deadline = Instant::now() + D::from_secs(30);
            let mut connected = None;
            let mut longest_gap = D::ZERO;
            loop {
                ensure!(Instant::now() < deadline, "Local pairing timed out");
                for (room, store, game) in pair.iter_mut() {
                    while let Ok(event) = room.inbox().try_recv() {
                        ensure!(room.input(event, store, game)? == Progress::Stay);
                    }
                    if room.clock.try_recv().is_ok() {
                        ensure!(room.tick()? == Progress::Stay);
                    }
                }
                if pair.iter().all(|(room, _, _)| room.playing()) {
                    for (room, _, _) in pair.iter() {
                        longest_gap = longest_gap.max(room.last_read.elapsed());
                    }
                    if connected.get_or_insert_with(Instant::now).elapsed() >= idle {
                        return Ok(longest_gap);
                    }
                }
                std::thread::sleep(D::from_millis(10));
            }
        }

        let longest_gap = connected_for(&mut pair, D::from_secs(8))?;
        println!("Longest quiet interval during eight seconds of play: {longest_gap:?}");
        assert!(longest_gap < D::from_secs(2));

        let (room, store, game) = &mut pair[0];
        let link = room.chosen.unwrap().0;
        room.input(Callback::Viability(link + 1, false), store, game)?;
        assert!(room.playing());
        room.input(Callback::Viability(link, false), store, game)?;
        assert!(!room.playing() && room.was_playing());
        assert_eq!(room.status(), Status::Reconnecting);
        room.input(Callback::Viability(link, true), store, game)?;
        assert!(room.playing());

        // Drop the path after the local save and before White processes C4.
        // Neither a missing receipt nor a redial may lose or duplicate it.
        let step = store.update(game.as_mut().unwrap(), |m| {
            m.play(crate::rules::Action::Place(26))
        })?;
        room.action(step)?;
        room.input(Callback::Viability(link, false), store, game)?;
        room.path_down = Some(Instant::now() - TICK);
        assert!(room.tick()? == Progress::Interrupted);
        assert!(store.load(setup.id)?.pending());
        assert!(pair[1].1.load(setup.id)?.log().is_empty());
        for (room, store, game) in &mut pair {
            *game = Some(store.load(setup.id)?);
            *room = Room::start(game.as_ref())?;
        }
        connected_for(&mut pair, D::ZERO)?;
        let black = pair[0].1.load(setup.id)?;
        let white = pair[1].1.load(setup.id)?;
        assert_eq!(black.history()?, white.history()?);
        assert_eq!(black.confirmed(), 1);
        assert_eq!(black.log().len(), 1);
        Ok(())
    }
}
