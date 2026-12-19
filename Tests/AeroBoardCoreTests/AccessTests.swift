import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class AccessTests: XCTestCase {
    func testFreeLibraryAndNewTablePolicy() throws {
        XCTAssertTrue(GameAccess.free.canStart(.reversi))
        for game in [GameKind.route, .fleet] {
            XCTAssertFalse(GameAccess.free.canStart(game))
            XCTAssertTrue(GameAccess.full.canStart(game))
        }
        let client = try Client()
        defer { client.close() }
        client.send(.localRoute(3))
        client.send(.new(.easy))
        let solo = try client.table(0, playable: true)
        XCTAssertEqual(solo.level, .easy)
        client.send(.sameDevice)
        let shared = try client.wait("Free same-device Reversi") { $0.table?.sameDevice == true }
        XCTAssertEqual(shared.access, .free)
        XCTAssertNil(shared.nearby)
        client.send(.home)
        let library = try client.wait("Free library") { $0.table == nil }
        XCTAssertEqual(library.games.map(\.kind), [.reversi, .reversi])
    }

    func testRefundPreservesGameButNewLocalTableRequiresAccess() throws {
        let owner = try Client()
        defer { owner.close() }
        owner.updateAccess(.full)
        owner.send(.localRoute(2))
        let initial = try owner.airline(0)
        let id = initial.position.id
        owner.updateAccess(.free)
        let preserved = try owner.wait("Access removed") { $0.access == .free }
        XCTAssertEqual(preserved.route?.table?.position, initial.position)
        owner.send(.plan(try XCTUnwrap(initial.turn), [.pass]))
        owner.send(.home)
        _ = try owner.wait("First plan on disk") { $0.games.count == 1 && $0.route == nil }
        owner.close(keepFiles: true)

        let guest = try Client(using: owner.store)
        defer { guest.close(keepFiles: true) }
        guest.send(.resume(id.hex))
        let turn = try XCTUnwrap(guest.airline(0).turn)
        XCTAssertEqual(turn.seat, 1)
        guest.send(.plan(turn, [.pass]))
        XCTAssertTrue(try guest.airline(1).finished)
        guest.send(.rematch)
        guest.send(.localRoute(4))
        guest.send(.home)
        let home = try guest.wait("Original result preserved") { $0.route == nil }
        XCTAssertEqual(home.games.map(\.id), [id.hex])
        XCTAssertTrue(home.games[0].finished)
        guest.send(.resume(id.hex))
        _ = try guest.airline(1)
        guest.updateAccess(.full)
        guest.send(.rematch)
        XCTAssertNotEqual(try guest.airline(0).position.id, id)
    }
}
