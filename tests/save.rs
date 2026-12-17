use aeroboard::{
    ai::Level,
    game::{Match, Setup},
    pairing::{Secret, sha256},
    rules::{
        Action::{self, Place},
        Side, squares,
    },
    store::Store,
};
use anyhow::Result;
use serde_json::Value;
use std::fs;

fn game_path(path: &std::path::Path, game: &Match) -> std::path::PathBuf {
    path.join(format!("{}.json", hex::encode(game.setup().id)))
}

#[test]
fn round_trip_every_turn_including_forced_passes_and_terminal_board() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let store = Store::new(dir.path());
    let mut m = Match::offline(Side::Black, Level::Medium)?;
    store.create(&m)?;
    while !m.board().finished() {
        let action = squares(m.board().legal())
            .next()
            .map_or(Action::Pass, Place);
        store.update(&mut m, |m| m.play(action))?;
        let reloaded = store.load(m.setup().id)?;
        assert!(m == reloaded);
    }
    assert!(m.log().iter().any(|p| p.action == Action::Pass));
    let library = store.list()?;
    assert!(library.entries[0].finished);
    assert_eq!(library.damaged, 0);
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            fs::metadata(game_path(dir.path(), &m))?
                .permissions()
                .mode()
                & 0o077,
            0
        );
    }
    Ok(())
}

#[test]
fn corrupt_incompatible_and_illegal_replay_are_preserved() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let store = Store::new(dir.path());
    let mut m = Match::offline(Side::Black, Level::Hard)?;
    m.play(Place(19))?;
    store.create(&m)?;
    let path = game_path(dir.path(), &m);
    let json: Value = serde_json::from_slice(&fs::read(&path)?)?;
    let mut unknown = json.clone();
    unknown["format"] = 99.into();
    let mut changed = json.clone();
    changed["data"]["game"]["board"]["black"] = 0.into();
    let mut forged = json.clone();
    forged["data"]["game"]["log"][0]["action"]["place"] = 0.into();
    // A valid checksum is insufficient: independently check replay below.
    for corrupt in [
        b"{".to_vec(),
        serde_json::to_vec(&unknown)?,
        serde_json::to_vec(&changed)?,
        serde_json::to_vec(&forged)?,
    ] {
        fs::write(&path, &corrupt)?;
        assert!(store.load(m.setup().id).is_err());
        assert_eq!(store.list()?.damaged, 1);
        assert!(store.create(&m).is_err());
        let old = m.clone();
        assert!(store.update(&mut m, |game| game.play(Place(18))).is_err());
        assert!(m == old);
        assert_eq!(fs::read(&path)?, corrupt);
    }
    let mut fake: Value = json;
    fake["data"]["game"]["digest"][0] =
        (fake["data"]["game"]["digest"][0].as_u64().unwrap() ^ 1).into();
    let data: Match = serde_json::from_value(fake["data"].clone())?;
    fake["checksum"] = serde_json::to_value(sha256(&serde_json::to_vec(&data)?))?;
    fs::write(&path, serde_json::to_vec(&fake)?)?;
    assert!(
        store
            .load(m.setup().id)
            .err()
            .unwrap()
            .to_string()
            .contains("replay")
    );
    Ok(())
}

#[test]
fn stale_writer_and_illegal_moves_do_not_commit() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let store = Store::new(dir.path());
    let mut m = Match::offline(Side::Black, Level::Easy)?;
    store.create(&m)?;
    let mut old = m.clone();
    store.update(&mut m, |m| m.play(Place(19)))?;
    assert!(store.update(&mut old, |m| m.play(Place(26))).is_err());
    assert!(old.log().is_empty());
    assert!(store.update(&mut m, |m| m.play(Place(19))).is_err());
    assert!(store.load(m.setup().id)? == m);
    Ok(())
}

#[test]
fn offline_fork_has_no_key_or_shared_id_and_preserves_the_original() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let store = Store::new(dir.path());
    let a = Secret::generate()?;
    let b = Secret::generate()?;
    let setup = Setup::new(Some([a.pin()?, b.pin()?]))?;
    let mut m = Match::shared(setup, Side::Black, a, b.pin()?)?;
    store.create(&m)?;
    store.update(&mut m, |m| m.play(Place(19)))?;
    let mut fork = m.branch(Level::Medium)?;
    assert_eq!(fork.board(), m.board());
    assert_ne!(fork.setup().id, setup.id);
    assert_eq!(fork.branch_source(), Some(setup.id));
    assert!(fork.key().is_none() && fork.history().is_err());
    store.create(&fork)?;
    store.update(&mut fork, |m| m.play(Place(18)))?;
    assert!(m == store.load(setup.id)?);
    assert!(fork == store.load(fork.setup().id)?);
    assert_eq!(store.list()?.entries.len(), 2);
    Ok(())
}
