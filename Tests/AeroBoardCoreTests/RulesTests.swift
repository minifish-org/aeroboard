import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class RulesTests: XCTestCase {
    func testOpeningAndIllegalActions() throws {
        let board = Board.initial
        XCTAssertEqual(Array(Squares(board.black)).map(coordinate), ["E4", "D5"])
        XCTAssertEqual(Array(Squares(board.white)).map(coordinate), ["D4", "E5"])
        XCTAssertEqual(Array(Squares(board.legal)).map(coordinate), ["D3", "C4", "F5", "E6"])
        let next = try XCTUnwrap(board.applying(.place(26)))
        XCTAssertEqual(next.score(.black), 4)
        XCTAssertEqual(next.score(.white), 1)
        XCTAssertEqual(next.turn, .white)
        var search = Search(.medium)
        XCTAssertEqual(search.choose(on: next), .place(20))
        for action in [Action.pass, .place(-1), .place(27), .place(0), .place(64), .place(.max)] {
            XCTAssertNil(board.applying(action))
        }
        XCTAssertNil(Board(black: 1, white: 1, turn: .black))
    }

    func testEdgesAndEightDirections() throws {
        for (own, enemy, target) in [(6, 7, 8), (9, 8, 7), (14, 23, 32), (17, 24, 31), (9, 16, 23)] {
            let board = try XCTUnwrap(Board(black: 1 << own, white: 1 << enemy, turn: .black))
            XCTAssertEqual(board.legal & (1 << target), 0)
            XCTAssertNil(board.applying(.place(target)))
        }
        func bits(_ indices: [Int]) -> UInt64 { indices.reduce(0) { $0 | (1 << $1) } }
        let ring = bits([18, 19, 20, 26, 28, 34, 35, 36])
        let brackets = bits([9, 11, 13, 25, 29, 41, 43, 45])
        let all = Board(black: brackets, white: ring, turn: .black)?.applying(.place(27))
        XCTAssertEqual(all?.score(.black), 17)
        XCTAssertEqual(all?.score(.white), 0)
        XCTAssertEqual(Board(black: 1, white: 0x7e, turn: .black)?.applying(.place(7))?.black, 0xff)
    }

    func testForcedPassEarlyFinishAndDraw() throws {
        let board = try XCTUnwrap(Board(black: 2, white: 1, turn: .black))
        XCTAssertTrue(board.mustPass)
        var search = Search(.easy)
        XCTAssertEqual(search.choose(on: board), .pass)
        let passed = try XCTUnwrap(board.applying(.pass))
        XCTAssertEqual(passed.turn, .white)
        XCTAssertEqual(passed.legal, 4)
        let end = try XCTUnwrap(passed.applying(.place(2)))
        XCTAssertTrue(end.finished)
        XCTAssertNil(end.applying(.pass))
        XCTAssertEqual(end.score(.white), 3)
        let draw = try XCTUnwrap(Board(black: 0xffff_ffff, white: 0xffff_ffff_0000_0000, turn: .black))
        XCTAssertTrue(draw.finished)
        XCTAssertEqual(draw.score(.black), draw.score(.white))
        XCTAssertNil(search.choose(on: draw))
    }

    /// Independent reference with explicit coordinates and array cells, no bit shifts across edges.
    private func reference(_ grid: [Side?], _ side: Side, _ index: Int) -> [Side?]? {
        guard grid[index] == nil else { return nil }
        var result = grid
        var captures = 0
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                var x = index % 8 + dx
                var y = index / 8 + dy
                var line: [Int] = []
                while (0...7).contains(x) && (0...7).contains(y) {
                    let cell = y * 8 + x
                    if grid[cell] == side {
                        for captured in line { result[captured] = side }
                        captures += line.count
                        break
                    }
                    if grid[cell] == nil { break }
                    line.append(cell)
                    x += dx
                    y += dy
                }
            }
        }
        result[index] = side
        return captures == 0 ? nil : result
    }

    func testGeneratedPositionsAgainstReference() throws {
        func grid(_ board: Board) -> [Side?] {
            (0..<64).map {
                let mask = UInt64(1) << $0
                if mask & board.black != 0 { return .black }
                return mask & board.white != 0 ? .white : nil
            }
        }
        var seed: UInt64 = 72
        for _ in 0..<24 {
            var board = Board.initial
            for _ in 0..<120 {
                let cells = grid(board)
                for side in [Side.black, .white] {
                    var legal: UInt64 = 0
                    for index in 0..<64 {
                        let after = reference(cells, side, index)
                        if after != nil { legal |= 1 << index }
                        if side == board.turn {
                            let played = board.applying(.place(index))
                            XCTAssertEqual(played.map(grid), after)
                        }
                    }
                    XCTAssertEqual(board.legal(for: side), legal)
                }
                guard !board.finished else { break }
                seed = seed &* 6_364_136_223_846_793_005 &+ 1
                let choices = Array(Squares(board.legal))
                let action = choices.isEmpty ? Action.pass : .place(choices[Int(seed % UInt64(choices.count))])
                board = try XCTUnwrap(board.applying(action))
            }
            XCTAssertTrue(board.finished)
        }
    }

    func testBoundedRepeatableSelfPlay() throws {
        func play(_ level: Level) throws -> [Action] {
            var board = Board.initial
            var history: [Action] = []
            while !board.finished && history.count < 120 {
                var search = Search(level)
                let choice = try XCTUnwrap(search.choose(on: board))
                XCTAssertGreaterThanOrEqual(search.remaining, 0)
                board = try XCTUnwrap(board.applying(choice))
                XCTAssertEqual(board.black & board.white, 0)
                history.append(choice)
            }
            XCTAssertTrue(board.finished)
            return history
        }
        for level in Level.allCases { XCTAssertEqual(try play(level), try play(level)) }
    }

    func testCancelSearch() async {
        let job = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            var search = Search(.hard)
            return search.choose(on: .initial)
        }
        let result = await job.value
        XCTAssertNil(result)
    }
}
