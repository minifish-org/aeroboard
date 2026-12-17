use aeroboard::{
    framing::{Decoder, MAX_FRAME, encode},
    game::{History, MAX_PLIES, Ply, Setup, Stamp},
    pairing::{self, Peer, Secret},
    protocol::{Message, Packet},
    rules::{Action, Board},
};
use anyhow::{Result, ensure};
use rustls::Connection;

fn transfer(a: &mut Connection, b: &mut Connection) -> Result<()> {
    let mut bytes = vec![];
    while a.wants_write() {
        a.write_tls(&mut bytes)?;
    }
    for mut fragment in bytes.chunks(13) {
        while !fragment.is_empty() {
            ensure!(b.read_tls(&mut fragment)? > 0);
            b.process_new_packets()?;
        }
    }
    Ok(())
}

fn handshake(mut a: Connection, mut b: Connection) -> Result<(Connection, Connection)> {
    assert!(pairing::authenticated(&a).is_err());
    for _ in 0..8 {
        transfer(&mut a, &mut b)?;
        transfer(&mut b, &mut a)?;
        if !a.is_handshaking() && !b.is_handshaking() {
            return Ok((a, b));
        }
    }
    anyhow::bail!("incomplete handshake")
}

#[test]
fn fresh_and_resumed_mutual_authentication() -> Result<()> {
    let a = Secret::generate()?;
    let b = Secret::generate()?;
    let old = Peer::new(a.pin()?, false)?;
    let mut last_code = String::new();
    for resume in [false, true, true] {
        let alice = Peer::new(a.pin()?, resume)?;
        let bob = Peer::new(b.pin()?, resume)?;
        assert_ne!(old, alice);
        assert_eq!(Peer::parse(&alice.name(), resume), Some(alice));
        assert_eq!(Peer::parse(&alice.name(), !resume), None);
        assert_ne!(alice.prefers_outgoing(bob), bob.prefers_outgoing(alice));
        let (client, server) = handshake(
            pairing::client(&a, bob, resume.then_some(b.pin()?))?,
            pairing::server(&b, vec![alice], resume.then_some(a.pin()?))?,
        )?;
        let (remote, code) = pairing::authenticated(&client)?;
        assert_eq!(remote, b.pin()?);
        assert_eq!(pairing::authenticated(&server)?, (a.pin()?, code.clone()));
        assert_ne!(last_code, code);
        last_code = code;
    }
    Ok(())
}

#[test]
fn rejects_impersonation_either_way_and_wrong_reconnect_pin() -> Result<()> {
    let a = Secret::generate()?;
    let b = Secret::generate()?;
    let stranger = Secret::generate()?;
    let alice = Peer::new(a.pin()?, false)?;
    let bob = Peer::new(b.pin()?, false)?;
    let fake = Peer::new(stranger.pin()?, true)?;
    for (client, peer, server, pin) in [
        (&stranger, bob, &b, None),
        (&a, bob, &stranger, None),
        (&a, fake, &stranger, Some(b.pin()?)),
    ] {
        assert!(
            handshake(
                pairing::client(client, peer, pin)?,
                pairing::server(server, vec![alice], None)?
            )
            .is_err()
        );
    }
    assert!(
        handshake(
            pairing::client(&a, bob, None)?,
            pairing::server(&b, vec![alice], Some(stranger.pin()?))?
        )
        .is_err()
    );
    Ok(())
}

#[test]
fn frames_accept_every_split_and_coalescing_and_reject_bad_data() -> Result<()> {
    let messages = ["hello", "邀请", "ack"];
    let bytes = messages
        .iter()
        .map(encode)
        .collect::<Result<Vec<_>>>()?
        .concat();
    for chunk in 1..=bytes.len() {
        let mut decoder = Decoder::default();
        let mut received = Vec::new();
        for part in bytes.chunks(chunk) {
            received.extend(decoder.push::<String>(part)?);
        }
        assert_eq!(received, messages);
        assert!(!decoder.partial());
    }
    for size in [0, (MAX_FRAME + 1) as u32, u32::MAX] {
        assert!(
            Decoder::default()
                .push::<String>(&size.to_be_bytes())
                .is_err()
        );
    }
    assert!(
        Decoder::default()
            .push::<String>(b"\x00\x00\x00\x01!")
            .is_err()
    );
    assert!(encode(&"x".repeat(MAX_FRAME)).is_err());
    Ok(())
}

#[test]
fn longest_recovery_log_fits_a_single_bounded_frame() -> Result<()> {
    // Encoding bound only. All numbers use their largest legal decimal width.
    // Include a full signature and a two-digit placement even for pass slots.
    let setup = Setup {
        id: [255; 16],
        rules: aeroboard::game::RULES,
        initial: Board::INITIAL,
        players: Some([[254; 32], [255; 32]]),
    };
    let head = Stamp {
        id: setup.id,
        seq: MAX_PLIES as u16,
        digest: [255; 32],
    };
    let ply = Ply {
        action: Action::Place(63),
        signature: Some("ff".repeat(64)),
    };
    let packet = Packet::from(Message::History(History {
        setup,
        log: vec![ply; MAX_PLIES],
        head,
        confirmed: head,
    }));
    let bytes = encode(&packet)?;
    assert!(bytes.len() <= MAX_FRAME + 4);
    let mut decoder = Decoder::default();
    let mut frames = Vec::new();
    for chunk in bytes.chunks(4096) {
        frames.extend(decoder.push::<Packet>(chunk)?);
    }
    assert_eq!(frames, [packet]);
    assert!(!decoder.partial());
    Ok(())
}
