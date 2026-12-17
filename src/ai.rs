//! Deterministic, bounded negamax. Each iteration either completes or the
//! previous answer stands. No randomness, time source or network is needed.
use crate::rules::{Action, Board, squares};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Level {
    Easy,
    Medium,
    Hard,
}

impl Level {
    pub fn label(self) -> &'static str {
        match self {
            Self::Easy => "Easy",
            Self::Medium => "Medium",
            Self::Hard => "Hard",
        }
    }

    pub fn budget(self) -> Budget {
        match self {
            Self::Easy => Budget {
                depth: 1,
                nodes: 128,
            },
            Self::Medium => Budget {
                depth: 3,
                nodes: 4_000,
            },
            Self::Hard => Budget {
                depth: 6,
                nodes: 40_000,
            },
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Budget {
    pub depth: u8,
    pub nodes: u32,
}

const CORNERS: u64 = 0x8100_0000_0000_0081;
const INF: i32 = 100_000;

struct Search<'a> {
    left: u32,
    cancelled: &'a AtomicBool,
}

impl Search<'_> {
    fn visit(&mut self, board: Board, depth: u8, mut alpha: i32, beta: i32) -> Option<i32> {
        if self.left == 0 || self.cancelled.load(Ordering::Relaxed) {
            return None;
        }
        self.left -= 1;
        let legal = board.legal();
        let us = board.turn();
        let them = us.other();
        let diff = board.score(us) as i32 - board.score(them) as i32;
        if legal == 0 {
            if let Some(next) = board.apply(Action::Pass) {
                return Some(-self.visit(next, depth, -beta, -alpha)?);
            }
            return Some(diff.signum() * 10_000 + diff);
        }
        if depth == 0 {
            let mobility = legal.count_ones() as i32 - board.legal_for(them).count_ones() as i32;
            let corners = |side| (board.discs(side) & CORNERS).count_ones() as i32;
            return Some(90 * (corners(us) - corners(them)) + 8 * mobility + diff);
        }
        let mut best = -INF;
        for square in squares(legal & CORNERS).chain(squares(legal & !CORNERS)) {
            let next = board.apply(Action::Place(square))?;
            best = best.max(-self.visit(next, depth - 1, -beta, -alpha)?);
            alpha = alpha.max(best);
            if alpha >= beta {
                break;
            }
        }
        Some(best)
    }
}

/// Returns None for a terminal board or cancelled search. A valid fallback is
/// available even at zero budget. Ties are resolved in A1..H8 index order.
pub fn choose(board: Board, budget: Budget, cancelled: &AtomicBool) -> Option<Action> {
    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    let legal = board.legal();
    if legal == 0 {
        return board.must_pass().then_some(Action::Pass);
    }
    let mut search = Search {
        left: budget.nodes,
        cancelled,
    };
    let mut answer = Action::Place(squares(legal).next()?);
    'deepen: for depth in 1..=budget.depth.min(60) {
        let mut best = -INF;
        let mut candidate = answer;
        for square in squares(legal) {
            let action = Action::Place(square);
            let Some(value) = search.visit(board.apply(action)?, depth - 1, -INF, -best) else {
                break 'deepen;
            };
            if -value > best {
                best = -value;
                candidate = action;
            }
        }
        answer = candidate;
        if best.abs() >= 10_000 {
            break;
        }
    }
    (!cancelled.load(Ordering::Relaxed)).then_some(answer)
}
