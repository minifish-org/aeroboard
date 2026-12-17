//! One bilateral conversation over one authenticated, ordered TLS stream.
//! All public results are messages ready to send *after* the store commits.
use crate::{
    game::{History, Match, Setup, Stamp, Step},
    pairing::{Pin, Secret},
    rules::Side,
    store::Store,
};
use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};

pub const VERSION: u16 = 1;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Packet {
    pub version: u16,
    pub message: Message,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Message {
    Invite(Setup),
    Verified(Stamp),
    Decline,
    History(History),
    Ready(Stamp),
    Action(Step),
    Ack(Stamp),
    Rematch(Setup),
    NoRematch,
    Ping,
    Pong,
    Leave,
}

impl From<Message> for Packet {
    fn from(message: Message) -> Self {
        Self {
            version: VERSION,
            message,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    AwaitInvite,
    Verify { incoming: bool, confirmed: bool },
    Recovering,
    Starting,
    Playing,
    Offering,
    Offered,
}

pub struct Session {
    local: Secret,
    remote: Pin,
    phase: Phase,
    proposal: Option<Match>,
    peer_verified: bool,
}

impl Session {
    /// The caller must obtain the pin from the completed mutual TLS handshake.
    /// A saved game is resumed only on a new channel pinned to that opponent.
    pub fn open(
        local: Secret,
        remote: Pin,
        outgoing: bool,
        saved: Option<&Match>,
    ) -> Result<(Self, Option<Message>)> {
        let mut session = Self {
            local,
            remote,
            phase: Phase::AwaitInvite,
            proposal: None,
            peer_verified: false,
        };
        let first = if let Some(game) = saved {
            ensure!(
                game.key() == Some(&session.local)
                    && game.setup().pin(game.us().other())? == remote,
                "Wrong reconnect identity"
            );
            session.phase = Phase::Recovering;
            Some(Message::History(game.history()?))
        } else if outgoing {
            let setup = Setup::new(Some([session.local.pin()?, remote]))?;
            session.propose(setup, Side::Black)?;
            session.phase = Phase::Verify {
                incoming: false,
                confirmed: false,
            };
            Some(Message::Invite(setup))
        } else {
            None
        };
        Ok((session, first))
    }

    pub fn phase(&self) -> Phase {
        self.phase
    }

    fn propose(&mut self, setup: Setup, us: Side) -> Result<()> {
        self.proposal = Some(Match::shared(setup, us, self.local.clone(), self.remote)?);
        Ok(())
    }

    fn proposed_head(&self) -> Result<Stamp> {
        Ok(self.proposal.as_ref().context("Missing proposal")?.stamp())
    }

    fn install(&mut self, store: &Store, current: &mut Option<Match>) -> Result<Message> {
        let game = self.proposal.take().context("Missing match")?;
        store.create(&game)?;
        let head = game.stamp();
        *current = Some(game);
        self.phase = Phase::Starting;
        Ok(Message::Ready(head))
    }

    /// Only called from the explicit code-comparison action on this device.
    pub fn confirm(&mut self, store: &Store, current: &mut Option<Match>) -> Result<Vec<Message>> {
        let Phase::Verify {
            incoming,
            confirmed: false,
        } = self.phase
        else {
            bail!("No invitation to confirm")
        };
        let mut messages = vec![Message::Verified(self.proposed_head()?)];
        self.phase = Phase::Verify {
            incoming,
            confirmed: true,
        };
        if self.peer_verified {
            messages.push(self.install(store, current)?);
        }
        Ok(messages)
    }

    pub fn rematch(&mut self, store: &Store, current: &mut Option<Match>) -> Result<Message> {
        let game = current.as_ref().context("No match")?;
        ensure!(
            game.board().finished() && !game.pending(),
            "Finish the game first"
        );
        match self.phase {
            Phase::Playing => {
                let mut players = game.setup().players.context("Not a shared game")?;
                players.reverse();
                let setup = Setup::new(Some(players))?;
                self.propose(setup, game.us().other())?;
                self.phase = Phase::Offering;
                Ok(Message::Rematch(setup))
            }
            Phase::Offered => self.install(store, current),
            _ => bail!("Rematch already requested"),
        }
    }

    pub fn decline_rematch(&mut self) -> Result<Message> {
        ensure!(self.phase == Phase::Offered, "No rematch offered");
        self.proposal = None;
        self.phase = Phase::Playing;
        Ok(Message::NoRematch)
    }

    pub fn receive(
        &mut self,
        store: &Store,
        current: &mut Option<Match>,
        packet: Packet,
    ) -> Result<Option<Message>> {
        ensure!(packet.version == VERSION, "Incompatible AeroBoard protocol");
        use Message::*;
        let reply = match (self.phase, packet.message) {
            (_, Ping) => Some(Pong),
            (_, Pong) => None,
            (_, Leave) => bail!("Player left the game"),
            (_, Decline) => bail!("Invitation declined"),
            (Phase::AwaitInvite, Invite(setup)) => {
                self.propose(setup, Side::White)?;
                self.phase = Phase::Verify {
                    incoming: true,
                    confirmed: false,
                };
                None
            }
            (Phase::Verify { confirmed, .. }, Verified(stamp)) => {
                ensure!(
                    self.proposed_head()? == stamp,
                    "Different starting positions"
                );
                self.peer_verified = true;
                if confirmed {
                    Some(self.install(store, current)?)
                } else {
                    None
                }
            }
            (Phase::Recovering, History(remote)) => {
                let game = current.as_mut().context("Missing local history")?;
                let stamp = store.update(game, |m| m.reconcile(&remote))?;
                self.phase = Phase::Starting;
                Some(Ready(stamp))
            }
            (Phase::Starting, Ready(stamp)) => {
                let game = current.as_mut().context("Missing match")?;
                ensure!(game.stamp() == stamp, "Players have different histories");
                store.update(game, |m| m.acknowledge(stamp))?;
                self.phase = Phase::Playing;
                None
            }
            // A final move or its receipt can be repeated while a rematch
            // is being negotiated. The finished game remains the current
            // one until acceptance, so its normal duplicate checks apply.
            (Phase::Playing | Phase::Offering | Phase::Offered, Action(step)) => {
                let game = current.as_mut().context("Missing match")?;
                Some(Ack(store.update(game, |m| m.receive(&step))?))
            }
            (Phase::Playing | Phase::Offering | Phase::Offered, Ack(stamp)) => {
                let game = current.as_mut().context("Missing match")?;
                store.update(game, |m| m.acknowledge(stamp))?;
                None
            }
            (Phase::Playing | Phase::Offering, Rematch(setup)) => {
                let game = current.as_ref().context("Missing match")?;
                ensure!(
                    game.board().finished() && !game.pending() && game.setup().id != setup.id,
                    "Invalid rematch offer"
                );
                let us = game.us();
                if self.phase == Phase::Playing {
                    self.propose(setup, us.other())?;
                    self.phase = Phase::Offered;
                    None
                } else if us == Side::White {
                    // Crossed requests are mutual consent. Old Black's ID wins.
                    self.propose(setup, us.other())?;
                    Some(self.install(store, current)?)
                } else {
                    None
                }
            }
            (Phase::Offering, Ready(stamp)) => {
                ensure!(stamp == self.proposed_head()?, "Different rematch");
                let reply = self.install(store, current)?;
                self.phase = Phase::Playing;
                Some(reply)
            }
            (Phase::Offering, NoRematch) => {
                self.proposal = None;
                self.phase = Phase::Playing;
                None
            }
            _ => bail!("Unexpected message for this match"),
        };
        Ok(reply)
    }
}
