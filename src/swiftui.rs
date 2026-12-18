//! The optional SwiftUI front end. Only view data crosses this boundary.
//! The local JSON representation here is independent of saves and peer frames.
#![allow(unsafe_code)]

use std::ffi::{CStr, c_char};

use block2::{Block, RcBlock};
use crossbeam_channel::Sender;
use serde_json::{Value, json};

use crate::{
    ai::Level,
    app::{self, Command, Screen, Table},
    nearby::room::Status,
    pairing::Peer,
    protocol::Phase,
    rules::Side,
};

fn table(t: &Table) -> Value {
    let b = t.board;
    json!({
        "id": hex::encode_upper(&t.stamp.id[..2]),
        "sequence": t.stamp.seq,
        "digest": hex::encode_upper(&t.stamp.digest[..3]),
        // The view echoes the original stamp even if another move has arrived.
        "position": json!(t.stamp).to_string(),
        "black": b.discs(Side::Black), "white": b.discs(Side::White),
        "legal": if t.playable { b.legal() } else { 0 },
        "turn": b.turn(), "us": t.us, "level": t.level,
        "last": t.last.map(|(_, square)| square),
        "lastSide": t.last.map(|(side, _)| side), "passed": t.passed,
        "finished": b.finished(), "pending": t.pending,
    })
}

fn nearby(status: &Status) -> Value {
    match status {
        Status::Browsing { me, players } => {
            let peers: Vec<_> = app::choices(players)
                .into_iter()
                .map(|(label, peer)| json!({ "label": label, "token": peer.map(Peer::name) }))
                .collect();
            json!({ "state": "browsing", "name": me.label(), "peers": peers })
        }
        Status::Contacting(peer) => json!({ "state": "contacting", "name": peer.label() }),
        Status::Comparing {
            peer,
            code,
            incoming,
            confirmed,
        } => json!({
            "state": "comparing", "name": peer.label(), "code": code,
            "incoming": incoming, "confirmed": confirmed,
        }),
        Status::Reconnecting => json!({ "state": "reconnecting" }),
        Status::Synchronizing => json!({ "state": "synchronizing" }),
        Status::Paused => json!({ "state": "paused" }),
        Status::Connected(Phase::Offered) => json!({ "state": "offered" }),
        Status::Connected(Phase::Offering) => json!({ "state": "offering" }),
        Status::Connected(_) => json!({ "state": "connected" }),
    }
}

fn snapshot(s: &Screen) -> Vec<u8> {
    let games: Vec<_> = s
        .library
        .entries
        .iter()
        .map(|g| {
            json!({
                "id": hex::encode_upper(g.id), "us": g.us, "level": g.level,
                "branch": g.branch, "black": g.scores.0, "white": g.scores.1,
                "sequence": g.seq, "finished": g.finished,
            })
        })
        .collect();
    json!({
        "table": s.table.as_ref().map(table), "nearby": s.nearby.as_ref().map(nearby),
        "games": games, "damaged": s.library.damaged, "note": s.note,
    })
    .to_string()
    .into_bytes()
}

fn command(name: &str, argument: &str, square: u8) -> Option<Command> {
    Some(match name {
        "home" => Command::Home,
        "new" => Command::New(match argument {
            "easy" => Level::Easy,
            "medium" => Level::Medium,
            "hard" => Level::Hard,
            _ => return None,
        }),
        "resume" => {
            let mut id = [0; 16];
            hex::decode_to_slice(argument, &mut id).ok()?;
            Command::Resume(id)
        }
        "place" if square < 64 => Command::Place(serde_json::from_str(argument).ok()?, square),
        "nearby" => Command::Nearby,
        "invite" => Command::Invite(Peer::parse(argument, false)?),
        "confirm" => Command::Confirm(argument.into()),
        "decline" => Command::Decline,
        "reconnect" => Command::Reconnect,
        "pause" => Command::Pause,
        "branch" => Command::Branch,
        "rematch" => Command::Rematch,
        "declineRematch" => Command::DeclineRematch,
        "background" => Command::Suspend(true),
        "foreground" => Command::Suspend(false),
        _ => return None,
    })
}

type Update = dyn Fn(*const u8, usize);
struct Listener(RcBlock<Update>);

// SAFETY: The sole caller supplies a @Sendable block. It is copied once, moved
// to one worker and released there. It never captures the opaque game handle.
unsafe impl Send for Listener {}

impl Listener {
    fn publish(&self, screen: &Screen) {
        let bytes = snapshot(screen);
        self.0.call((bytes.as_ptr(), bytes.len()));
    }
}

struct Game(Sender<Command>);

#[unsafe(no_mangle)]
unsafe extern "C" fn ab_start(directory: *const c_char, update: &Block<Update>) -> *mut Game {
    // SAFETY: Swift borrows a NUL-terminated file system path for this call.
    let Ok(path) = unsafe { CStr::from_ptr(directory) }.to_str() else {
        return std::ptr::null_mut();
    };
    let listener = Listener(update.copy());
    let tx = app::observe(path.into(), move |screen| listener.publish(screen));
    Box::into_raw(Box::new(Game(tx)))
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ab_send(
    game: &Game,
    name: *const c_char,
    argument: *const c_char,
    square: u8,
) -> bool {
    // SAFETY: Both strings are borrowed from Swift for this call. The handle
    // is live and never used concurrently with ab_stop.
    let (name, argument) = unsafe { (CStr::from_ptr(name), CStr::from_ptr(argument)) };
    let (Ok(name), Ok(argument)) = (name.to_str(), argument.to_str()) else {
        return false;
    };
    command(name, argument, square).is_some_and(|cmd| game.0.send(cmd).is_ok())
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ab_stop(game: *mut Game) {
    // SAFETY: Swift's owner consumes the pointer returned by ab_start exactly
    // once. Stop is ordered after queued actions. Never join on the UI thread.
    let game = unsafe { Box::from_raw(game) };
    let _ = game.0.send(Command::Stop);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{ffi::CString, time::Duration};

    #[test]
    fn reject_invalid_view_actions() {
        for (name, argument) in [
            ("unknown", ""),
            ("invite", "Swift ABCDEF"),
            ("place", "invalid"),
            ("new", "expert"),
            ("resume", "ABCD"),
        ] {
            assert!(command(name, argument, 0).is_none());
        }
        let peer = Peer::new([13; 32], false).unwrap();
        let lobby = nearby(&Status::Browsing {
            me: peer,
            players: vec![peer, peer],
        });
        assert!(lobby["peers"][0]["token"].is_null());
        let token = peer.name();
        assert!(matches!(command("invite", &token, 0), Some(Command::Invite(p)) if p == peer));
        assert!(command("invite", &Peer::new([13; 32], true).unwrap().name(), 0).is_none());
    }

    #[test]
    fn bridge_round_trip_discards_stale_moves_and_restores_the_match() {
        let directory = tempfile::tempdir().unwrap();
        let path = CString::new(directory.path().to_str().unwrap()).unwrap();
        let (tx, rx) = crossbeam_channel::unbounded();
        let block = RcBlock::new(move |data: *const u8, len: usize| {
            // SAFETY: The block copies the snapshot before returning to publish.
            let data = unsafe { std::slice::from_raw_parts(data, len) };
            let _ = tx.send(data.to_vec());
        });
        // SAFETY: The directory and block live for the duration of ab_start.
        let handle = unsafe { ab_start(path.as_ptr(), &block) };
        assert!(!handle.is_null());
        drop(block);
        let send = |command: &CStr, arg: &str, square| {
            let arg = CString::new(arg).unwrap();
            // SAFETY: Single caller, borrowed C strings and a live handle.
            unsafe { ab_send(&*handle, command.as_ptr(), arg.as_ptr(), square) }
        };
        let next = || {
            let data = rx.recv_timeout(Duration::from_secs(5)).unwrap();
            serde_json::from_slice::<Value>(&data).unwrap()
        };
        assert_eq!(next()["games"], json!([]));
        assert!(send(c"new", "medium", 0));
        let opening = next();
        let stamp = opening["table"]["position"].as_str().unwrap();
        assert_eq!(opening["table"]["legal"].as_u64().unwrap().count_ones(), 4);
        assert!(!send(c"place", stamp, 64));
        assert!(send(c"place", stamp, 26));
        let waiting = next();
        assert_eq!(waiting["table"]["legal"], 0);
        let reply = next();
        assert_eq!(reply["table"]["sequence"], 2);
        assert_eq!(reply["table"]["last"], 20); // E3
        assert!(send(c"place", stamp, 13)); // F2 is now legal, but this stamp is stale.
        assert!(send(c"home", "", 0));
        let saved = next();
        assert_eq!(saved["games"][0]["sequence"], 2);
        assert!(send(
            c"resume",
            saved["games"][0]["id"].as_str().unwrap(),
            0
        ));
        assert_eq!(next(), reply);
        // SAFETY: Consume the handle once, after the final send has completed.
        unsafe { ab_stop(handle) };
        assert!(matches!(
            rx.recv_timeout(Duration::from_secs(5)),
            Err(crossbeam_channel::RecvTimeoutError::Disconnected)
        ));
    }
}
