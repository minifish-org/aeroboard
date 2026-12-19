import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class NetworkTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["AEROBOARD_NETWORK_TESTS"] == "1",
            "Set AEROBOARD_NETWORK_TESTS=1 to use Bonjour.")
    }

    func testSearchAgainExcludesPreviousNamesButKeepsOtherClients() throws {
        let host = try Client(access: .full)
        let guest = try Client()
        defer {
            host.close()
            guest.close()
        }
        func lobby(_ client: Client, except old: String? = nil) throws -> Nearby {
            let screen = try client.wait("Fresh search") {
                let state = $0.nearby ?? $0.route?.nearby
                return state?.state == .browsing && state?.name != old
            }
            return try XCTUnwrap(screen.nearby ?? screen.route?.nearby)
        }
        func discover(_ client: Client, _ name: String) throws {
            try client.wait("Discover the independent player") {
                ($0.nearby ?? $0.route?.nearby)?.peers?.contains { $0.label == name && $0.token != nil } == true
            }
        }
        for activity in [Command.fleetDuel, .nearby, .aeroRoute] {
            var own = Set<String>()
            host.send(activity)
            guest.send(activity)
            let friend = try XCTUnwrap(lobby(guest).name)
            var name = try XCTUnwrap(lobby(host).name)
            for _ in 0..<3 {
                own.insert(name)
                try discover(guest, name)
                try discover(host, friend)
                host.send(.reconnect)
                name = try XCTUnwrap(lobby(host, except: name).name)
            }
            try discover(guest, name)
            try discover(host, friend)
            XCTAssertTrue(host.offeredNames.contains(friend))
            XCTAssertTrue(host.offeredNames.isDisjoint(with: own), "Offered to invite our own name in \(activity)")
            for client in [host, guest] {
                client.send(.home)
                try client.wait("Left the lobby") { $0.nearby == nil && $0.route == nil }
            }
        }
    }

    func testWrongCodeDeclineAndCancelDoNotSave() throws {
        let a = try Client()
        let b = try Client()
        defer {
            a.close()
            b.close()
        }
        a.send(.nearby)
        b.send(.nearby)
        let first = try XCTUnwrap(a.lobby(.browsing).name)
        let second = try XCTUnwrap(b.lobby(.browsing).name)
        _ = try b.find(first)
        a.send(.invite(try a.find(second)))
        let code = try XCTUnwrap(a.lobby(.comparing).code)
        let incoming = try b.lobby(.comparing)
        XCTAssertEqual(incoming.incoming, true)
        XCTAssertEqual(code, incoming.code)
        a.send(.confirm(code + "X"))
        b.send(.confirm(code))
        _ = try b.wait("verified only on one side") { $0.nearby?.confirmed == true }
        a.send(.decline)
        _ = try a.wait("cancel") { $0.nearby?.state == .browsing && $0.nearby?.name != first }
        _ = try b.wait("decline") { $0.nearby?.state == .browsing && $0.nearby?.name != second }
        XCTAssertTrue(try a.store.list().games.isEmpty)
        XCTAssertTrue(try b.store.list().games.isEmpty)
    }

    func testSimultaneousInvitationsIdleAndColdResume() throws {
        let first = try Client()
        let second = try Client()
        defer {
            first.close()
            second.close()
        }
        try first.invite(second, simultaneous: true)
        let (black, white) = try first.table(0).us == .black ? (first, second) : (second, first)
        let opening = try black.table(0, playable: true)
        try white.stayConnected(for: 6)
        black.send(.place(opening.position, 26))
        _ = try white.table(1, playable: true)
        let position = try black.wait("receipt") { $0.table?.sequence == 1 && $0.table?.pending == false }
        black.send(.suspend(true))
        _ = try black.lobby(.paused)
        black.close(keepFiles: true)
        _ = try white.lobby(.reconnecting)
        let replacement = try Client(using: black.store)
        defer { replacement.close(keepFiles: true) }
        let home = try replacement.wait("fresh process") { $0.games.count == 1 }
        replacement.send(.resume(try XCTUnwrap(home.games.first).id))
        _ = try replacement.lobby(.connected, timeout: 25)
        _ = try white.lobby(.connected)
        XCTAssertEqual(try replacement.table(1).position, position.table?.position)
        XCTAssertEqual(try white.table(1).position, position.table?.position)
    }

    func testNearbyGame() throws {
        let black = try Client()
        let white = try Client()
        defer {
            black.close()
            white.close()
        }
        try black.invite(white)
        print("Both players verified a fresh TLS channel.")
        let opening = try black.table(0, playable: true)
        black.send(.place(opening.position, 26))
        let reply = try white.table(1, playable: true)
        white.send(.place(reply.position, 20))
        let two = try black.table(2, playable: true)
        white.send(.suspend(true))
        _ = try white.lobby(.paused)
        _ = try black.lobby(.reconnecting)
        white.send(.suspend(false))
        _ = try black.lobby(.connected, timeout: 25)
        _ = try white.lobby(.connected)
        XCTAssertEqual(try black.table(2, playable: true).position, two.position)
        print("Signed histories reconciled after interruption.")

        for _ in 0..<60 {
            let screen = try black.wait("settled") {
                $0.table?.pending == false && $0.nearby?.state == .connected
            }
            let board = try XCTUnwrap(screen.table)
            if board.finished { break }
            let player = board.turn == .black ? black : white
            let next = try player.wait("turn or pass") {
                guard let table = $0.table else { return false }
                return table.sequence >= board.sequence && (table.legal != 0 || table.sequence > board.sequence)
            }
            let position = try XCTUnwrap(next.table)
            if position.legal != 0 {
                player.send(.place(position.position, position.legal.trailingZeroBitCount))
            }
            _ = try black.table(board.sequence + 1)
        }
        let result = try black.wait("black final") { $0.table?.finished == true && $0.table?.pending == false }
        let final = try white.wait("white final") { $0.table?.finished == true && $0.table?.pending == false }
        let first = try XCTUnwrap(result.table)
        XCTAssertEqual(first.position, final.table?.position)
        XCTAssertEqual(
            try black.store.load(first.position.id).history(), try white.store.load(first.position.id).history())
        print("Confirmed \(first.sequence) plies with scores \(first.score(.black)) / \(first.score(.white)).")
        black.send(.rematch)
        _ = try white.lobby(.offered)
        white.send(.rematch)
        let fresh = try white.table(0, playable: true)
        XCTAssertNotEqual(fresh.position.id, first.position.id)
        XCTAssertEqual(fresh.us, .black)
        white.send(.home)
        _ = try black.lobby(.paused)
        black.send(.branch)
        _ = try black.wait("independent branch") { $0.table?.level == .medium && $0.table?.sequence == 1 }
        XCTAssertEqual(try black.store.list().games.count, 3)
    }
}
