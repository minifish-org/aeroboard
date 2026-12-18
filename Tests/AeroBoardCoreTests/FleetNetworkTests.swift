import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class FleetNetworkTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["AEROBOARD_NETWORK_TESTS"] == "1",
            "Set AEROBOARD_NETWORK_TESTS=1 to use Bonjour.")
    }

    func testFleetOverBonjourPlacementRecoveryAndRematch() throws {
        let a = try Client()
        let b = try Client()
        defer {
            a.close()
            b.close()
        }
        try a.invite(b, simultaneous: true, game: .fleet)
        let (first, second) = try a.duel("First fleet") { $0.playable }.us == .black ? (a, b) : (b, a)
        let start = try first.duel("Opening") { !$0.locked }
        let id = start.position.id
        second.send(.arrange(id, testHarbor))
        second.send(.lockFleet(id))
        second.send(.lockFleet(id))
        second.send(.arrange(id, .shuffled()))
        first.send(.arrange(id, testHarbor))
        let sealed = try second.duel("Second player's early lock") { $0.locked && !$0.canAim }
        XCTAssertEqual(sealed.layout, testHarbor)
        _ = try first.duel("Placement ready") { $0.layout == testHarbor }
        first.send(.suspend(true))
        _ = try first.lobby(.paused)
        _ = try second.lobby(.reconnecting)
        first.send(.suspend(false))
        _ = try second.lobby(.connected, timeout: 25)
        _ = try first.lobby(.connected)
        first.send(.lockFleet(id))
        let ready = try first.duel("First turn") { $0.canAim }
        XCTAssertNil(ready.opponent)
        first.send(.fire(ready.position, 99))
        first.send(.fire(ready.position, 11))
        first.send(.fire(ready.position, 12))
        let theirTurn = try second.duel("Reply") { $0.canAim }
        XCTAssertEqual(theirTurn.sea.shots.count, 1)
        XCTAssertEqual(theirTurn.sea.shots.first?.reading, .water)
        second.send(.fire(theirTurn.position, 4))
        let before = try first.duel("Two shots") { $0.canAim }
        XCTAssertEqual(before.sea.shots.last?.reading, .ripple)
        first.send(.suspend(true))
        _ = try first.lobby(.paused)
        first.close(keepFiles: true)
        _ = try second.lobby(.reconnecting)
        let restarted = try Client(using: first.store)
        defer { restarted.close(keepFiles: true) }
        let home = try restarted.wait("Saved duel") { $0.games.count == 1 }
        XCTAssertEqual(home.games.first?.kind, .fleet)
        restarted.send(.resume(id.hex))
        let resumed = try restarted.duel("Cold resume", timeout: 25) { $0.canAim }
        XCTAssertEqual(resumed.position, before.position)
        XCTAssertEqual(resumed.layout, testHarbor)
        restarted.send(.fire(resumed.position, 11))  // already fired
        let targets = testHarbor.ships.flatMap(\.cells)
        for (i, square) in targets.enumerated() {
            let black = try restarted.duel("Aim \(i)") { $0.canAim && $0.sea.shots.count == i * 2 + 2 }
            restarted.send(.fire(black.position, square))
            if i == targets.count - 1 { break }
            let white = try second.duel("Wait for report") { $0.canAim }
            second.send(.fire(white.position, 15 + i))
        }
        let result = try restarted.duel("Verified victory") { $0.finished }
        let final = try second.duel("Verified loss") { $0.finished }
        XCTAssertEqual(result.position, final.position)
        XCTAssertEqual(result.sea.winner, .black)
        XCTAssertEqual(result.opponent, testHarbor)
        XCTAssertEqual(
            try restarted.store.loadRecord(id).duel?.history(), try second.store.loadRecord(id).duel?.history())
        print("Verified fleet histories after \(result.sea.shots.count) shots.")
        restarted.send(.rematch)
        _ = try second.lobby(.offered)
        second.send(.rematch)
        let next = try restarted.duel("Rematch") { $0.playable && $0.position.id != id }
        XCTAssertEqual(next.us, .white)
        XCTAssertNil(next.opponent)
        XCTAssertFalse(next.locked)
        second.send(.home)
        _ = try restarted.lobby(.paused)
        restarted.send(.branch)
        restarted.send(.home)
        let library = try restarted.wait("No AI in Fleet Duel") { $0.fleet == nil && $0.games.count == 2 }
        XCTAssertTrue(library.games.allSatisfy { $0.kind == .fleet && $0.level == nil })
        restarted.send(.resume(id.hex))
        let archive = try restarted.wait("Show archived result offline") { $0.fleet?.finished == true }
        XCTAssertEqual(archive.nearby?.state, .paused)
        XCTAssertEqual(archive.fleet?.position, final.position)
    }
}
