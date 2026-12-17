//! A1 is bit 0 (top left). Files A..H increase the bit index by 1,
//! ranks 1..8 by 8. A board is immutable and every accepted action,
//! including a forced pass, toggles the side to move exactly once.
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Side {
    Black,
    White,
}

impl Side {
    pub const fn other(self) -> Self {
        match self {
            Self::Black => Self::White,
            Self::White => Self::Black,
        }
    }

    pub const fn label(self) -> &'static str {
        match self {
            Self::Black => "Black",
            Self::White => "White",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Action {
    Place(u8),
    Pass,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct Board {
    black: u64,
    white: u64,
    turn: Side,
}

// A malformed deserialization can never manufacture overlapping discs.
impl<'de> Deserialize<'de> for Board {
    fn deserialize<D: serde::Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Bits {
            black: u64,
            white: u64,
            turn: Side,
        }
        let b = Bits::deserialize(deserializer)?;
        Self::from_bits(b.black, b.white, b.turn)
            .ok_or_else(|| serde::de::Error::custom("Overlapping discs"))
    }
}

const A: u64 = 0x0101_0101_0101_0101;
const H: u64 = A << 7;
const DIRECTIONS: [i8; 8] = [-9, -8, -7, -1, 1, 7, 8, 9];

#[inline]
fn shift(discs: u64, direction: i8) -> u64 {
    let masked = match direction {
        -9 | -1 | 7 => discs & !A,
        -7 | 1 | 9 => discs & !H,
        _ => discs,
    };
    if direction < 0 {
        masked >> -direction
    } else {
        masked << direction
    }
}

pub fn squares(mut mask: u64) -> impl Iterator<Item = u8> {
    std::iter::from_fn(move || {
        if mask == 0 {
            return None;
        }
        let square = mask.trailing_zeros() as u8;
        mask &= mask - 1;
        Some(square)
    })
}

pub fn coordinate(square: u8) -> String {
    format!("{}{}", (b'A' + square % 8) as char, 1 + square / 8)
}

impl Board {
    pub const INITIAL: Self = Self {
        black: (1 << 35) | (1 << 28), // D5, E4
        white: (1 << 27) | (1 << 36), // D4, E5
        turn: Side::Black,
    };

    pub fn from_bits(black: u64, white: u64, turn: Side) -> Option<Self> {
        (black & white == 0).then_some(Self { black, white, turn })
    }

    pub fn turn(self) -> Side {
        self.turn
    }

    pub fn discs(self, side: Side) -> u64 {
        match side {
            Side::Black => self.black,
            Side::White => self.white,
        }
    }

    pub fn score(self, side: Side) -> u32 {
        self.discs(side).count_ones()
    }

    pub fn at(self, square: u8) -> Option<Side> {
        let bit = 1u64.checked_shl(square.into())?;
        [Side::Black, Side::White]
            .into_iter()
            .find(|&side| self.discs(side) & bit != 0)
    }

    pub fn legal_for(self, side: Side) -> u64 {
        let own = self.discs(side);
        let enemy = self.discs(side.other());
        let mut targets = 0;
        for d in DIRECTIONS {
            let mut run = shift(own, d) & enemy;
            // At most six bracketed discs fit on any file, rank or diagonal.
            for _ in 0..5 {
                run |= shift(run, d) & enemy;
            }
            targets |= shift(run, d);
        }
        targets & !(own | enemy)
    }

    pub fn legal(self) -> u64 {
        self.legal_for(self.turn)
    }

    pub fn finished(self) -> bool {
        self.legal() == 0 && self.legal_for(self.turn.other()) == 0
    }

    pub fn must_pass(self) -> bool {
        self.legal() == 0 && self.legal_for(self.turn.other()) != 0
    }

    pub fn apply(self, action: Action) -> Option<Self> {
        let turn = self.turn.other();
        let Action::Place(square) = action else {
            return self.must_pass().then_some(Self { turn, ..self });
        };
        let placed = 1u64.checked_shl(square.into())?;
        if placed & (self.black | self.white) != 0 {
            return None;
        }
        let own = self.discs(self.turn);
        let enemy = self.discs(turn);
        let mut flips = 0;
        for d in DIRECTIONS {
            let mut cursor = shift(placed, d);
            let mut run = 0;
            while cursor & enemy != 0 {
                run |= cursor;
                cursor = shift(cursor, d);
            }
            if cursor & own != 0 {
                flips |= run;
            }
        }
        if flips == 0 {
            return None;
        }
        let mine = own | placed | flips;
        let theirs = enemy & !flips;
        Some(match self.turn {
            Side::Black => Self {
                black: mine,
                white: theirs,
                turn,
            },
            Side::White => Self {
                black: theirs,
                white: mine,
                turn,
            },
        })
    }
}
