import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

extension Client {
    func route(_ reason: String, timeout: TimeInterval = 16, _ predicate: (RouteScreen) -> Bool) throws -> RouteScreen {
        try XCTUnwrap(
            wait(reason, timeout: timeout) { screen in
                guard let room = screen.route else { return false }
                return predicate(room)
            }.route)
    }

    func airline(_ round: Int, connected: Bool = true) throws -> RouteTable {
        try XCTUnwrap(
            route("Route map after round \(round)", timeout: 30) {
                $0.table?.board.completed == round && $0.table?.connected == connected
            }.table)
    }

    func routeToken(_ name: String) throws -> String {
        let list = try route("Discover \(name)") { $0.nearby?.peers?.contains { $0.label == name } == true }
        return try XCTUnwrap(list.nearby?.peers?.first { $0.label == name }?.token)
    }

    func inviteRoute(_ guest: Client, count: Int, decline: Bool = false) throws {
        let us = try XCTUnwrap(route("Find inviter") { $0.nearby?.state == .browsing }.nearby?.name)
        let them = try XCTUnwrap(guest.route("Find guest") { $0.nearby?.state == .browsing }.nearby?.name)
        let token = try routeToken(them)
        _ = try guest.routeToken(us)
        send(.invite(token))
        let code = try XCTUnwrap(route("Verify invite") { $0.nearby?.incoming == false }.nearby?.code)
        let other = try XCTUnwrap(guest.route("Receive invite") { $0.nearby?.incoming == true }.nearby?.code)
        XCTAssertEqual(code, other)
        if decline {
            guest.send(.decline)
            _ = try route("Decline invite") { $0.nearby?.state == .browsing && $0.count == count - 1 }
            return
        }
        send(.confirm("stale code"))
        send(.confirm(code))
        guest.send(.confirm(other))
        let party = try route("Ready to add players") { $0.canStart && $0.count == count }
        let joined = try guest.route("Player joined") { $0.count == count && $0.roster != nil }
        XCTAssertEqual(party.roster, joined.roster)
        XCTAssertEqual(joined.seat, count - 1)
    }
}

final class RouteNetworkTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["AEROBOARD_NETWORK_TESTS"] == "1",
            "Set AEROBOARD_NETWORK_TESTS=1 to use Bonjour.")
    }

    func testTwoAirlines() throws { try play(2) }
    func testThreeAirlines() throws { try play(3) }
    func testFourAirlines() throws { try play(4) }

    private func play(_ count: Int) throws {
        var clients = try (0..<count).map { _ in try Client() }
        defer { for client in clients { client.close() } }
        for client in clients { client.send(.aeroRoute) }
        for i in 1..<count {
            if i == 2 {
                try clients[0].inviteRoute(clients[i], count: i + 1, decline: true)
                XCTAssertTrue(try clients[i].store.list().games.isEmpty)
            }
            try clients[0].inviteRoute(clients[i], count: i + 1)
        }
        let roster = try XCTUnwrap(clients[0].route("Full roster") { $0.canStart }.roster)
        for client in clients {
            _ = try client.route("Matching roster") { $0.roster == roster }
        }
        clients[0].send(.depart(roster))
        let first = try clients[0].airline(0)
        let id = first.position.id
        var sampler = RouteSampler(seed: UInt64(count))
        var expected = first.board
        for round in 0..<15 {
            let plans = try clients.indices.map { try sampler.plan(in: expected, seat: $0) }
            var previous: Stamp?
            let tables = try clients.map { try $0.airline(round) }
            for (i, table) in tables.enumerated() {
                XCTAssertEqual(table.seat, i)
                XCTAssertEqual(table.board, expected)
                if let previous { XCTAssertEqual(table.position, previous) }
                previous = table.position
                let turn = try XCTUnwrap(table.turn)
                clients[i].send(.plan(turn, plans[i]))
                clients[i].send(.plan(turn, []))
                if i == 0 && round == 1 && count >= 3 {
                    let last = count - 1
                    _ = try clients[last].route("First commitment stored") { $0.table?.locked[0] == true }
                    clients[last].send(.suspend(true))
                    _ = try clients[last].route("Suspended guest") { $0.nearby?.state == .paused }
                    _ = try clients[1].route("Everyone pauses") { $0.waiting == [last] }
                    clients[1].send(.plan(try XCTUnwrap(tables[1].turn), []))
                    clients[last].send(.suspend(false))
                    for client in clients {
                        XCTAssertTrue(try client.airline(round).locked[0])
                    }
                }
                if i == 0 && round == 4 {
                    _ = try clients[0].route("Plan on disk") { $0.table?.locked[0] == true }
                    let store = clients[0].store
                    clients[0].close(keepFiles: true)
                    _ = try clients[1].route("Inviter left") { $0.nearby?.state == .reconnecting }
                    clients[0] = try Client(using: store)
                    let saved = try clients[0].wait("Recover signed game") { $0.games.count == 1 }
                    XCTAssertEqual(saved.games[0].kind, .route)
                    XCTAssertTrue(saved.games[0].isNearby)
                    clients[0].send(.resume(id.hex))
                    for client in clients {
                        let restored = try client.airline(round)
                        XCTAssertTrue(restored.locked[0])
                        XCTAssertEqual(restored.position.id, id)
                    }
                }
            }
            try expected.settle(plans)
        }
        let final = try clients.map { try $0.airline(15) }
        for (index, table) in final.enumerated() {
            XCTAssertTrue(table.finished)
            XCTAssertEqual(table.position, final[0].position)
            XCTAssertEqual(table.board, expected)
            let record = try clients[index].store.loadRecord(id)
            XCTAssertTrue(record.summary.finished)
            XCTAssertFalse(record.pending)
        }
        print("AeroRoute \(count) players, 15 rounds, \(final[0].digest), assets \(expected.airlines.map(\.assets))")
        clients[1].send(.rematch)
        _ = try clients[0].route("A player offered a rematch") { $0.votes == [1] }
        clients[0].send(.declineRematch)
        _ = try clients[1].route("Rematch declined") { $0.votes.isEmpty }
        for client in clients { client.send(.rematch) }
        for (index, client) in clients.enumerated() {
            let fresh = try client.airline(0)
            XCTAssertNotEqual(fresh.position.id, id)
            XCTAssertEqual(fresh.board.airlines[index].home, first.board.airlines[(index + 1) % count].home)
            XCTAssertEqual(try client.store.list().games.count, 2)
        }
    }
}

extension RouteNetworkTests {
    func testCrossedInvitesOneGroupAfterConsent() throws {
        let a = try Client()
        let b = try Client()
        defer {
            a.close()
            b.close()
        }
        a.send(.aeroRoute)
        b.send(.aeroRoute)
        let nameA = try XCTUnwrap(a.route("Search A") { $0.nearby?.name != nil }.nearby?.name)
        let nameB = try XCTUnwrap(b.route("Search B") { $0.nearby?.name != nil }.nearby?.name)
        let tokenB = try a.routeToken(nameB)
        let tokenA = try b.routeToken(nameA)
        a.send(.invite(tokenB))
        b.send(.invite(tokenA))
        let (first, other) = tokenA < tokenB ? (a, b) : (b, a)
        let code = try XCTUnwrap(first.route("Invitation resolved") { $0.nearby?.incoming == false }.nearby?.code)
        let check = try XCTUnwrap(other.route("Only one inviter") { $0.nearby?.incoming == true }.nearby?.code)
        XCTAssertEqual(code, check)
        first.send(.confirm(code))
        other.send(.confirm(check))
        let pair = try first.route("Two players ready") { $0.canStart }
        _ = try other.route("Identical group") { $0.roster == pair.roster }
        XCTAssertTrue(try first.store.list().games.isEmpty)
        first.send(.depart(try XCTUnwrap(pair.roster)))
        XCTAssertEqual(try first.airline(0).position, try other.airline(0).position)
    }

    func testGuestLeavesFullLobbyThenRejoinsInNewSeat() throws {
        let group = try (0..<4).map { _ in try Client() }
        defer { for client in group { client.close() } }
        let inviter = group[0]
        for client in group { client.send(.aeroRoute) }
        for i in 1..<4 { try inviter.inviteRoute(group[i], count: i + 1) }
        let original = try XCTUnwrap(inviter.route("Ready") { $0.canStart && $0.count == 4 }.roster)
        group[1].send(.home)
        _ = try group[1].wait("Left before takeoff") { $0.route == nil }
        let smaller = try inviter.route("One seat free") { $0.canStart && $0.count == 3 }
        XCTAssertNotEqual(smaller.roster, original)
        for i in 2...3 {
            _ = try group[i].route("Renumbered") { $0.seat == i - 1 && $0.roster == smaller.roster }
        }
        inviter.send(.depart(original))
        group[1].send(.aeroRoute)
        try inviter.inviteRoute(group[1], count: 4)
        let revised = try XCTUnwrap(inviter.route("Ready again") { $0.canStart && $0.count == 4 }.roster)
        XCTAssertNotEqual(original, revised)
        for client in group {
            _ = try client.route("Same group") { $0.roster == revised }
            XCTAssertTrue(try client.store.list().games.isEmpty)
        }
        inviter.send(.depart(revised))
        let tables = try group.map { try $0.airline(0) }
        XCTAssertEqual(tables.map(\.seat), [0, 3, 1, 2])
        XCTAssertTrue(tables.allSatisfy { $0.position.digest == revised })
    }

    func testAllFourQuitMidPlanThenResumeInReverseOrder() throws {
        let group = try (0..<4).map { _ in try Client() }
        defer { for client in group { client.close() } }
        for client in group { client.send(.aeroRoute) }
        for i in 1..<4 { try group[0].inviteRoute(group[i], count: i + 1) }
        let full = try group[0].route("All invited") { $0.count == 4 }
        group[0].send(.depart(try XCTUnwrap(full.roster)))
        let tables = try group.map { try $0.airline(0) }
        for i in [1, 3] {
            group[i].send(.plan(try XCTUnwrap(tables[i].turn), [.buy]))
        }
        for client in group {
            _ = try client.route("Two plans replicated") { $0.table?.locked == [false, true, false, true] }
        }
        for client in group { client.send(.home) }
        let id = tables[0].position.id.hex
        for client in group {
            _ = try client.wait("All radios stopped") { $0.route == nil && $0.games.first?.id == id }
            client.close(keepFiles: true)
        }
        let reopened = try group.map { try Client(using: $0.store) }
        defer { for client in reopened { client.close(keepFiles: true) } }
        for client in reopened.reversed() { client.send(.resume(id)) }
        for (i, client) in reopened.enumerated() {
            let restored = try client.airline(0)
            XCTAssertEqual(restored.position, tables[i].position)
            XCTAssertEqual(restored.locked, [false, true, false, true])
            XCTAssertEqual(restored.seat, i)
            XCTAssertEqual(restored.turn == nil, i == 1 || i == 3)
        }
        for i in [2, 0] {
            reopened[i].send(.plan(try XCTUnwrap(tables[i].turn), []))
        }
        let next = try reopened.map { try $0.airline(1) }
        XCTAssertTrue(next.allSatisfy { $0.position == next[0].position })
        XCTAssertEqual(next[0].board.airlines.map(\.cash), [20, 15, 20, 15])
    }
}
