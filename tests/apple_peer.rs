//! Real Network.framework smoke test. Opt in because it starts Bonjour.
//! Both app workers use isolated profiles. Never choose a third-party peer.
#![cfg(target_os = "macos")]
use aeroboard::{
    ai::Level,
    app::{self, Command, Screen},
    nearby::room::Status,
    pairing::Peer,
    protocol::Phase,
    rules::{Side, squares},
    store::Store,
};
use crossbeam_channel::Sender;
use std::{
    path::Path,
    time::{Duration, Instant},
};
use tokio::sync::watch;

struct App {
    tx: Sender<Command>,
    state: watch::Receiver<Screen>,
}
impl App {
    fn new(path: &Path) -> Self {
        let (tx, state) = app::launch(path.into());
        Self { tx, state }
    }
    fn send(&self, cmd: Command) {
        self.tx.send(cmd).unwrap();
    }
    fn view(&self) -> Screen {
        self.state.borrow().clone()
    }
    fn me(&self) -> Peer {
        let Some(Status::Browsing { me, .. }) = self.view().nearby else {
            panic!("not browsing")
        };
        me
    }
}

impl Drop for App {
    fn drop(&mut self) {
        let _ = self.tx.send(Command::Stop);
    }
}

fn until(a: &App, b: &App, check: impl Fn(&Screen, &Screen) -> bool) -> (Screen, Screen) {
    let started = Instant::now();
    loop {
        let x = a.view();
        let y = b.view();
        if check(&x, &y) {
            return (x, y);
        }
        assert!(
            started.elapsed() < Duration::from_secs(25),
            "timeout\n{x:?}\n{y:?}"
        );
        std::thread::sleep(Duration::from_millis(12));
    }
}

fn discover(a: &App, b: &App) {
    a.send(Command::Home);
    b.send(Command::Home);
    until(a, b, |x, y| x.nearby.is_none() && y.nearby.is_none());
    a.send(Command::Nearby);
    b.send(Command::Nearby);
    let sees = |s: &Screen, p: Option<Peer>| {
        matches!(&s.nearby, Some(Status::Browsing { players, .. })
            if p.is_none_or(|p| players.contains(&p)))
    };
    until(a, b, |x, y| sees(x, None) && sees(y, None));
    let (left, right) = (a.me(), b.me());
    until(a, b, |x, y| sees(x, Some(right)) && sees(y, Some(left)));
}

fn invite(a: &App, b: &App, crossed: bool) -> String {
    let (left, right) = (a.me(), b.me());
    a.send(Command::Invite(right));
    if crossed {
        b.send(Command::Invite(left));
    }
    let (x, _) = until(a, b, |x, y| {
        matches!(
            (&x.nearby, &y.nearby),
            (Some(Status::Comparing { code: c, peer: p, incoming: i, .. }),
             Some(Status::Comparing { code: d, peer: q, incoming: j, .. }))
            if c == d && *p == right && *q == left && i != j
                && (!crossed || *j == left.prefers_outgoing(right))
        )
    });
    let Some(Status::Comparing { code, .. }) = x.nearby else {
        unreachable!()
    };
    code
}

#[test]
#[ignore = "starts Bonjour and two local Network.framework peers"]
fn decline_cancel_stale_confirmation_and_disappearing_peer() {
    let dir = tempfile::tempdir().unwrap();
    let (left, right) = (dir.path().join("one"), dir.path().join("two"));
    let (a, b) = (App::new(&left), App::new(&right));
    discover(&a, &b);
    let original = b.me();
    let stale_code = invite(&a, &b, false);
    b.send(Command::Decline);
    until(&a, &b, |x, y| {
        x.nearby == Some(Status::Paused)
            && matches!(y.nearby, Some(Status::Browsing { me, .. }) if me != original)
    });
    discover(&a, &b);
    let current = invite(&a, &b, false);
    assert_ne!(stale_code, current);
    a.send(Command::Confirm(stale_code));
    b.send(Command::Confirm(current));
    until(&a, &b, |x, y| {
        matches!(
            x.nearby,
            Some(Status::Comparing {
                confirmed: false,
                ..
            })
        ) && matches!(
            y.nearby,
            Some(Status::Comparing {
                confirmed: true,
                ..
            })
        )
    });
    a.send(Command::Decline);
    until(&a, &b, |x, y| {
        matches!(x.nearby, Some(Status::Browsing { .. })) && y.nearby == Some(Status::Paused)
    });
    discover(&a, &b);
    let gone = a.me();
    a.send(Command::Home);
    until(&a, &b, |x, y| {
        x.nearby.is_none()
            && matches!(&y.nearby, Some(Status::Browsing { players, .. }) if !players.contains(&gone))
    });
    assert!(Store::new(left).list().unwrap().entries.is_empty());
    assert!(Store::new(right).list().unwrap().entries.is_empty());
}

fn ready(s: &Screen) -> bool {
    s.nearby == Some(Status::Connected(Phase::Playing))
        && s.table.as_ref().is_some_and(|t| !t.pending)
}

fn agreed(a: &App, b: &App) -> (Screen, Screen) {
    until(a, b, |x, y| {
        ready(x) && ready(y) && x.table.as_ref().unwrap().stamp == y.table.as_ref().unwrap().stamp
    })
}

#[test]
#[ignore = "starts Bonjour and two local Network.framework peers"]
fn discover_pair_interrupt_resume_finish_and_rematch() {
    let dir = tempfile::tempdir().unwrap();
    let (left, right) = (dir.path().join("one"), dir.path().join("two"));
    let (mut a, b) = (App::new(&left), App::new(&right));
    let start = Instant::now();
    discover(&a, &b);
    println!(
        "{:?} two app workers discovered each other",
        start.elapsed()
    );
    let code = invite(&a, &b, true);
    a.send(Command::Confirm(code.clone()));
    until(&a, &b, |x, y| {
        matches!(
            x.nearby,
            Some(Status::Comparing {
                confirmed: true,
                ..
            })
        ) && y.table.is_none()
    });
    b.send(Command::Confirm(code));
    let (x, _) = agreed(&a, &b);
    let id = x.table.unwrap().stamp.id;
    println!(
        "{:?} crossed invitations resolved and both verified",
        start.elapsed()
    );
    let mut suspended = false;
    let mut restarted = false;
    let end = loop {
        let (x, y) = agreed(&a, &b);
        let (first, second) = (x.table.unwrap(), y.table.unwrap());
        assert_eq!(first.board, second.board);
        assert_ne!(first.us, second.us);
        let stamp = first.stamp;
        if first.board.finished() {
            break first;
        }
        if stamp.seq >= 6 && !suspended {
            a.send(Command::Suspend(true));
            until(&a, &b, |x, y| {
                x.nearby == Some(Status::Paused)
                    && matches!(y.nearby, Some(Status::Reconnecting | Status::Paused))
            });
            a.send(Command::Suspend(false));
            agreed(&a, &b);
            println!("{:?} resumed after suspension", start.elapsed());
            suspended = true;
            continue;
        }
        if stamp.seq >= 12 && !restarted {
            a.send(Command::Stop);
            until(&a, &b, |_, y| {
                matches!(y.nearby, Some(Status::Reconnecting | Status::Paused))
            });
            a = App::new(&left);
            a.send(Command::Resume(id));
            if b.view().nearby == Some(Status::Paused) {
                b.send(Command::Reconnect);
            }
            agreed(&a, &b);
            println!("{:?} resumed after restart", start.elapsed());
            restarted = true;
            continue;
        }
        let player = if first.playable { &a } else { &b };
        let i = squares(first.board.legal()).next().unwrap();
        player.send(Command::Place(stamp, i));
        until(&a, &b, |x, y| {
            [x, y]
                .iter()
                .all(|s| s.table.as_ref().is_some_and(|t| t.stamp.seq > stamp.seq))
        });
    };
    let (m, n) = (
        Store::new(&left).load(id).unwrap(),
        Store::new(&right).load(id).unwrap(),
    );
    assert_eq!(m.history().unwrap(), n.history().unwrap());
    println!(
        "{:?} {} actions, Black {} White {}, same history",
        start.elapsed(),
        end.stamp.seq,
        end.board.score(Side::Black),
        end.board.score(Side::White)
    );
    a.send(Command::Rematch);
    until(&a, &b, |_, y| {
        y.nearby == Some(Status::Connected(Phase::Offered))
    });
    b.send(Command::Rematch);
    let (x, _) = agreed(&a, &b);
    let next = x.table.unwrap();
    assert_ne!(next.stamp.id, id);
    assert_ne!(next.us, end.us);
    assert_eq!(next.stamp.seq, 0);
    println!("{:?} rematch agreed", start.elapsed());

    // Make a real AI continuation, then reopen the human match and choose
    // a different reply. Neither branch may import the other's actions.
    let (black, white, white_dir) = if next.us == Side::Black {
        (&a, &b, &right)
    } else {
        (&b, &a, &left)
    };
    black.send(Command::Place(next.stamp, 19));
    let (_, white_view) = until(black, white, |x, y| {
        [x, y]
            .iter()
            .all(|s| ready(s) && s.table.as_ref().unwrap().stamp.seq == 1)
    });
    let saved = white_view.table.unwrap();
    let mut replies = squares(saved.board.legal());
    let local_reply = replies.next().unwrap();
    let shared_reply = replies.next().unwrap();
    black.send(Command::Home);
    until(black, white, |x, y| {
        x.nearby.is_none() && matches!(y.nearby, Some(Status::Paused | Status::Reconnecting))
    });
    white.send(Command::Pause);
    white.send(Command::Branch);
    let (_, local) = until(black, white, |_, s| {
        s.nearby.is_none() && s.table.as_ref().is_some_and(|t| t.playable)
    });
    let fork = local.table.unwrap();
    assert_eq!(fork.level, Some(Level::Medium));
    assert_eq!(fork.board, saved.board);
    assert_ne!(fork.stamp.id, saved.stamp.id);
    white.send(Command::Place(fork.stamp, local_reply));
    let (_, local) = until(black, white, |_, s| {
        s.table
            .as_ref()
            .is_some_and(|t| t.stamp.seq == 3 && t.playable)
    });
    let played = local.table.unwrap().stamp;
    let store = Store::new(white_dir);
    assert_eq!(store.load(saved.stamp.id).unwrap().stamp(), saved.stamp);
    black.send(Command::Resume(saved.stamp.id));
    white.send(Command::Resume(saved.stamp.id));
    let (x, y) = agreed(black, white);
    assert_eq!(x.table.unwrap().stamp, saved.stamp);
    assert_eq!(y.table.unwrap().board, saved.board);
    white.send(Command::Place(saved.stamp, shared_reply));
    let (x, y) = until(black, white, |x, y| {
        [x, y]
            .iter()
            .all(|s| ready(s) && s.table.as_ref().unwrap().stamp.seq == 2)
    });
    assert_eq!(x.table.unwrap().stamp, y.table.unwrap().stamp);
    let local = store.load(played.id).unwrap();
    assert_eq!(local.stamp(), played);
    assert_eq!(local.branch_source(), Some(saved.stamp.id));
    println!(
        "{:?} shared game resumed independently of its AI copy",
        start.elapsed()
    );
}
