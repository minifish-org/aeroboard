use aeroboard::{
    ai::{self, Budget, Level},
    rules::{
        Action::{self, Pass, Place},
        Board,
        Side::{self, Black, White},
        coordinate, squares,
    },
};
use std::sync::atomic::AtomicBool;

#[test]
fn opening_and_invalid_actions() {
    let board = Board::INITIAL;
    assert_eq!(board.turn(), Black);
    assert_eq!(
        squares(board.legal()).map(coordinate).collect::<Vec<_>>(),
        ["D3", "C4", "F5", "E6"]
    );
    assert_eq!(
        (board.at(35), board.at(28), board.at(27), board.at(36)),
        (Some(Black), Some(Black), Some(White), Some(White))
    );
    let next = board.apply(Place(26)).unwrap();
    assert_eq!(next.at(27), Some(Black));
    assert_eq!(next.turn(), White);
    assert_eq!((next.score(Black), next.score(White)), (4, 1));
    for action in [Pass, Place(27), Place(0), Place(64), Place(255)] {
        assert_eq!(board.apply(action), None);
        assert_eq!(board, Board::INITIAL);
    }
    assert!(Board::from_bits(1, 1, Black).is_none());
    assert!(serde_json::from_str::<Board>(r#"{"black":1,"white":1,"turn":"black"}"#).is_err());
}

#[test]
fn edges_brackets_and_all_directions() {
    for (own, enemy, target) in [
        (6, 7, 8),
        (9, 8, 7),
        (14, 23, 32),
        (17, 24, 31),
        (9, 16, 23),
    ] {
        let b = Board::from_bits(1 << own, 1 << enemy, Black).unwrap();
        assert_eq!(b.legal() & 1 << target, 0);
        assert!(b.apply(Place(target)).is_none());
    }
    let bits = |indices: &[u8]| indices.iter().fold(0u64, |n, i| n | (1 << i));
    let ring = bits(&[18, 19, 20, 26, 28, 34, 35, 36]);
    let brackets = bits(&[9, 11, 13, 25, 29, 41, 43, 45]);
    let b = Board::from_bits(brackets, ring, Black)
        .unwrap()
        .apply(Place(27))
        .unwrap();
    assert_eq!(b.score(Black), 17);
    assert_eq!(b.score(White), 0);
    let row = Board::from_bits(1, 0x7e, Black).unwrap();
    assert_eq!(row.apply(Place(7)).unwrap().discs(Black), 0xff);
}

#[test]
fn forced_pass_early_finish_and_draw() {
    let b = Board::from_bits(2, 1, Black).unwrap();
    assert!(b.must_pass());
    let passed = b.apply(Pass).unwrap();
    assert_eq!(passed.turn(), White);
    assert_eq!(passed.legal(), 4);
    assert_eq!(
        Some(Pass),
        ai::choose(b, Level::Easy.budget(), &AtomicBool::new(false))
    );
    let end = passed.apply(Place(2)).unwrap();
    assert!(end.finished() && end.score(White) == 3);
    assert_eq!(end.apply(Pass), None);
    assert!(ai::choose(end, Level::Easy.budget(), &AtomicBool::new(false)).is_none());
    let draw = Board::from_bits(0xffff_ffff, 0xffff_ffff_0000_0000, Black).unwrap();
    assert!(draw.finished());
    assert_eq!(draw.score(Black), draw.score(White));
}

// Independent row/column stepping, without bit shifts for directional moves.
fn reference(board: Board, side: Side, index: u8) -> Option<Board> {
    if board.at(index).is_some() {
        return None;
    }
    let mut captured = Vec::new();
    for dx in -1..=1 {
        for dy in -1..=1 {
            if dx == 0 && dy == 0 {
                continue;
            }
            let mut x = i32::from(index % 8);
            let mut y = i32::from(index / 8);
            let mut run = Vec::new();
            loop {
                x += dx;
                y += dy;
                if !(0..8).contains(&x) || !(0..8).contains(&y) {
                    break;
                }
                let i = (y * 8 + x) as u8;
                match board.at(i) {
                    None => break,
                    Some(owner) if owner == side => {
                        captured.extend(run);
                        break;
                    }
                    Some(_) => run.push(i),
                }
            }
        }
    }
    if captured.is_empty() {
        return None;
    }
    let mut black = board.discs(Black);
    let mut white = board.discs(White);
    captured.push(index);
    for i in captured {
        let bit = 1u64 << i;
        if side == Black {
            black |= bit;
            white &= !bit;
        } else {
            black &= !bit;
            white |= bit;
        }
    }
    Board::from_bits(black, white, side.other())
}

#[test]
fn bitboards_match_reference_over_reachable_positions() {
    let mut seed = 291_735u64;
    let mut positions = 0;
    for _ in 0..72 {
        let mut b = Board::INITIAL;
        loop {
            positions += 1;
            for side in [Black, White] {
                let mut mask = 0;
                for i in 0..64 {
                    let expected = reference(b, side, i);
                    if expected.is_some() {
                        mask |= 1u64 << i;
                    }
                    if side == b.turn() {
                        assert_eq!(expected, b.apply(Place(i)));
                    }
                }
                assert_eq!(b.legal_for(side), mask);
            }
            if b.finished() {
                break;
            }
            let moves = b.legal();
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            let action = if moves == 0 {
                Pass
            } else {
                Place(
                    squares(moves)
                        .nth((seed >> 32) as usize % moves.count_ones() as usize)
                        .unwrap(),
                )
            };
            b = b.apply(action).unwrap();
        }
    }
    assert!(positions > 4_000);
}

fn play(budget: Budget) -> (Board, Vec<Action>) {
    let mut board = Board::INITIAL;
    let mut actions = Vec::new();
    while !board.finished() {
        let action = ai::choose(board, budget, &AtomicBool::new(false)).unwrap();
        assert!(actions.len() < 120);
        assert_eq!(board.discs(Black) & board.discs(White), 0);
        board = board.apply(action).unwrap();
        actions.push(action);
    }
    assert_eq!(board.discs(Black) & board.discs(White), 0);
    assert!(ai::choose(board, budget, &AtomicBool::new(false)).is_none());
    (board, actions)
}

#[test]
fn bounded_repeatable_self_play_and_cancellation() {
    for level in [Level::Easy, Level::Medium, Level::Hard] {
        let budget = level.budget();
        let game = play(budget);
        assert_eq!(game, play(budget));
        println!(
            "{level:?} {} actions, {}–{}",
            game.1.len(),
            game.0.score(Black),
            game.0.score(White)
        );
        assert_eq!(
            ai::choose(Board::INITIAL, budget, &AtomicBool::new(true)),
            None
        );
    }
    let fallback = Budget { depth: 6, nodes: 0 };
    assert_eq!(
        ai::choose(Board::INITIAL, fallback, &AtomicBool::new(false)),
        Some(Place(19))
    );
}
