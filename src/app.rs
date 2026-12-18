//! One serialized owner of match state and disk I/O. The UI sends intents and
//! observes non-secret snapshots. Only searches get a second worker.
use crate::{
    ai::{self, Level},
    game::{Match, MatchId, Stamp},
    nearby::room::{Progress, Room, Status},
    pairing::Peer,
    protocol::Phase,
    rules::{Action, Board, Side},
    store::{Library, Store},
};
use anyhow::{Context, Result, ensure};
use crossbeam_channel::{Receiver, Sender, select, unbounded};
use std::{
    collections::BTreeMap,
    path::PathBuf,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    thread,
    time::{Duration, Instant},
};
use tokio::sync::watch;

#[derive(Clone, Debug)]
pub enum Command {
    Home,
    New(Level),
    Resume(MatchId),
    Place(Stamp, u8),
    Nearby,
    Invite(Peer),
    Confirm(String),
    Decline,
    Reconnect,
    Pause,
    Branch,
    Rematch,
    DeclineRematch,
    Suspend(bool),
    Stop,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Screen {
    pub library: Library,
    pub table: Option<Table>,
    pub note: String,
    pub nearby: Option<Status>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Table {
    pub us: Side,
    pub level: Option<Level>,
    pub stamp: Stamp,
    pub board: Board,
    pub last: Option<(Side, u8)>,
    pub passed: Option<Side>,
    pub playable: bool,
    pub pending: bool,
}

// Target only full service identifiers. If even the short random suffixes
// collide, asking one person to refresh is safer than guessing which to dial.
pub fn choices(players: &[Peer]) -> BTreeMap<String, Option<Peer>> {
    let mut list = BTreeMap::new();
    for &peer in players {
        list.entry(peer.label())
            .and_modify(|slot| *slot = None)
            .or_insert(Some(peer));
    }
    list
}

pub fn launch(path: PathBuf) -> (Sender<Command>, watch::Receiver<Screen>) {
    let (sink, screens) = watch::channel(Screen::default());
    let tx = observe(path, move |screen| {
        sink.send_replace(screen.clone());
    });
    (tx, screens)
}

/// Deliver changed screens serially on the game worker, including the initial
/// library. Both front ends hand off to their UI thread without blocking here.
pub(crate) fn observe(
    path: PathBuf,
    publish: impl FnMut(&Screen) + Send + 'static,
) -> Sender<Command> {
    let (tx, rx) = unbounded();
    thread::spawn(move || Worker::new(Store::new(path)).run(rx, publish));
    tx
}

struct Answer {
    stamp: Stamp,
    cancelled: Arc<AtomicBool>,
    action: Action,
}

struct Worker {
    store: Store,
    library: Library,
    game: Option<Match>,
    note: String,
    suspended: bool,
    nearby: bool,
    resume_radio: bool,
    room: Option<Room>,
    search: Option<Arc<AtomicBool>>,
    answers: Sender<Answer>,
    results: Receiver<Answer>,
}

impl Worker {
    fn new(store: Store) -> Self {
        let (answers, results) = unbounded();
        let mut worker = Self {
            store,
            library: Library::default(),
            game: None,
            note: String::new(),
            suspended: false,
            nearby: false,
            resume_radio: false,
            room: None,
            search: None,
            answers,
            results,
        };
        if let Err(e) = worker.home() {
            worker.note = e.to_string();
        }
        worker
    }

    fn home(&mut self) -> Result<()> {
        self.cancel();
        self.leave();
        self.game = None;
        self.library = self.store.list()?;
        self.note.clear();
        Ok(())
    }

    fn screen(&self) -> Screen {
        let table = self.game.as_ref().map(|game| {
            let board = game.board();
            let last = game
                .log()
                .iter()
                .enumerate()
                .rev()
                .find_map(|(i, p)| match p.action {
                    Action::Place(s) => {
                        Some((if i % 2 == 0 { Side::Black } else { Side::White }, s))
                    }
                    Action::Pass => None,
                });
            let passed = game
                .log()
                .iter()
                .rev()
                .take(2)
                .enumerate()
                .find_map(|(i, p)| {
                    (p.action == Action::Pass).then_some(if i == 0 {
                        board.turn().other()
                    } else {
                        board.turn()
                    })
                });
            Table {
                us: game.us(),
                level: game.level(),
                stamp: game.stamp(),
                board,
                last,
                passed,
                pending: game.pending(),
                playable: !self.suspended
                    && self.can_play()
                    && !game.pending()
                    && board.turn() == game.us()
                    && board.legal() != 0,
            }
        });
        Screen {
            library: if table.is_none() {
                self.library.clone()
            } else {
                Library::default()
            },
            table,
            note: self.note.clone(),
            nearby: self
                .nearby
                .then(|| self.room.as_ref().map_or(Status::Paused, Room::status)),
        }
    }

    fn run(mut self, rx: Receiver<Command>, mut publish: impl FnMut(&Screen)) {
        let mut shown = self.screen();
        publish(&shown);
        loop {
            let inbox = self
                .room
                .as_ref()
                .map_or_else(crossbeam_channel::never, |r| r.inbox().clone());
            let timer = self
                .room
                .as_ref()
                .map_or_else(crossbeam_channel::never, |r| r.clock.clone());
            let result = select! {
                recv(rx) -> cmd => match cmd {
                    Ok(Command::Stop) | Err(_) => break,
                    Ok(cmd) => self.command(cmd),
                },
                recv(self.results) -> answer => self.finish(answer.expect("worker holds sender")),
                recv(inbox) -> input => {
                    let room = self.room.as_mut().expect("active radio");
                    let result = room.input(input.expect("radio holds sender"), &self.store, &mut self.game);
                    self.network_progress(result)
                }
                recv(timer) -> _ => {
                    let result = self.room.as_mut().expect("active radio").tick();
                    self.network_progress(result)
                }
            };
            if let Err(error) = result.and_then(|_| self.advance()) {
                self.cancel();
                self.room = None;
                self.note = error.to_string();
            }
            let screen = self.screen();
            if shown != screen {
                shown = screen;
                publish(&shown);
            }
        }
        self.cancel();
        // A closing process may relaunch into the same save. Dropping the
        // connection lets the other player try to reconnect automatically.
        // Only explicit navigation sends Leave.
    }

    fn can_play(&self) -> bool {
        !self.nearby || self.room.as_ref().is_some_and(Room::playing)
    }

    fn leave(&mut self) {
        if let Some(mut room) = self.room.take() {
            room.leave();
        }
        self.nearby = false;
        self.resume_radio = false;
    }

    fn connect(&mut self) -> Result<()> {
        self.room = None;
        self.nearby = true;
        self.note.clear();
        self.room = Some(Room::start(self.game.as_ref())?);
        Ok(())
    }

    fn network_progress(&mut self, result: Result<Progress>) -> Result<()> {
        if result? == Progress::Interrupted {
            // A failed path already blocks taps while the underlying match
            // remains eligible for automatic recovery.
            let was_playing = self.room.as_ref().is_some_and(Room::was_playing);
            self.room = None;
            if was_playing
                && self
                    .game
                    .as_ref()
                    .is_some_and(|g| !g.board().finished() || g.pending())
            {
                self.connect()?;
            } else {
                self.note = "Connection interrupted. Reconnect to the same player.".into();
            }
        }
        Ok(())
    }

    fn start(&mut self, game: Match) -> Result<()> {
        self.store.create(&game)?;
        self.cancel();
        self.leave();
        self.game = Some(game);
        self.note.clear();
        Ok(())
    }

    fn command(&mut self, cmd: Command) -> Result<()> {
        if self.suspended && !matches!(cmd, Command::Suspend(false)) {
            return Ok(());
        }
        match cmd {
            Command::Home => self.home()?,
            Command::New(level) => self.start(Match::offline(Side::Black, level)?)?,
            Command::Nearby => {
                self.cancel();
                self.leave();
                self.game = None;
                self.connect()?;
            }
            Command::Invite(peer) => {
                if let Some(room) = &mut self.room
                    && self.game.is_none()
                {
                    room.invite(peer)?;
                }
            }
            Command::Confirm(code) => {
                if let Some(room) = &mut self.room {
                    room.confirm(&code, &self.store, &mut self.game)?;
                }
            }
            Command::Decline => {
                if self.game.is_none() {
                    self.leave();
                    self.connect()?;
                }
            }
            Command::Pause => {
                if self.nearby && !self.can_play() {
                    self.room = None;
                    self.note = "Reconnect when both players are ready.".into();
                }
            }
            Command::Reconnect => {
                if self.nearby {
                    self.connect()?;
                }
            }
            Command::Branch => {
                if self.nearby
                    && self.room.is_none()
                    && let Some(game) = &self.game
                    && !game.board().finished()
                {
                    self.start(game.branch(Level::Medium)?)?;
                }
            }
            Command::Rematch => {
                if let Some(room) = &mut self.room {
                    if matches!(
                        room.status(),
                        Status::Connected(Phase::Playing | Phase::Offered)
                    ) && self
                        .game
                        .as_ref()
                        .is_some_and(|m| m.board().finished() && !m.pending())
                    {
                        room.rematch(&self.store, &mut self.game)?;
                    }
                } else if let Some(game) = &self.game
                    && let Some(level) = game.level()
                {
                    let side = if game.board().finished() {
                        game.us().other()
                    } else {
                        Side::Black
                    };
                    self.start(Match::offline(side, level)?)?;
                }
            }
            Command::DeclineRematch => {
                if let Some(room) = &mut self.room
                    && room.status() == Status::Connected(Phase::Offered)
                {
                    room.decline_rematch()?;
                }
            }
            Command::Resume(id) => {
                let game = self.store.load(id)?;
                self.cancel();
                self.leave();
                self.nearby = game.key().is_some();
                // An agreed final result can be viewed entirely offline.
                let resume = self.nearby && (!game.board().finished() || game.pending());
                self.game = Some(game);
                self.note.clear();
                if resume {
                    self.connect()?;
                }
            }
            Command::Place(stamp, i) => {
                if self.can_play()
                    && let Some(game) = &self.game
                    && !game.pending()
                    && game.stamp() == stamp
                    && game.board().turn() == game.us()
                    && game.board().apply(Action::Place(i)).is_some()
                {
                    self.play(Action::Place(i))?;
                }
            }
            Command::Suspend(value) => {
                if self.suspended == value {
                    return Ok(());
                }
                self.suspended = value;
                if value {
                    self.cancel();
                    self.resume_radio = self.room.take().is_some();
                } else if self.resume_radio {
                    self.resume_radio = false;
                    self.connect()?;
                }
            }
            Command::Stop => unreachable!(),
        }
        Ok(())
    }

    fn play(&mut self, action: Action) -> Result<()> {
        let game = self.game.as_mut().context("No active game")?;
        let step = self
            .store
            .update(game, |m| m.play(action))
            .context("Move could not be saved. Resume to retry.")?;
        if let Some(room) = &mut self.room {
            room.action(step)?;
        }
        self.note.clear();
        Ok(())
    }

    fn advance(&mut self) -> Result<()> {
        if self.suspended || self.search.is_some() || !self.can_play() {
            return Ok(());
        }
        let Some(game) = &self.game else {
            return Ok(());
        };
        if game.board().must_pass() && (game.level().is_some() || game.board().turn() == game.us())
        {
            self.play(Action::Pass)?;
        }
        let game = self.game.as_ref().expect("game still open");
        let Some(level) = game.level() else {
            return Ok(());
        };
        let board = game.board();
        if board.turn() == game.us() || board.finished() {
            return Ok(());
        }
        let stamp = game.stamp();
        let cancelled = Arc::new(AtomicBool::new(false));
        self.search = Some(cancelled.clone());
        let answers = self.answers.clone();
        thread::spawn(move || {
            let started = Instant::now();
            let Some(action) = ai::choose(board, level.budget(), &cancelled) else {
                return;
            };
            // A short reading pause makes the player's last flip perceptible.
            if let Some(delay) = Duration::from_millis(280).checked_sub(started.elapsed()) {
                thread::sleep(delay);
            }
            if !cancelled.load(Ordering::Relaxed) {
                let _ = answers.send(Answer {
                    stamp,
                    cancelled,
                    action,
                });
            }
        });
        Ok(())
    }

    fn finish(&mut self, answer: Answer) -> Result<()> {
        if self
            .search
            .as_ref()
            .is_none_or(|token| !Arc::ptr_eq(token, &answer.cancelled))
        {
            return Ok(());
        }
        self.search = None;
        if self.suspended || answer.cancelled.load(Ordering::Relaxed) {
            return Ok(());
        }
        let Some(game) = &self.game else {
            return Ok(());
        };
        if game.stamp() != answer.stamp
            || game.level().is_none()
            || game.us() == game.board().turn()
        {
            return Ok(());
        }
        ensure!(
            game.board().apply(answer.action).is_some(),
            "Illegal computer move"
        );
        self.play(answer.action)
    }

    fn cancel(&mut self) {
        if let Some(cancelled) = self.search.take() {
            cancelled.store(true, Ordering::Relaxed);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ambiguous_labels_are_never_invitable() {
        let peer = |suffix| {
            let service = format!("p1-0000000000000000abcd00{:034x}", suffix);
            Peer::parse(&service, false).unwrap()
        };
        let (a, b) = (peer(1), peer(2));
        assert_ne!(a, b);
        assert_eq!(a.label(), b.label());
        assert_eq!(choices(&[a, b])[&a.label()], None);
        assert_eq!(choices(&[b])[&b.label()], Some(b));
    }

    #[test]
    fn stale_search_cannot_move_after_suspend_restart_or_navigation() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut worker = Worker::new(Store::new(dir.path()));
        worker.command(Command::New(Level::Hard))?;
        let opening = worker.game.as_ref().unwrap().stamp();
        worker.command(Command::Place(opening, 26))?;
        worker.advance()?;
        let after = worker.game.as_ref().unwrap().stamp();
        let stale = worker.search.clone().unwrap();
        worker.command(Command::Suspend(true))?;
        assert!(stale.load(Ordering::Relaxed));
        worker.command(Command::Suspend(false))?;
        worker.advance()?;
        let live = worker.search.clone().unwrap();
        // Identical stamp on foregrounding, distinct search identity.
        worker.finish(Answer {
            stamp: after,
            cancelled: stale,
            action: Action::Place(20),
        })?;
        assert_eq!(worker.game.as_ref().unwrap().stamp(), after);
        assert!(Arc::ptr_eq(&live, worker.search.as_ref().unwrap()));
        worker.command(Command::Rematch)?;
        assert!(live.load(Ordering::Relaxed));
        worker.finish(Answer {
            stamp: after,
            cancelled: live,
            action: Action::Place(20),
        })?;
        let new = worker.game.as_ref().unwrap().stamp();
        assert_ne!(after.id, new.id);
        assert_eq!(new.seq, 0);
        worker.command(Command::Resume(after.id))?;
        worker.advance()?;
        let resumed = worker.search.clone().unwrap();
        worker.command(Command::Home)?;
        assert!(resumed.load(Ordering::Relaxed));
        assert!(worker.game.is_none());
        assert_eq!(worker.store.load(after.id)?.stamp(), after);
        Ok(())
    }
}
