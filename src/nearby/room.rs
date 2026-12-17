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
    last_ping: Instant,
    retry: Option<(Step, Instant, u8)>,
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
            last_ping: now,
            retry: None,
            clock: tick(Duration::from_secs(1)),
        })
    }

    pub fn inbox(&self) -> &Receiver<Callback> {
        self.radio.inbox()
    }

    pub fn status(&self) -> Status {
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
        self.retry = Some((step.clone(), Instant::now(), 0));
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
        if self.last_read.elapsed() >= Duration::from_secs(20) {
            return Ok(Progress::Interrupted);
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
        if self.last_ping.elapsed() >= Duration::from_secs(6) {
            self.send(Message::Ping)?;
            self.last_ping = Instant::now();
        }
        if let Some((step, at, count)) = &mut self.retry
            && at.elapsed() >= Duration::from_secs(3)
        {
            if *count >= 3 {
                return Ok(Progress::Interrupted);
            }
            *count += 1;
            *at = Instant::now();
            let repeat = step.clone();
            self.send(Message::Action(repeat))?;
        }
        Ok(Progress::Stay)
    }
}
