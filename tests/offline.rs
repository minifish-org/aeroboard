//! The same worker used by NSH. Run this binary under a process-scoped
//! network denial on macOS to check the complete offline game path.
#![cfg(target_os = "macos")]

use aeroboard::{
    ai::Level,
    app::{self, Command, Screen, Table},
    rules::{Board, Side, squares},
    store::Store,
};
use anyhow::Result;
use std::{
    thread,
    time::{Duration, Instant},
};
use tokio::sync::watch;

fn until(state: &watch::Receiver<Screen>, ready: impl Fn(&Screen) -> bool) -> Screen {
    let start = Instant::now();
    loop {
        let screen = state.borrow().clone();
        assert_eq!(screen.nearby, None);
        assert!(screen.note.is_empty(), "{}", screen.note);
        if ready(&screen) {
            return screen;
        }
        assert!(start.elapsed() < Duration::from_secs(5), "{screen:?}");
        thread::sleep(Duration::from_millis(5));
    }
}

fn turn(state: &watch::Receiver<Screen>, ready: impl Fn(&Table) -> bool) -> Table {
    until(state, |s| s.table.as_ref().is_some_and(&ready))
        .table
        .unwrap()
}

#[test]
fn new_profile_cold_resume_finish_and_rematch_offline() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let saves = dir.path().join("Matches");
    let store = Store::new(&saves);
    let (tx, state) = app::launch(saves.clone());
    tx.send(Command::New(Level::Medium))?;
    let start = turn(&state, |t| t.playable);
    assert_eq!(start.board, Board::INITIAL);
    assert_eq!(start.us, Side::Black);
    let id = start.stamp.id;
    tx.send(Command::Suspend(true))?;
    turn(&state, |t| !t.playable);
    tx.send(Command::Place(start.stamp, 19))?;
    tx.send(Command::Suspend(false))?;
    assert_eq!(turn(&state, |t| t.playable), start);
    tx.send(Command::Place(start.stamp, 64))?;
    tx.send(Command::Place(start.stamp, 26))?;
    tx.send(Command::Place(start.stamp, 19))?; // second tap from stale UI
    let reply = turn(&state, |t| t.playable && t.stamp.seq >= 2);
    assert_eq!(reply.stamp.seq, 2);
    assert_eq!(reply.last, Some((Side::White, 20)));
    tx.send(Command::Stop)?;
    until(&state, |_| state.has_changed().is_err());
    let (tx, state) = app::launch(saves);
    let home = until(&state, |s| !s.library.entries.is_empty());
    assert_eq!(home.library.entries[0].id, id);
    tx.send(Command::Resume(id))?;
    let mut current = turn(&state, |t| t.playable);
    assert_eq!(current, reply);
    while !current.board.finished() {
        assert!(current.playable && current.stamp.seq < 120);
        let i = squares(current.board.legal()).next().unwrap();
        tx.send(Command::Place(current.stamp, i))?;
        current = turn(&state, |t| {
            t.stamp.seq > current.stamp.seq && (t.playable || t.board.finished())
        });
        assert_eq!(store.load(id)?.stamp(), current.stamp);
    }
    let board = current.board;
    assert_eq!(
        (board.score(Side::Black), board.score(Side::White)),
        (7, 57)
    );
    assert!(!current.playable);
    tx.send(Command::Rematch)?;
    let next = turn(&state, |t| t.stamp.id != id && t.playable);
    assert_eq!(next.us, Side::White);
    assert_eq!(next.stamp.seq, 1);
    tx.send(Command::Home)?;
    let home = until(&state, |s| s.table.is_none());
    assert_eq!(home.library.entries.len(), 2);
    assert_eq!(store.load(id)?.board(), board);
    tx.send(Command::Stop)?;
    Ok(())
}
