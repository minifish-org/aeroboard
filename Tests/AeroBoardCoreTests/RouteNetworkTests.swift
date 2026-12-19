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

    func inviteRoute(_ guest: Client, count: Int, decline: Bool = false) throws {
        let us = try XCTUnwrap(lobby(.browsing).name)
        let them = try XCTUnwrap(guest.lobby(.browsing).name)
        let token = try find(them)
        if count == 2 { _ = try guest.find(us) }
        send(.invite(.route, token))
        let code = try XCTUnwrap(invitation(.route, incoming: false).code)
        let other = try XCTUnwrap(guest.invitation(.route, incoming: true).code)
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

    func testSeatedGuestNeverAppearsInNextSearch() throws {
        let host = try Client(access: .full)
        let first = try Client()
        let second = try Client()
        defer {
            for client in [host, first, second] { client.close() }
        }
        host.send(.nearby(.route))
        first.send(.nearby(.reversi))
        let retired = try host.find(XCTUnwrap(first.lobby(.browsing).name))
        try host.inviteRoute(first, count: 2)

        // Wait for a real browse update and check every list published since
        // the first seat was taken, including a transient Bonjour result.
        second.send(.nearby(.fleet))
        let next = try host.find(XCTUnwrap(second.lobby(.browsing).name))
        XCTAssertTrue(host.groupInvitations.contains(next))
        XCTAssertFalse(host.groupInvitations.contains(retired), "Offered to invite a seated guest")
        host.send(.invite(.route, retired))
        try host.inviteRoute(second, count: 3)
        _ = try first.route("All seats updated") { $0.count == 3 }
        XCTAssertFalse(host.groupInvitations.contains(retired))
        XCTAssertTrue(try host.store.list().games.isEmpty)
    }

    func testOnlyOwnerCanInviteAndStartGroup() throws {
        let host = try Client()
        let guest = try Client()
        defer {
            host.close()
            guest.close()
        }
        host.send(.nearby(.route))
        guest.send(.nearby(.route))
        let name = try XCTUnwrap(guest.lobby(.browsing).name)
        host.send(.invite(.route, try host.find(name)))
        host.updateAccess(.full)
        let ready = try host.wait("Unlocked while browsing") { $0.access == .full }
        XCTAssertEqual(ready.nearby?.state, .browsing)
        try host.inviteRoute(guest, count: 2)
        let roster = try XCTUnwrap(host.route("Two players") { $0.canStart }.roster)
        host.updateAccess(.free)
        host.send(.depart(roster))
        host.updateAccess(.full)
        _ = try host.wait("Old lobby withdrawn") { $0.access == .full && $0.route == nil }
        XCTAssertTrue(try host.store.list().games.isEmpty)
        XCTAssertTrue(try guest.store.list().games.isEmpty)
    }

    private func play(_ count: Int) throws {
        var clients = try (0..<count).map { try Client(access: $0 == 0 ? .full : .free) }
        defer { for client in clients { client.close() } }
        for client in clients { client.send(.nearby(.route)) }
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
        while !expected.finished {
            let round = expected.completed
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
                clients[i].send(.plan(turn, [.pass]))
                if i == 0 && round == 1 && count >= 3 {
                    let last = count - 1
                    _ = try clients[last].route("First commitment stored") { $0.table?.locked[0] == true }
                    clients[last].send(.suspend(true))
                    _ = try clients[last].route("Suspended guest") { $0.nearby?.state == .paused }
                    _ = try clients[1].route("Everyone pauses") { $0.waiting == [last] }
                    clients[1].send(.plan(try XCTUnwrap(tables[1].turn), [.pass]))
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
                    clients[0] = try Client(using: store, access: .full)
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
        let final = try clients.map { try $0.airline(expected.completed) }
        for (index, table) in final.enumerated() {
            XCTAssertTrue(table.finished)
            XCTAssertEqual(table.position, final[0].position)
            XCTAssertEqual(table.board, expected)
            let record = try clients[index].store.loadRecord(id)
            XCTAssertTrue(record.summary.finished)
            XCTAssertFalse(record.pending)
        }
        print("AeroRoute \(count) players, \(expected.completed) rounds, \(final[0].digest), scores \(expected.scores)")
        clients[1].send(.rematch)
        _ = try clients[0].route("A player offered a rematch") { $0.votes == [1] }
        clients[0].send(.declineRematch)
        _ = try clients[1].route("Rematch declined") { $0.votes.isEmpty }
        for client in clients { client.send(.rematch) }
        let rematch = try clients.map { try $0.airline(0) }
        for (index, client) in clients.enumerated() {
            let fresh = rematch[index]
            XCTAssertNotEqual(fresh.position.id, id)
            XCTAssertEqual(fresh.position, rematch[0].position)
            XCTAssertEqual(fresh.board.airlines[index].home, .hkg)
            XCTAssertEqual(try client.store.list().games.count, 2)
            if index < count - 1 { client.send(.plan(try XCTUnwrap(fresh.turn), [.pass])) }
        }
        // No answer from the final airline is different from an explicit pass.
        let last = clients[count - 1]
        let waiting = try last.route("All other choices sealed") {
            $0.table?.locked == Array(repeating: true, count: count - 1) + [false]
        }
        XCTAssertEqual(waiting.table?.board.completed, 0)
        XCTAssertNil(waiting.table?.board.end)
        last.send(.plan(try XCTUnwrap(waiting.table?.turn), [.pass]))
        let ended = try clients.map { try $0.airline(1) }
        for (index, table) in ended.enumerated() {
            XCTAssertTrue(table.finished)
            XCTAssertEqual(table.position, ended[0].position)
            XCTAssertEqual(table.board.end, .allPassed)
            XCTAssertEqual(table.board.waiting, 91)
            XCTAssertEqual(table.board.winners, Array(clients.indices))
            let record = try clients[index].store.loadRecord(table.position.id)
            XCTAssertTrue(record.summary.finished)
            XCTAssertFalse(record.pending)
        }
    }
}

extension RouteNetworkTests {
    func testResumeClassicGroupThenRematchWithCurrentRules() throws {
        let keys = [SigningKey(), SigningKey()]
        let classic = RouteSetup(rules: 1, count: 2, rotation: 1, pins: keys.map(\.pin))
        var a = try RouteMatch(classic, key: keys[0])
        var b = try RouteMatch(classic, key: keys[1])
        for _ in 0..<14 {
            try a.submit([], for: XCTUnwrap(a.turn))
            try b.submit([], for: XCTUnwrap(b.turn))
            try a.merge(b.history)
            try b.merge(a.history)
            try a.merge(b.history)
        }
        try a.submit([.open(0)], for: XCTUnwrap(a.turn))
        let stores = try [temporaryStore(), temporaryStore()]
        defer { for store in stores { try? FileManager.default.removeItem(at: store.directory) } }
        try stores[0].create(.route(a))
        try stores[1].create(.route(b))
        let clients = try stores.map { try Client(using: $0) }
        defer { for client in clients { client.close(keepFiles: true) } }
        for client in clients {
            let home = try client.wait("Classic in library") { $0.games.count == 1 }
            XCTAssertTrue(home.games[0].title.contains("Classic"))
            client.send(.resume(classic.id.hex))
        }
        let tables = try clients.map { try $0.airline(14) }
        XCTAssertEqual(tables[0].lockedOrders, [.open(0)])
        XCTAssertNil(tables[1].lockedOrders)
        XCTAssertTrue(tables.allSatisfy { $0.board.classic && $0.locked == [true, false] })
        clients[1].send(.plan(try XCTUnwrap(tables[1].turn), [.open(9)]))
        let results = try clients.map { try $0.airline(15) }
        XCTAssertEqual(results[0].position, results[1].position)
        XCTAssertTrue(results.allSatisfy { $0.finished && $0.board.end == .classic })
        for client in clients { client.send(.rematch) }
        let fresh = try clients.map { try $0.airline(0) }
        XCTAssertEqual(fresh[0].position, fresh[1].position)
        for (i, table) in fresh.enumerated() {
            XCTAssertNotEqual(table.position.id, classic.id)
            XCTAssertEqual(table.board, try RouteBoard(count: 2))
            XCTAssertEqual(table.seat, i)
            guard case .route(let next) = try stores[i].loadRecord(table.position.id) else { return XCTFail() }
            XCTAssertEqual(next.setup.pins, classic.pins)
            XCTAssertEqual(next.setup.rules, RouteBoard.currentRules)
            XCTAssertEqual(next.setup.rotation, 0)
            XCTAssertTrue(try stores[i].loadRecord(classic.id).summary.finished)
        }
    }

    func testCrossedInvitesOneGroupAfterConsent() throws {
        let a = try Client(access: .full)
        let b = try Client(access: .full)
        defer {
            a.close()
            b.close()
        }
        a.send(.nearby(.route))
        b.send(.nearby(.route))
        let nameA = try XCTUnwrap(a.lobby(.browsing).name)
        let nameB = try XCTUnwrap(b.lobby(.browsing).name)
        let tokenB = try a.find(nameB)
        let tokenA = try b.find(nameA)
        a.send(.invite(.route, tokenB))
        b.send(.invite(.route, tokenA))
        let (first, other) = tokenA < tokenB ? (a, b) : (b, a)
        let code = try XCTUnwrap(first.invitation(.route, incoming: false).code)
        let check = try XCTUnwrap(other.invitation(.route, incoming: true).code)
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
        let group = try (0..<4).map { try Client(access: $0 == 0 ? .full : .free) }
        defer { for client in group { client.close() } }
        let inviter = group[0]
        for client in group { client.send(.nearby(.route)) }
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
        group[1].send(.nearby(.route))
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
        let group = try (0..<4).map { try Client(access: $0 == 0 ? .full : .free) }
        defer { for client in group { client.close() } }
        for client in group { client.send(.nearby(.route)) }
        for i in 1..<4 { try group[0].inviteRoute(group[i], count: i + 1) }
        let full = try group[0].route("All invited") { $0.count == 4 }
        group[0].send(.depart(try XCTUnwrap(full.roster)))
        let tables = try group.map { try $0.airline(0) }
        for i in [1, 3] {
            group[i].send(.plan(try XCTUnwrap(tables[i].turn), [.fly(8)]))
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
        let reopened = try group.enumerated().map { try Client(using: $1.store, access: $0 == 0 ? .full : .free) }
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
            reopened[i].send(.plan(try XCTUnwrap(tables[i].turn), [.pass]))
        }
        let next = try reopened.map { try $0.airline(1) }
        XCTAssertTrue(next.allSatisfy { $0.position == next[0].position })
        XCTAssertEqual(next[0].board.scores.map(\.units), [0, 180, 0, 180])
    }
}
