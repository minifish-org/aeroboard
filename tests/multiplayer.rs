//! Exercise the production session and on-disk commit path, replacing only
//! the authenticated stream with a controllably lossy, fragmented byte pipe.
use aeroboard::{
    framing::{self, Decoder},
    game::{Match, Setup, Step},
    pairing::{Peer, Secret},
    protocol::{Message, Packet, Phase, Session, VERSION},
    rules::{Action, Side, squares},
    store::Store,
};
use anyhow::Result;
use std::{collections::VecDeque, fs};
use tempfile::TempDir;

struct Player {
    _dir: TempDir,
    store: Store,
    game: Option<Match>,
    session: Session,
}

impl Player {
    fn new(session: Session) -> Result<Self> {
        let dir = tempfile::tempdir()?;
        Ok(Self {
            store: Store::new(dir.path()),
            _dir: dir,
            game: None,
            session,
        })
    }
    fn receive(&mut self, message: Message) -> Result<Option<Message>> {
        let encoded = framing::encode(&Packet::from(message))?;
        let mut decoder = Decoder::default();
        let mut packets = Vec::new();
        for bytes in encoded.chunks(7) {
            packets.extend(decoder.push::<Packet>(bytes)?);
        }
        assert_eq!(packets.len(), 1);
        self.session
            .receive(&self.store, &mut self.game, packets.pop().unwrap())
    }
    fn current(&self) -> &Match {
        self.game.as_ref().unwrap()
    }
    fn confirm(&mut self) -> Result<Vec<Message>> {
        self.session.confirm(&self.store, &mut self.game)
    }
    fn play(&mut self, action: Action) -> Result<Step> {
        self.store
            .update(self.game.as_mut().unwrap(), |g| g.play(action))
    }
    fn reopen(&mut self, outgoing: bool) -> Result<Message> {
        let game = self.store.load(self.current().setup().id)?;
        let (session, hello) = Session::open(
            game.key().unwrap().clone(),
            game.setup().pin(game.us().other())?,
            outgoing,
            Some(&game),
        )?;
        self.session = session;
        self.game = Some(game);
        Ok(hello.unwrap())
    }
}

fn drain(a: &mut Player, b: &mut Player, messages: Vec<Message>) -> Result<()> {
    let mut queue = VecDeque::from_iter(messages.into_iter().map(|m| (false, m)));
    while let Some((to_a, msg)) = queue.pop_front() {
        let receiver = if to_a { &mut *a } else { &mut *b };
        if let Some(reply) = receiver.receive(msg)? {
            queue.push_back((!to_a, reply));
        }
    }
    Ok(())
}

fn offered() -> Result<(Player, Player, Message)> {
    offer_from(&Secret::generate()?, &Secret::generate()?)
}

fn offer_from(a: &Secret, b: &Secret) -> Result<(Player, Player, Message)> {
    let (left, offer) = Session::open(a.clone(), b.pin()?, true, None)?;
    let (right, none) = Session::open(b.clone(), a.pin()?, false, None)?;
    assert!(none.is_none());
    Ok((Player::new(left)?, Player::new(right)?, offer.unwrap()))
}

fn connected() -> Result<(Player, Player)> {
    let (mut a, mut b, offer) = offered()?;
    b.receive(offer)?;
    accept(&mut a, &mut b)?;
    Ok((a, b))
}

fn accept(a: &mut Player, b: &mut Player) -> Result<()> {
    let left = a.confirm()?;
    drain(a, b, left)?;
    assert!(a.game.is_none() && b.game.is_none());
    assert!(a.store.list()?.entries.is_empty() && b.store.list()?.entries.is_empty());
    let right = b.confirm()?;
    drain(b, a, right)?;
    assert_eq!(a.session.phase(), Phase::Playing);
    assert_eq!(b.session.phase(), Phase::Playing);
    assert_eq!(a.current().history()?, b.current().history()?);
    Ok(())
}

#[test]
fn crossed_invites_converge_before_either_player_saves() -> Result<()> {
    let (a, b) = (Secret::generate()?, Secret::generate()?);
    let alice = Peer::new(a.pin()?, false)?;
    let bob = Peer::new(b.pin()?, false)?;
    let (out_a, mut in_b, from_a) = offer_from(&a, &b)?;
    let (out_b, mut in_a, from_b) = offer_from(&b, &a)?;
    // Both invites are in flight before either selection is settled.
    in_a.receive(from_b)?;
    in_b.receive(from_a)?;
    for tentative in [&out_a, &in_a, &out_b, &in_b] {
        assert!(tentative.store.list()?.entries.is_empty());
    }
    let mut left = if alice.prefers_outgoing(bob) {
        out_a
    } else {
        in_a
    };
    let mut right = if bob.prefers_outgoing(alice) {
        out_b
    } else {
        in_b
    };
    accept(&mut left, &mut right)?;
    assert_ne!(left.current().us(), right.current().us());
    assert_eq!(left.current().us() == Side::Black, alice < bob);
    for selected in [&left, &right] {
        assert_eq!(selected.store.list()?.entries.len(), 1);
    }
    Ok(())
}

fn reconnect(a: &mut Player, b: &mut Player) -> Result<()> {
    // Reverse the TCP roles on a fresh stream. Neither owns the position.
    let (ha, hb) = (a.reopen(false)?, b.reopen(true)?);
    let ra = a.receive(hb)?.unwrap();
    let rb = b.receive(ha)?.unwrap();
    a.receive(rb)?;
    b.receive(ra)?;
    assert_eq!(a.current().history()?, b.current().history()?);
    assert_eq!(a.session.phase(), Phase::Playing);
    assert_eq!(b.session.phase(), Phase::Playing);
    Ok(())
}

#[test]
fn pairing_requires_both_and_rejects_incompatible_or_substituted_invites() -> Result<()> {
    let (mut a, mut b, offer) = offered()?;
    assert!(b.confirm().is_err());
    let Message::Invite(setup) = offer else {
        unreachable!()
    };
    let future = Packet {
        version: VERSION + 1,
        message: Message::Invite(setup),
    };
    assert!(b.session.receive(&b.store, &mut b.game, future).is_err());
    for modified in [
        Setup {
            rules: setup.rules + 1,
            ..setup
        },
        Setup {
            initial: setup.initial.apply(Action::Place(19)).unwrap(),
            ..setup
        },
        Setup {
            players: Some([setup.pin(Side::White)?, setup.pin(Side::Black)?]),
            ..setup
        },
        Setup {
            players: None,
            ..setup
        },
    ] {
        assert!(b.receive(Message::Invite(modified)).is_err());
    }
    b.receive(Message::Invite(setup))?;
    assert!(a.receive(Message::Decline).is_err());
    assert!(a.game.is_none() && b.game.is_none());
    let (mut a, mut b, _) = offered()?;
    let mut changed = setup;
    changed.id[2] ^= 1;
    assert!(b.receive(Message::Invite(changed)).is_err());
    assert!(
        a.receive(Message::Verified(aeroboard::game::Stamp {
            id: changed.id,
            seq: 0,
            digest: [0; 32]
        }))
        .is_err()
    );
    Ok(())
}

#[test]
fn bad_action_cannot_change_disk_or_memory_or_obtain_an_ack() -> Result<()> {
    let (mut a, mut b) = connected()?;
    let step = a.play(Action::Place(19))?;
    let before = b.current().clone();
    let mut wrong_id = step.clone();
    wrong_id.after.id[0] ^= 1;
    let mut future = step.clone();
    future.after.seq += 1;
    let mut zero = step.clone();
    zero.after.seq = 0;
    let mut turn = step.clone();
    turn.player = Side::White;
    let mut illegal = step.clone();
    illegal.play.action = Action::Pass;
    let mut digest = step.clone();
    digest.after.digest[0] ^= 1;
    let mut signature = step.clone();
    signature.play.signature = Some("00".repeat(64));
    for bad in [
        wrong_id,
        future,
        zero,
        turn,
        illegal,
        digest.clone(),
        signature,
    ] {
        assert!(b.receive(Message::Action(bad)).is_err());
        assert!(b.current() == &before && b.store.load(before.setup().id)? == before);
    }
    assert!(a.receive(Message::Ack(digest.after)).is_err());
    assert!(a.current().pending());
    // Simulate a damaged file underneath the writer. The message handler
    // must withhold the receipt and leave the in-memory board untouched.
    let path = b
        ._dir
        .path()
        .join(format!("{}.json", hex::encode(before.setup().id)));
    fs::write(&path, b"corrupt")?;
    assert!(b.receive(Message::Action(step)).is_err());
    assert!(b.current() == &before);
    assert_eq!(fs::read(path)?, b"corrupt");
    Ok(())
}

#[test]
fn duplicate_stale_ack_loss_and_missing_signed_suffix() -> Result<()> {
    let (mut a, mut b) = connected()?;
    let origin = b.current().clone();
    let step = a.play(Action::Place(19))?;
    let msg = Message::Action(step.clone());
    let ack = b.receive(msg.clone())?.unwrap();
    assert_eq!(b.receive(msg.clone())?, Some(ack.clone()));
    assert_eq!(b.store.load(step.after.id)?.stamp(), step.after);
    assert_eq!(b.current().log().len(), 1);
    assert!(a.current().pending());
    reconnect(&mut a, &mut b)?; // Drop the acknowledgement entirely.
    assert!(!a.current().pending());
    let second = b.play(Action::Place(18))?; // Drop the whole action instead.
    assert_ne!(a.current().stamp(), second.after);
    reconnect(&mut a, &mut b)?;
    assert_eq!(a.current().stamp(), second.after);
    assert_eq!(b.receive(msg)?, Some(ack.clone()));
    a.receive(ack)?;
    assert_eq!(a.current().stamp(), second.after);
    let mut stale = step;
    stale.play.action = Action::Place(26);
    assert!(b.receive(Message::Action(stale)).is_err());
    let mut old = origin.clone();
    let history = a.current().history()?;
    old.reconcile(&history)?;
    assert_eq!(old.stamp(), history.head);
    let mut forged = history;
    forged.log[1].signature = None;
    let mut old = origin;
    assert!(old.reconcile(&forged).is_err());
    assert!(old.log().is_empty());
    Ok(())
}

#[test]
fn signed_reply_can_overtake_an_ack_without_confirming_a_forgery() -> Result<()> {
    let (mut a, mut b) = connected()?;
    let black = a.play(Action::Place(19))?;
    let delayed = b.receive(Message::Action(black.clone()))?.unwrap();
    let white = b.play(Action::Place(18))?;
    let mut invalid = white.clone();
    invalid.play.signature = None;
    assert!(a.receive(Message::Action(invalid)).is_err());
    assert!(a.current().pending());
    assert_eq!(a.current().stamp(), black.after);
    let ack = a.receive(Message::Action(white.clone()))?.unwrap();
    b.receive(ack)?;
    assert!(!a.current().pending());
    a.receive(delayed)?;
    assert_eq!(a.current().history()?, b.current().history()?);
    let mut inconsistent = a.current().history()?;
    // Black cannot claim that it is still awaiting receipt of White's move.
    inconsistent.confirmed = black.after;
    assert!(b.game.as_mut().unwrap().reconcile(&inconsistent).is_err());
    assert_eq!(b.current().stamp(), white.after);
    Ok(())
}

#[test]
fn fully_signed_divergent_branches_are_never_overwritten() -> Result<()> {
    let (mut a, mut b) = connected()?;
    let mut other_black = a.current().clone();
    a.play(Action::Place(19))?;
    let alternative = other_black.play(Action::Place(26))?;
    b.receive(Message::Action(alternative))?;
    let (ha, hb) = (a.reopen(true)?, b.reopen(false)?);
    let (left, right) = (a.current().clone(), b.current().clone());
    assert!(a.receive(hb).is_err() && b.receive(ha).is_err());
    assert!(a.current() == &left && b.current() == &right);
    assert!(a.store.load(left.setup().id)? == left && b.store.load(right.setup().id)? == right);
    assert_ne!(left.board(), right.board());
    Ok(())
}

#[test]
fn game_with_interruptions_reaches_identical_history_passes_and_scores() -> Result<()> {
    let (mut a, mut b) = connected()?;
    let mut moves = 0;
    while !a.current().board().finished() {
        let board = a.current().board();
        let action = squares(board.legal())
            .next()
            .map_or(Action::Pass, Action::Place);
        let (tx, rx) = if board.turn() == Side::Black {
            (&mut a, &mut b)
        } else {
            (&mut b, &mut a)
        };
        let step = tx.play(action)?;
        moves += 1;
        if moves == 7 {
            reconnect(&mut a, &mut b)?;
            continue;
        }
        let packet = Message::Action(step);
        let ack = rx.receive(packet.clone())?.unwrap();
        if rx.current().board().finished() {
            // The first receipt may still be in flight while the receiver
            // offers a rematch. Retransmission must not cancel that offer.
            let request = rx.session.rematch(&rx.store, &mut rx.game)?;
            let repeated = rx.receive(packet)?.unwrap();
            assert_eq!(repeated, ack);
            assert_eq!(rx.session.phase(), Phase::Offering);
            tx.receive(ack)?;
            tx.receive(request)?;
            assert!(tx.receive(repeated)?.is_none());
            assert_eq!(tx.session.phase(), Phase::Offered);
            rx.receive(tx.session.decline_rematch()?)?;
            continue;
        }
        assert_eq!(rx.receive(packet)?, Some(ack.clone()));
        if moves == 27 {
            reconnect(&mut a, &mut b)?;
            continue;
        }
        tx.receive(ack)?;
        assert_eq!(a.current().stamp(), b.current().stamp());
    }
    assert!(a.current().log().iter().any(|p| p.action == Action::Pass));
    assert_eq!(a.current().history()?, b.current().history()?);
    for side in [Side::Black, Side::White] {
        assert_eq!(
            a.current().board().score(side),
            b.current().board().score(side)
        );
    }
    let old = a.current().stamp();
    let request = a.session.rematch(&a.store, &mut a.game)?;
    b.receive(request)?;
    a.receive(b.session.decline_rematch()?)?;
    assert_eq!(a.current().stamp(), old);
    let left = a.session.rematch(&a.store, &mut a.game)?;
    let right = b.session.rematch(&b.store, &mut b.game)?;
    assert!(a.receive(right)?.is_none());
    let ready = b.receive(left)?.unwrap();
    let reply = a.receive(ready)?.unwrap();
    b.receive(reply)?;
    assert_eq!(a.current().us(), Side::White);
    assert_eq!(a.current().stamp(), b.current().stamp());
    assert_ne!(a.current().setup().id, old.id);
    assert_eq!(a.store.load(old.id)?.stamp(), old);
    Ok(())
}
