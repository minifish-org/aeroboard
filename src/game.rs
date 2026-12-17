//! Portable match log. A signature commits to the complete prefix, so even a
//! multi-action recovery cannot invent moves on the local player's behalf.
use crate::{
    ai::Level,
    pairing::{self, Pin, Secret, random, sha256},
    rules::{Action, Board, Side},
};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};

pub type MatchId = [u8; 16];
pub const RULES: u16 = 1;
pub const MAX_PLIES: usize = 120; // ≤60 placements, at most one pass before each.

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Setup {
    pub id: MatchId,
    pub rules: u16,
    pub initial: Board,
    /// Black first. Offline games have no network identities.
    pub players: Option<[Pin; 2]>,
}

impl Setup {
    pub fn new(players: Option<[Pin; 2]>) -> Result<Self> {
        Ok(Self {
            id: random()?,
            rules: RULES,
            initial: Board::INITIAL,
            players,
        })
    }

    pub fn validate(self) -> Result<()> {
        ensure!(self.rules == RULES, "Incompatible Reversi rules");
        ensure!(self.initial == Board::INITIAL, "Unexpected starting board");
        if let Some([a, b]) = self.players {
            ensure!(a != b, "Duplicate identity");
        }
        Ok(())
    }

    pub fn pin(self, side: Side) -> Result<Pin> {
        Ok(self.players.context("Offline match")?[side_index(side) as usize])
    }
}

fn side_index(side: Side) -> u8 {
    u8::from(side == Side::White)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Stamp {
    pub id: MatchId,
    pub seq: u16,
    pub digest: [u8; 32],
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Ply {
    pub action: Action,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signature: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Step {
    pub player: Side,
    pub play: Ply,
    pub after: Stamp,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct History {
    pub setup: Setup,
    pub log: Vec<Ply>,
    pub head: Stamp,
    pub confirmed: Stamp,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Game {
    setup: Setup,
    log: Vec<Ply>,
    board: Board,
    digest: [u8; 32],
}

fn add_board(bytes: &mut Vec<u8>, board: Board) {
    bytes.extend(board.discs(Side::Black).to_be_bytes());
    bytes.extend(board.discs(Side::White).to_be_bytes());
    bytes.push(side_index(board.turn()));
}

impl Game {
    fn start(setup: Setup) -> Result<Self> {
        setup.validate()?;
        let mut bytes = b"AeroBoard/Reversi/v1\0".to_vec();
        bytes.extend(setup.id);
        bytes.extend(setup.rules.to_be_bytes());
        add_board(&mut bytes, setup.initial);
        if let Some([black, white]) = setup.players {
            bytes.extend(black);
            bytes.extend(white);
        }
        Ok(Self {
            board: setup.initial,
            setup,
            log: vec![],
            digest: sha256(&bytes),
        })
    }

    fn stamp(&self) -> Stamp {
        Stamp {
            id: self.setup.id,
            seq: self.log.len() as u16,
            digest: self.digest,
        }
    }

    fn preview(&self, action: Action) -> Result<(Board, Stamp)> {
        ensure!(self.log.len() < MAX_PLIES, "Action limit exceeded");
        let next = self.board.apply(action).context("Illegal action")?;
        let seq = self.log.len() as u16 + 1;
        let mut bytes = self.digest.to_vec();
        bytes.extend(seq.to_be_bytes());
        bytes.push(side_index(self.board.turn()));
        bytes.push(match action {
            Action::Place(i) => i,
            Action::Pass => 255,
        });
        add_board(&mut bytes, next);
        Ok((
            next,
            Stamp {
                id: self.setup.id,
                seq,
                digest: sha256(&bytes),
            },
        ))
    }

    fn append(&mut self, play: Ply) -> Result<Stamp> {
        let (board, stamp) = self.preview(play.action)?;
        if self.setup.players.is_some() {
            let pin = self.setup.pin(self.board.turn())?;
            pairing::verify(
                pin,
                &stamp.digest,
                play.signature.as_deref().context("Missing signature")?,
            )?;
        } else {
            ensure!(play.signature.is_none(), "Unexpected signature");
        }
        self.log.push(play);
        self.board = board;
        self.digest = stamp.digest;
        Ok(stamp)
    }

    fn replay(setup: Setup, log: &[Ply]) -> Result<Self> {
        ensure!(log.len() <= MAX_PLIES, "Action limit exceeded");
        let mut game = Self::start(setup)?;
        for play in log {
            game.append(play.clone())?;
        }
        Ok(game)
    }

    fn checkpoint(&self, seq: u16) -> Result<Stamp> {
        if seq == self.stamp().seq {
            return Ok(self.stamp());
        }
        let prefix = self
            .log
            .get(..seq as usize)
            .context("Unknown action number")?;
        Ok(Self::replay(self.setup, prefix)?.stamp())
    }
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
enum Opponent {
    Computer {
        level: Level,
        source: Option<MatchId>,
    },
    Nearby {
        key: Secret,
        confirmed: u16,
    },
}

/// Local state only. Only History, Step and Stamp go on the wire.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Match {
    game: Game,
    us: Side,
    opponent: Opponent,
}

impl Match {
    pub fn offline(us: Side, level: Level) -> Result<Self> {
        Ok(Self {
            game: Game::start(Setup::new(None)?)?,
            us,
            opponent: Opponent::Computer {
                level,
                source: None,
            },
        })
    }

    pub fn shared(setup: Setup, us: Side, key: Secret, verified_peer: Pin) -> Result<Self> {
        ensure!(
            setup.pin(us)? == key.pin()? && setup.pin(us.other())? == verified_peer,
            "Colors or identities disagree"
        );
        Ok(Self {
            game: Game::start(setup)?,
            us,
            opponent: Opponent::Nearby { key, confirmed: 0 },
        })
    }

    pub fn validate(&self) -> Result<()> {
        ensure!(
            Game::replay(self.setup(), self.log())? == self.game,
            "Saved position does not match replay"
        );
        match &self.opponent {
            Opponent::Computer { source, .. } => {
                ensure!(
                    self.setup().players.is_none() && *source != Some(self.setup().id),
                    "Invalid AI save"
                );
            }
            Opponent::Nearby { key, confirmed } => {
                ensure!(
                    key.pin()? == self.setup().pin(self.us)?,
                    "Wrong local pairing key"
                );
                let seq = self.stamp().seq;
                ensure!(
                    *confirmed == seq
                        || (confirmed.checked_add(1) == Some(seq)
                            && self.board().turn() != self.us),
                    "Invalid confirmation"
                );
            }
        }
        Ok(())
    }

    pub fn board(&self) -> Board {
        self.game.board
    }
    pub fn us(&self) -> Side {
        self.us
    }
    pub fn stamp(&self) -> Stamp {
        self.game.stamp()
    }
    pub fn setup(&self) -> Setup {
        self.game.setup
    }
    pub fn log(&self) -> &[Ply] {
        &self.game.log
    }
    pub fn level(&self) -> Option<Level> {
        match self.opponent {
            Opponent::Computer { level, .. } => Some(level),
            _ => None,
        }
    }
    pub fn branch_source(&self) -> Option<MatchId> {
        match self.opponent {
            Opponent::Computer { source, .. } => source,
            _ => None,
        }
    }
    pub fn key(&self) -> Option<&Secret> {
        match &self.opponent {
            Opponent::Nearby { key, .. } => Some(key),
            _ => None,
        }
    }
    pub fn confirmed(&self) -> u16 {
        match self.opponent {
            Opponent::Nearby { confirmed, .. } => confirmed,
            _ => self.stamp().seq,
        }
    }
    pub fn pending(&self) -> bool {
        self.confirmed() != self.stamp().seq
    }

    /// Keep the human match intact. Rebuild an unsigned offline log under a
    /// fresh ID, preserving the local color, every placement and forced pass.
    pub fn branch(&self, level: Level) -> Result<Self> {
        ensure!(self.key().is_some(), "Already playing AI");
        let mut fork = Self::offline(self.us, level)?;
        fork.opponent = Opponent::Computer {
            level,
            source: Some(self.setup().id),
        };
        for p in self.log() {
            fork.play(p.action)?;
        }
        Ok(fork)
    }

    pub fn play(&mut self, action: Action) -> Result<Step> {
        let player = self.board().turn();
        let signature = if let Some(key) = self.key() {
            ensure!(
                player == self.us && !self.pending(),
                "Wait for your opponent"
            );
            Some(key.sign(&self.game.preview(action)?.1.digest)?)
        } else {
            None
        };
        let play = Ply { action, signature };
        let after = self.game.append(play.clone())?;
        Ok(Step {
            player,
            play,
            after,
        })
    }

    /// Idempotent even after later actions. Never mutate before validating
    /// sequence, side, legality, resulting digest and signature.
    pub fn receive(&mut self, step: &Step) -> Result<Stamp> {
        let Step {
            player,
            play,
            after,
        } = step;
        ensure!(
            self.key().is_some() && *player == self.us.other(),
            "Invalid remote player"
        );
        ensure!(
            after.id == self.setup().id && after.seq > 0,
            "Wrong match or sequence"
        );
        let index = after.seq as usize - 1;
        if let Some(previous) = self.log().get(index) {
            ensure!(
                previous == play && self.game.checkpoint(after.seq)? == *after,
                "Conflicting duplicate"
            );
            ensure!(index % 2 == usize::from(side_index(*player)), "Wrong turn");
            return Ok(*after);
        }
        ensure!(index == self.log().len(), "Out of order");
        ensure!(*player == self.board().turn(), "Wrong turn");
        ensure!(
            self.game.preview(play.action)?.1 == *after,
            "Digest mismatch"
        );
        // A verified reply signs our exact prefix. If its separate ACK was
        // lost, the next signed action is also evidence of that receipt.
        let stamp = self.game.append(play.clone())?;
        self.confirm(stamp.seq);
        Ok(stamp)
    }

    fn confirm(&mut self, seq: u16) {
        if let Opponent::Nearby { confirmed, .. } = &mut self.opponent {
            *confirmed = (*confirmed).max(seq);
        }
    }

    pub fn acknowledge(&mut self, ack: Stamp) -> Result<()> {
        ensure!(
            self.key().is_some() && self.game.checkpoint(ack.seq)? == ack,
            "Invalid acknowledgement"
        );
        self.confirm(ack.seq);
        Ok(())
    }

    pub fn history(&self) -> Result<History> {
        ensure!(self.key().is_some(), "Offline games cannot sync");
        Ok(History {
            setup: self.setup(),
            log: self.log().to_vec(),
            head: self.stamp(),
            confirmed: self.game.checkpoint(self.confirmed())?,
        })
    }

    /// Exchange only actions. The two signed logs must be prefix-compatible.
    /// Keep our longer log until the other side acknowledges the same head.
    pub fn reconcile(&mut self, other: &History) -> Result<Stamp> {
        ensure!(
            self.key().is_some() && self.setup() == other.setup,
            "Different match or rules"
        );
        let remote = Game::replay(other.setup, &other.log)?;
        ensure!(
            remote.stamp() == other.head
                && remote.checkpoint(other.confirmed.seq)? == other.confirmed,
            "Invalid remote history"
        );
        ensure!(
            other.head == other.confirmed
                || (other.confirmed.seq + 1 == other.head.seq && remote.board.turn() == self.us),
            "Invalid remote confirmation"
        );
        let shared = self.log().len().min(other.log.len());
        ensure!(
            self.log()[..shared] == other.log[..shared],
            "Different move histories"
        );
        if other.log.len() > self.log().len() {
            self.game = remote;
        }
        self.confirm(other.head.seq);
        Ok(self.stamp())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn canonical_digest_vectors() -> Result<()> {
        // Independently calculated with SHA-256 over the byte layout in docs/nearby.md.
        let setup = Setup {
            id: std::array::from_fn(|i| i as u8),
            rules: 1,
            initial: Board::INITIAL,
            players: None,
        };
        let mut game = Game::start(setup)?;
        assert_eq!(
            hex::encode(game.digest),
            "3dff9236ac90f26a7c36c4d6595ded08b18752babbb1465002525c061d3760ac"
        );
        for (square, expected) in [
            (
                26,
                "182b39ac9271842085fa4bf2720008667a8e1bed6d6c3b8dd075b9259f08a1f3",
            ),
            (
                20,
                "f4f82811a2430fb75284ab55b047094e40793a60b230698519130ae61e2a87d6",
            ),
        ] {
            game.append(Ply {
                action: Action::Place(square),
                signature: None,
            })?;
            assert_eq!(hex::encode(game.digest), expected);
        }
        Ok(())
    }
}
