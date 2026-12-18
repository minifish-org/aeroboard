import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class EngineTests: XCTestCase {
    func testSameDeviceBothSeatsPassReplayAndSwap() throws {
        let first = try Client()
        defer { first.close() }
        first.send(.sameDevice)
        let start = try first.table(0, playable: true)
        XCTAssertTrue(start.sameDevice)
        XCTAssertEqual(start.us, .black)
        XCTAssertEqual(start.legal, Board.initial.legal)
        first.send(.place(start.position, 27))  // occupied
        first.send(.place(start.position, 26))  // C4
        first.send(.place(start.position, 19))  // stale tap
        let white = try first.table(1, playable: true)
        XCTAssertEqual(white.turn, .white)
        XCTAssertEqual(white.legal.nonzeroBitCount, 3)
        first.send(.suspend(true))
        let suspended = try first.wait("Shared board suspended") { $0.table?.legal == 0 }
        XCTAssertEqual(suspended.table?.position, white.position)
        XCTAssertNil(suspended.nearby)
        first.close(keepFiles: true)

        let other = try Client(using: first.store)
        defer { other.close(keepFiles: true) }
        let home = try other.wait("Local save") { $0.games.count == 1 }
        let save = try XCTUnwrap(home.games.first)
        XCTAssertEqual(save.title, "Reversi · Same device")
        XCTAssertEqual(save.detail, "Move 1 · White to play")
        XCTAssertFalse(save.isNearby)
        other.send(.resume(save.id))
        var screen = try other.table(1, playable: true)
        XCTAssertEqual(screen.position, white.position)
        var board = try XCTUnwrap(Board.initial.applying(.place(26)))
        var actions: [Action] = [.place(26)]
        while !board.finished {
            XCTAssertEqual(screen.turn, board.turn)
            XCTAssertEqual(screen.legal, board.legal)
            let square = board.legal.trailingZeroBitCount
            let action = Action.place(square)
            other.send(.place(screen.position, square))
            actions.append(action)
            board = try XCTUnwrap(board.applying(action))
            let pass = board.mustPass
            if pass {
                actions.append(.pass)
                board = try XCTUnwrap(board.applying(.pass))
            }
            screen = try other.table(actions.count)
            XCTAssertEqual(screen.sequence, actions.count)
            XCTAssertEqual(screen.passed, pass ? board.turn.other : nil)
        }
        XCTAssertTrue(actions.contains(.pass))
        XCTAssertTrue(screen.finished)
        XCTAssertEqual(screen.legal, 0)
        let original = try other.store.load(start.position.id)
        XCTAssertEqual(original.log.map(\.action), actions)
        XCTAssertEqual(original.board, board)
        XCTAssertEqual(original.stamp, screen.position)
        XCTAssertTrue(original.sameDevice)
        XCTAssertNil(original.key)
        XCTAssertNil(original.level)
        XCTAssertEqual(original.log.filter { $0.signature != nil }.count, 0)
        XCTAssertThrowsError(try original.history())
        XCTAssertThrowsError(try original.branch(.easy))
        other.send(.rematch)
        let rematch = try other.wait("Alternating first player") { $0.table?.sequence == 0 }
        XCTAssertNil(rematch.nearby)
        XCTAssertTrue(try XCTUnwrap(rematch.table).sameDevice)
        XCTAssertEqual(rematch.table?.us, .white)
        XCTAssertEqual(rematch.table?.turn, .black)
        XCTAssertEqual(rematch.table?.legal, Board.initial.legal)
        XCTAssertNotEqual(rematch.table?.position.id, start.position.id)
        XCTAssertEqual(try other.store.load(start.position.id), original)
        XCTAssertEqual(try other.store.list().games.count, 2)
    }

    func testLeavingAIForSameDeviceDoesNotStealWhitesTurn() throws {
        let client = try Client()
        defer { client.close() }
        client.send(.new(.medium))
        let ai = try client.table(0, playable: true)
        client.send(.place(ai.position, 26))
        client.send(.sameDevice)
        let local = try XCTUnwrap(client.wait("Local, no computer") { $0.table?.sameDevice == true }.table)
        client.send(.place(local.position, 26))
        let white = try client.table(1, playable: true)
        client.send(.place(white.position, white.legal.trailingZeroBitCount))
        let black = try client.table(2, playable: true)
        XCTAssertEqual(black.turn, .black)
        XCTAssertEqual(black.lastSide, .white)
        client.send(.rematch)
        let restart = try client.wait("New local game") { $0.table?.sequence == 0 }
        XCTAssertNil(restart.nearby)
        XCTAssertEqual(restart.table?.us, .black)
        XCTAssertTrue(try XCTUnwrap(restart.table).sameDevice)
        XCTAssertEqual(try client.store.load(ai.position.id).log.count, 1)
        XCTAssertEqual(try client.store.load(local.position.id).log.count, 2)
        XCTAssertEqual(localResult(black: 32, white: 32), "Draw")
        XCTAssertEqual(localResult(black: 33, white: 31), "Black wins")
        XCTAssertEqual(localResult(black: 12, white: 51), "White wins")
    }

    func testFreshLaunchDoubleTapPauseAndReopen() throws {
        let first = try Client()
        defer { first.close() }
        let welcome = try first.wait("home") { $0.table == nil }
        XCTAssertTrue(welcome.games.isEmpty)
        XCTAssertNil(welcome.nearby)
        first.send(.new(.medium))
        let opening = try first.table(0, playable: true)
        first.send(.place(opening.position, -1))
        first.send(.place(opening.position, 27))
        first.send(.place(opening.position, 26))
        first.send(.place(opening.position, 19))
        let after = try first.table(2, playable: true)
        XCTAssertEqual(after.last, 20)
        XCTAssertEqual(after.lastSide, .white)
        XCTAssertEqual(after.turn, .black)
        first.send(.place(opening.position, after.legal.trailingZeroBitCount))
        first.send(.suspend(true))
        let suspended = try first.wait("suspended") { $0.table?.legal == 0 }
        XCTAssertEqual(suspended.table?.position, after.position)
        first.send(.suspend(false))
        _ = try first.table(2, playable: true)
        first.close(keepFiles: true)
        let second = try Client(using: first.store)
        defer { second.close(keepFiles: true) }
        let home = try second.wait("saved match") { $0.games.count == 1 }
        XCTAssertNil(home.nearby)
        second.send(.resume(try XCTUnwrap(home.games.first).id))
        XCTAssertEqual(try second.table(2, playable: true).position, after.position)
        second.send(.rematch)
        let fresh = try second.wait("restart") { $0.table?.sequence == 0 }
        XCTAssertNotEqual(fresh.table?.position.id, after.position.id)
        XCTAssertNil(fresh.nearby)
    }

    func testNavigationCancelsStaleAIAndResumeRestartsIt() throws {
        let client = try Client()
        defer { client.close() }
        client.send(.new(.hard))
        let first = try client.table(0, playable: true)
        client.send(.place(first.position, 26))
        client.send(.home)
        let home = try client.wait("interrupted search") { $0.table == nil && $0.games.count == 1 }
        let item = try XCTUnwrap(home.games.first)
        XCTAssertEqual(item.sequence, 1)
        client.send(.new(.easy))
        let next = try client.table(0, playable: true)
        client.send(.place(next.position, 26))
        _ = try client.table(2, playable: true)
        XCTAssertEqual(try client.store.load(first.position.id).log.count, 1)
        client.send(.home)
        _ = try client.wait("two saves") { $0.table == nil && $0.games.count == 2 }
        client.send(.resume(item.id))
        let resumed = try client.table(2, playable: true)
        XCTAssertEqual(resumed.position.id, first.position.id)
        XCTAssertEqual(resumed.level, .hard)
    }
}
