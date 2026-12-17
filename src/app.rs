//! One serialized owner of match state and disk I/O. NSH sends intents and
//! watches immutable, non-secret snapshots. Only searches get a second worker.
use crate::{
    ai::{self, Level},
    game::{Match, MatchId, Stamp},
    rules::{Action, Board, Side},
    store::{Library, Store},
};
use anyhow::{Context, Result, ensure};
use crossbeam_channel::{Receiver, Sender, select, unbounded};
use std::{
    path::PathBuf,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    thread,
    time::{Duration, Instant},
};
use tokio::sync::watch;

#[derive(Clone, Copy, Debug)]
pub enum Command {
    Home,
    New(Level),
    Resume(MatchId),
    Place(Stamp, u8),
    Rematch,
    Suspend(bool),
    Stop,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Screen {
    pub library: Library,
    pub table: Option<Table>,
    pub note: String,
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
}

pub fn launch(path: PathBuf) -> (Sender<Command>, watch::Receiver<Screen>) {
    let (tx, rx) = unbounded();
    let (sink, screens) = watch::channel(Screen::default());
    thread::spawn(move || Worker::new(Store::new(path)).run(rx, sink));
    (tx, screens)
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
                playable: !self.suspended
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
        }
    }

    fn run(mut self, rx: Receiver<Command>, sink: watch::Sender<Screen>) {
        sink.send_replace(self.screen());
        loop {
            let result = select! {
                recv(rx) -> cmd => match cmd {
                    Ok(Command::Stop) | Err(_) => break,
                    Ok(cmd)=>self.command(cmd),
                },
                recv(self.results) -> answer => self.finish(answer.expect("worker holds sender")),
            };
            if let Err(error) = result.and_then(|_| self.advance()) {
                self.cancel();
                self.note = error.to_string();
            }
            let screen = self.screen();
            sink.send_if_modified(|prev| {
                if *prev != screen {
                    *prev = screen;
                    true
                } else {
                    false
                }
            });
        }
        self.cancel();
    }

    fn start(&mut self, game: Match) -> Result<()> {
        self.store.create(&game)?;
        self.cancel();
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
            Command::Rematch => {
                if let Some(game) = &self.game {
                    let level = game.level().context("Waiting for opponent")?;
                    self.start(Match::offline(game.us().other(), level)?)?;
                }
            }
            Command::Resume(id) => {
                let game = self.store.load(id)?;
                self.cancel();
                self.game = Some(game);
                self.note.clear();
            }
            Command::Place(stamp, i) => {
                if let Some(game) = &self.game
                    && game.stamp() == stamp
                    && game.board().turn() == game.us()
                    && game.board().apply(Action::Place(i)).is_some()
                {
                    self.play(Action::Place(i))?;
                }
            }
            Command::Suspend(value) => {
                self.suspended = value;
                if value {
                    self.cancel();
                }
            }
            Command::Stop => unreachable!(),
        }
        Ok(())
    }

    fn play(&mut self, action: Action) -> Result<()> {
        let game = self.game.as_mut().context("No active game")?;
        self.store
            .update(game, |m| m.play(action))
            .context("Move could not be saved. Resume to retry.")?;
        self.note.clear();
        Ok(())
    }

    fn advance(&mut self) -> Result<()> {
        if self.suspended || self.search.is_some() {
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
