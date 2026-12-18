import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class EngineTests: XCTestCase {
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
