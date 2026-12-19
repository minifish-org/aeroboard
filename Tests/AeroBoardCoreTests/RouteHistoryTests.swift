import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class RouteHistoryTests: XCTestCase {
    private func room(_ count: Int = 4) throws -> [RouteMatch] {
        let keys = (0..<count).map { _ in SigningKey() }
        let setup = RouteSetup(count: count, pins: keys.map(\.pin))
        return try keys.map { try RouteMatch(setup, key: $0) }
    }

    func testBadIdentityRulesAndDuplicateSeats() throws {
        let a = SigningKey()
        let b = SigningKey()
        let setup = RouteSetup(count: 2, pins: [a.pin, b.pin])
        XCTAssertThrowsError(try RouteMatch(setup))
        XCTAssertThrowsError(try RouteMatch(setup, key: SigningKey()))
        XCTAssertThrowsError(try RouteMatch(RouteSetup(rules: 4, count: 2)))
        XCTAssertThrowsError(try RouteMatch(RouteSetup(count: 3, pins: [a.pin, b.pin]), key: a))
        XCTAssertThrowsError(try RouteMatch(RouteSetup(count: 2, pins: [a.pin, a.pin]), key: a))
        XCTAssertThrowsError(try RouteMatch(RouteSetup(count: 2), key: a))
    }

    func testMergeAcrossDroppedFramesAndSecretRecovery() throws {
        var games = try room()
        let initial = games
        for (i, game) in games.enumerated() {
            let turn = try XCTUnwrap(game.turn)
            XCTAssertThrowsError(try games[i].submit([.open(99)], for: turn))
            try games[i].submit([.fly(8)], for: turn)
            XCTAssertThrowsError(try games[i].submit([], for: turn))
            XCTAssertNil(games[i].turn)
            XCTAssertNil(games[i].row[i]?.plan)
            XCTAssertEqual(games[i].lockedOrders, [.fly(8)])
            XCTAssertEqual(try RouteMatch(restoring: games[i].archive).lockedOrders, [.fly(8)])
            XCTAssertNotNil(games[i].archive.secret)
            XCTAssertEqual(try RouteMatch(restoring: games[i].archive), games[i])
        }
        let original = games[0]
        // A relay forwards valid sealed orders out of seat order. Duplicate
        // and old frames cannot delete a commitment or trigger an early reveal.
        for i in [2, 1, 2] { try games[0].merge(games[i].history) }
        XCTAssertTrue(games[0].row.allSatisfy { $0?.plan == nil })
        try games[0].merge(games[3].history)
        XCTAssertEqual(games[0].row[0]?.plan?.orders, [.fly(8)])
        XCTAssertNil(games[0].archive.secret)
        XCTAssertEqual(games[0].lockedOrders, [.fly(8)])
        let revealed = games[0]
        for i in [3, 1, 2] {
            try games[i].merge(revealed.history)
            try games[0].merge(games[i].history)
        }
        let end = games[0].history
        XCTAssertEqual(end.head.seq, 8)
        for i in games.indices {
            try games[i].merge(end)
            try games[i].merge(initial[i].history)
            try games[i].merge(original.history)
            try games[i].merge(end)
            XCTAssertEqual(games[i].history, end)
            XCTAssertEqual(games[i].board.completed, 1)
            XCTAssertNil(games[i].lockedOrders)
            XCTAssertEqual(games[i].board.scores, Array(repeating: .zero, count: 4))
            XCTAssertEqual(games[i].board.market(RouteLine.all[8]).fares(i), RouteMoney(dollars: 3))
            XCTAssertEqual(games[i].board, games[0].board)
            XCTAssertEqual(games[i].position, games[0].position)
            XCTAssertTrue(games[i].follows(initial[i]))
        }
    }

    func testTamperingAndDivergentValidOrderCannotOverwrite() throws {
        let original = try room(3)
        var first = original[0]
        var fork = original[0]
        let turn = try XCTUnwrap(first.turn)
        try first.submit([.fly(8)], for: turn)
        try fork.submit([.pass], for: turn)
        var second = original[1]
        try second.merge(first.history)
        let good = second
        XCTAssertThrowsError(try second.merge(fork.history)) { XCTAssertEqual($0 as? GameError, .divergent) }
        XCTAssertFalse(fork.follows(first))
        var entry = try XCTUnwrap(first.row[0])
        let forged = RouteEntry(commitment: entry.commitment, signature: Data(repeating: 0, count: 64), plan: nil)
        entry.plan = first.archive.secret
        for row: RouteHistory.Row in [
            [forged, nil, nil], [nil, first.row[0], nil], [entry, nil, nil],
            [nil], [nil, nil, nil], [first.row[0], nil, nil, nil],
        ] {
            XCTAssertThrowsError(try second.merge(RouteHistory(rows: [row], head: first.history.head)))
        }
        XCTAssertThrowsError(try second.merge(RouteHistory(rows: [first.row], head: original[0].history.head)))
        XCTAssertThrowsError(try second.merge(room(3)[0].history))
        XCTAssertThrowsError(try second.merge(RouteHistory(rows: [first.row, first.row], head: first.history.head)))
        XCTAssertEqual(second, good)
        let missing = RouteArchive(
            setup: first.setup, key: first.key, secret: nil, history: first.history, agreed: false)
        XCTAssertThrowsError(try RouteMatch(restoring: missing))
        let broken = RouteArchive(
            setup: first.setup, key: first.key,
            secret: RoutePlan(orders: [.open(Int.max)], salt: Data(Bytes.randomID())),
            history: first.history, agreed: false)
        XCTAssertThrowsError(try RouteMatch(restoring: broken))
    }

    func testFullSignedHistoryFitsOneFrameAndRestoresAfterQuit() throws {
        var games = try room()
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let start = games[0]
        try store.create(.route(start))
        var stale = start
        // Cover all cities on six links. Then take turns flying while the
        // other seats pass, including every legal late entry before the last
        // market fills. This is much longer than an ordinary four-player game.
        let first = [0, 3, 6, 13, 14, 10]
        let rest = RouteLine.all.indices.filter { !first.contains($0) }
        var rows: [[RouteAction]] = []
        for index in first + rest {
            let flights = (RouteLine.all[index].demand + 2) / 3
            for slot in 1...flights {
                let together = first.contains(index) && slot == flights
                rows.append(games.indices.map { $0 == 0 || together ? .fly(index) : .pass })
            }
            if rest.contains(index), index != rest.last {
                for guest in 1...3 {
                    rows.append(games.indices.map { $0 == guest ? .fly(index) : .pass })
                }
            }
        }
        while !games[0].board.finished {
            let round = games[0].board.completed
            guard round < rows.count else { return XCTFail("Expected all passengers seated") }
            for i in games.indices {
                let plan = [rows[round][i]]
                let turn = try XCTUnwrap(games[i].turn)
                if i == 0 {
                    try store.update(&games[i]) { try $0.submit(plan, for: turn) }
                    if round == 0 {
                        XCTAssertThrowsError(try store.update(&stale) { try $0.submit([.pass], for: turn) })
                        XCTAssertEqual(stale, start)
                        XCTAssertEqual(try store.loadRecord(start.setup.id), .route(games[i]))
                    }
                } else {
                    try games[i].submit(plan, for: turn)
                }
            }
            let guests = games.dropFirst().map(\.history)
            try store.update(&games[0]) { relay in
                for other in guests { try relay.merge(other) }
            }
            let reveal = games[0].history
            for i in 1..<4 { try games[i].merge(reveal) }
            let results = games.dropFirst().map(\.history)
            try store.update(&games[0]) { relay in
                for other in results { try relay.merge(other) }
            }
            let final = games[0].history
            for i in 1..<4 { try games[i].merge(final) }
            XCTAssertEqual(games[0].board.completed, round + 1)
        }
        XCTAssertEqual(games[0].board.completed, 62)
        XCTAssertEqual(games[0].board.end, .covered)
        for (seat, game) in games.enumerated() {
            let mine = game.board.scores[seat]
            let save = GameRecord.route(game).summary
            XCTAssertTrue(save.detail.contains("You · P\(seat + 1)"))
            XCTAssertEqual(save.score, mine.description)
            XCTAssertEqual(save.scoreLabel, "Your score \(mine)")
        }
        let message = Message.route(.history(games[0].history))
        let frame = try Frames.encode(message)
        print("AeroRoute \(games[0].board.completed * 4) signed orders, \(frame.count) framed bytes")
        XCTAssertGreaterThan(frame.count, Frames.limit)
        XCTAssertLessThan(frame.count, Frames.routeLimit)
        var ordinary = Frames()
        XCTAssertThrowsError(try ordinary.push(frame.prefix(4)))
        var lobby = Frames()
        let consent = try Frames.encode(.route(.verified))
        XCTAssertEqual(try lobby.push(consent + frame.prefix(2)), [.route(.verified)])
        lobby.allowRouteHistory()
        XCTAssertEqual(try lobby.push(frame.dropFirst(2)), [message])
        var reader = Frames(routeGroup: true)
        var messages: [Message] = []
        for byte in frame { messages += try reader.push(Data([byte])) }
        XCTAssertEqual(messages, [message])
        let restored = try store.loadRecord(start.setup.id)
        XCTAssertTrue(restored.pending)
        XCTAssertThrowsError(try games[0].acknowledge(start.position))
        let head = games[0].history.head
        try store.update(&games[0]) { try $0.acknowledge(head) }
        XCTAssertEqual(try store.loadRecord(start.setup.id), .route(games[0]))
        XCTAssertTrue(try store.list().games[0].finished)
        var missingAll = start
        try missingAll.merge(games[0].history)
        XCTAssertEqual(missingAll.board, games[0].board)
        var tampered = games[0].history.rows
        tampered[0][0]?.plan = RoutePlan(orders: [.fly(8)], salt: Data(Bytes.randomID()))
        XCTAssertThrowsError(try missingAll.merge(RouteHistory(rows: tampered, head: head)))
        let url = store.url(start.setup.id)
        let raw = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: raw, as: UTF8.self).contains(#""format":4"#))
        try raw.dropLast().write(to: url)
        XCTAssertEqual(try store.list().damaged, 1)
        XCTAssertThrowsError(try store.create(.route(start)))
        XCTAssertEqual(try Data(contentsOf: url), raw.dropLast())
    }

    func testExtraFrameSpaceIsReservedForGroupHistory() throws {
        var group = Frames(routeGroup: true)
        let tooLong = withUnsafeBytes(of: UInt32(Frames.routeLimit + 1).bigEndian) { Data($0) }
        XCTAssertThrowsError(try group.push(tooLong))

        // Valid JSON with whitespace padding still has to respect the per-message limit.
        var padded = try JSONEncoder().encode(Packet(version: Frames.version, message: .ping))
        padded.append(Data(repeating: 0x20, count: Frames.limit + 1 - padded.count))
        var fresh = Frames(routeGroup: true)
        let header = withUnsafeBytes(of: UInt32(padded.count).bigEndian) { Data($0) }
        XCTAssertTrue(try fresh.push(header).isEmpty)
        XCTAssertThrowsError(try fresh.push(padded))
    }

    func testSealedPassIsPrivateAndUnanimityRequiresEveryOpening() throws {
        var group = try room(2)
        let start = group[0]
        let turn = try XCTUnwrap(group[0].turn)
        XCTAssertThrowsError(try group[0].submit([], for: turn))
        try group[0].submit([.pass], for: turn)
        group[0] = try RouteMatch(restoring: group[0].archive)
        XCTAssertEqual(group[0].lockedOrders, [.pass])
        try group[1].merge(group[0].history)
        XCTAssertNil(group[1].row[0]?.plan)
        XCTAssertNil(group[1].lockedOrders)
        XCTAssertFalse(group[1].board.finished)
        try group[1].submit([.pass], for: XCTUnwrap(group[1].turn))
        XCTAssertFalse(group[1].board.finished)
        try group[0].merge(group[1].history)
        XCTAssertEqual(group[0].board.end, .allPassed)
        XCTAssertFalse(group[0].agreed)
        try group[1].merge(group[0].history)
        XCTAssertEqual(group[1].position, group[0].position)
        let end = group[1].history
        let extra = RouteHistory(rows: end.rows + [end.rows[0]], head: end.head)
        XCTAssertThrowsError(try group[1].merge(extra))
        XCTAssertEqual(group[1].history, end)
        group[0] = start
        try group[0].merge(end)
        XCTAssertEqual(group[0].board.winners, [0, 1])
    }

    func testClassicMidgameStillResumesWithOriginalEconomy() throws {
        let setup = RouteSetup(id: Array(0..<16), rules: 1, count: 2)
        var old = try RouteMatch(setup)
        try old.submit([.open(9), .add(9)], for: XCTUnwrap(old.turn))
        old = try RouteMatch(restoring: old.archive)
        let turn = try XCTUnwrap(old.turn)
        XCTAssertThrowsError(try old.submit([.pass], for: turn))
        try old.submit([.buy], for: turn)
        XCTAssertEqual(old.board.airlines.map(\.cash), [25, 15])
        XCTAssertTrue(GameRecord.route(old).summary.title.contains("Classic"))
        while let turn = old.turn { try old.submit([], for: turn) }
        XCTAssertEqual(old.board.completed, 15)
        XCTAssertEqual(old.board.end, .classic)
        XCTAssertEqual(try RouteMatch(restoring: old.archive), old)
        let new = try RouteMatch(RouteSetup(id: setup.id, count: 2))
        XCTAssertThrowsError(
            try RouteMatch(
                restoring: RouteArchive(
                    setup: new.setup, key: nil, secret: nil, history: old.history, agreed: true)))
    }

    func testSharedDeviceSavePassAndRematch() throws {
        for count in 2...4 {
            let client = try Client(access: .full)
            defer { client.close() }
            client.send(.localRoute(count))
            let initial = try client.airline(0)
            XCTAssertTrue(initial.local)
            let id = initial.position.id
            for round in 0..<2 {
                for seat in 0..<count {
                    let room = try client.route("Pass to player \(seat + 1)") {
                        $0.table?.board.completed == round && $0.table?.turn?.seat == seat
                    }
                    XCTAssertNil(room.nearby)
                    XCTAssertNil(room.table?.lockedOrders)
                    let turn = try XCTUnwrap(room.table?.turn)
                    client.send(.plan(turn, round == 0 ? [.fly(8)] : [.pass]))
                    client.send(.plan(turn, [.fly(8)]))
                    if seat == 0 && round == 0 {
                        client.send(.home)
                        let home = try client.wait("Shared save") { $0.route == nil && $0.games.count == 1 }
                        XCTAssertFalse(home.games[0].isNearby)
                        guard case .route(let saved) = try client.store.loadRecord(id) else { return XCTFail() }
                        XCTAssertNil(saved.key)
                        XCTAssertNil(saved.archive.secret)
                        XCTAssertNil(saved.lockedOrders)
                        XCTAssertFalse(GameRecord.route(saved).summary.detail.contains("You"))
                        XCTAssertNil(saved.row[0]?.signature)
                        XCTAssertEqual(saved.turn?.seat, 1)
                        client.send(.resume(id.hex))
                    }
                }
            }
            let end = try client.airline(2)
            XCTAssertEqual(end.board.end, .allPassed)
            XCTAssertTrue(end.finished)
            XCTAssertEqual(end.board.airlines.map(\.planes), Array(repeating: 1, count: count))
            XCTAssertEqual(end.board.winners.count, count)
            client.send(.rematch)
            let fresh = try client.airline(0)
            XCTAssertNotEqual(id, fresh.position.id)
            XCTAssertEqual(fresh.board.airlines[0].home, .hkg)
        }
    }
}
