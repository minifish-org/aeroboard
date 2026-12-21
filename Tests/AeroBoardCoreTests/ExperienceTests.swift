import AVFAudio
import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class ExperienceTests: XCTestCase {
    private func home(_ games: [GameRecord]) -> Screen {
        Screen(table: nil, nearby: nil, games: games.map(\.summary), damaged: 0, note: "")
    }

    private func pair() throws -> [Match] {
        let keys = [SigningKey(), SigningKey()]
        let setup = Setup(players: keys.map(\.pin))
        return try [Side.black, Side.white].map {
            try Match(setup, us: $0, key: keys[$0.index], peer: keys[$0.other.index].pin)
        }
    }

    func testRecentGamesKeepDistinctGroupsAndCopiesWithoutListingTheWholeLibrary() throws {
        let a = try pair()[0]
        let b = try pair()[1]
        let games: [GameRecord] = try [
            .reversi(a), .reversi(b), .reversi(a.branch(.medium)), .reversi(b.branch(.medium)),
        ]
        let screen = home(games)
        XCTAssertEqual(screen.resumeGames.map(\.id), games.prefix(3).map { $0.stamp.id.hex })
        XCTAssertEqual(screen.games.map(\.id), games.map { $0.stamp.id.hex })
        var entries = screen.games
        for index in 0..<3 {
            entries[index].hidden = true
            let hidden = Screen(table: nil, nearby: nil, games: entries, damaged: 0, note: "")
            XCTAssertEqual(hidden.resumeGames.map(\.id), screen.resumeGames.dropFirst(index + 1).map(\.id))
            XCTAssertEqual(hidden.games.count, 4)
        }
    }

    func testEachLocalModeKeepsOneSlotEvenWhenFinished() throws {
        let ai = try GameRecord.reversi(Match(.hard))
        let board = try GameRecord.reversi(Match(playerOne: .white))
        let map = try GameRecord.route(RouteMatch(RouteSetup(count: 4)))
        let local: [GameRecord] = try [
            ai, .reversi(Match(.medium)), board, .reversi(Match(playerOne: .black)),
            map, .route(RouteMatch(RouteSetup(count: 2))),
        ]
        XCTAssertEqual(home(local).resumeGames.map(\.id), [ai, board, map].map { $0.stamp.id.hex })
        var ended = try RouteMatch(RouteSetup(count: 2))
        for _ in 0..<2 {
            let turn = try XCTUnwrap(ended.turn)
            try ended.submit([.pass], for: turn)
        }
        XCTAssertTrue(home([.route(ended), map]).resumeGames.isEmpty)
    }

    func testArchiveAndReopenWithoutEditingAnySave() throws {
        let client = try Client()
        defer { client.close() }
        client.send(.new(.easy))
        let first = try client.table(0, playable: true)
        client.send(.rematch)
        let newer = try XCTUnwrap(
            client.wait("new ID") { $0.table?.position.id != first.position.id && $0.table != nil }.table)
        client.send(.home)
        let home = try client.wait("two games") { $0.table == nil && $0.games.count == 2 }
        let id = newer.position.id.hex
        XCTAssertEqual(home.resumeGames.map(\.id), [id])
        let url = client.store.url(newer.position.id)
        let data = try Data(contentsOf: url)
        client.send(.hide(id))
        _ = try client.wait("hidden") { $0.resumeGames.isEmpty && $0.games.count == 2 }
        XCTAssertEqual(try Data(contentsOf: url), data)
        XCTAssertEqual(try client.store.load(first.position.id).stamp, first.position)
        let restarted = try Client(using: client.store)
        defer { restarted.close(keepFiles: true) }
        let fresh = try restarted.wait("persistent archive") { $0.games.count == 2 }
        XCTAssertTrue(fresh.resumeGames.isEmpty)
        restarted.send(.resume(id))
        XCTAssertEqual(try restarted.table(0).position, newer.position)
        restarted.send(.home)
        _ = try restarted.wait("unhidden") { $0.table == nil && $0.resumeGames.first?.id == id }
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testVisibilityMarkersCannotReplaceOtherFiles() throws {
        let client = try Client()
        defer { client.close() }
        let game = try Match(.easy)
        let id = game.stamp.id
        try client.store.create(game)
        let marker = client.store.url(id).deletingPathExtension().appendingPathExtension("hidden")
        let existing = Data("unrelated".utf8)
        try existing.write(to: marker)
        XCTAssertFalse(try XCTUnwrap(client.store.list().games.first).hidden)
        XCTAssertThrowsError(try client.store.setHidden(true, id: id))
        XCTAssertThrowsError(try client.store.setHidden(false, id: id))
        XCTAssertEqual(try Data(contentsOf: marker), existing)
        try FileManager.default.removeItem(at: marker)
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: false)
        let file = marker.appending(path: "keep")
        try existing.write(to: file)
        XCTAssertThrowsError(try client.store.setHidden(false, id: id))
        XCTAssertEqual(try Data(contentsOf: file), existing)
    }

    func testFinalReceiptRemainsRecoverableUntilAcknowledged() throws {
        var games = try pair()
        while !games[0].board.finished {
            let board = games[0].board
            let i = board.turn.index
            let action = board.mustPass ? Action.pass : .place(board.legal.trailingZeroBitCount)
            let step = try games[i].play(action)
            let receipt = try games[1 - i].receive(step)
            if games[i].board.finished {
                XCTAssertTrue(games[i].pending)
                XCTAssertEqual(home([.reversi(games[i])]).resumeGames.count, 1)
                XCTAssertTrue(home([.reversi(games[1 - i])]).resumeGames.isEmpty)
            }
            try games[i].acknowledge(receipt)
        }
        XCTAssertTrue(home(games.map(GameRecord.reversi)).resumeGames.isEmpty)
    }

    func testEveryRoundAccountsForFaresAndNewAirports() throws {
        for count in 2...4 {
            var board = try RouteBoard(count: count)
            XCTAssertTrue(board.lastFlights.isEmpty)
            try board.settle(Array(repeating: [.fly(8)], count: count))
            XCTAssertEqual(board.lastFlights.count, 1)
            let shared = try XCTUnwrap(board.lastFlights.first)
            XCTAssertEqual(shared.pilots, Array(0..<count))
            XCTAssertEqual(shared.pool, RouteMoney(dollars: 12))
            XCTAssertEqual(board.lastFees, Array(repeating: 3, count: count))
            XCTAssertEqual(board.changes, Array(repeating: RouteMoney(dollars: 12 / count - 3), count: count))
            var sampler = RouteSampler(seed: UInt64(count))
            while !board.finished {
                try board.settle(try board.airlines.indices.map { try sampler.plan(in: board, seat: $0) })
                for i in board.airlines.indices {
                    let change = board.lastFlights.reduce(RouteMoney.zero) { $0 + $1.change(for: i) }
                    XCTAssertEqual(change - RouteMoney(dollars: board.lastFees[i]), board.changes[i])
                }
            }
        }
    }

    func testPublicRevealWorksEvenForAnIncumbentWhoPassed() throws {
        var board = try RouteBoard(count: 2)
        try board.settle([[.fly(8)], [.fly(10)]])
        try board.settle([[.fly(8)], [.pass]])
        try board.settle([[.pass], [.fly(8)]])
        let split = try XCTUnwrap(board.lastFlights.first)
        XCTAssertEqual(split.pilots, [1])
        XCTAssertEqual(split.operators, [0, 1])
        XCTAssertEqual(split.before.fares(0), RouteMoney(dollars: 12))
        XCTAssertEqual(split.after.fares(0), RouteMoney(dollars: 8))
        XCTAssertEqual(split.change(for: 0), RouteMoney(dollars: -4))
        XCTAssertEqual(board.lastFees, [0, 0])
        try board.settle([[.pass], [.pass]])
        XCTAssertTrue(board.lastFlights.isEmpty)
    }

    func testPlacementFeedbackIsSilentOnResumeAndRepeatedFrames() throws {
        func screen(_ game: Match) -> Screen {
            Screen(table: Table(game, playable: true), nearby: nil, games: [], damaged: 0, note: "")
        }
        var game = try Match(playerOne: .black)
        var previous = screen(game)
        var effects = Set<GameSound>()
        while !game.board.finished {
            let board = game.board
            try game.play(board.mustPass ? .pass : .place(board.legal.trailingZeroBitCount))
            let next = screen(game)
            let cues = GameSound.changes(from: previous, to: next)
            if board.mustPass {
                XCTAssertTrue(cues.isEmpty)
            } else {
                XCTAssertEqual(cues.first, .disc)
            }
            XCTAssertTrue(GameSound.changes(from: next, to: next).isEmpty)
            XCTAssertTrue(GameSound.changes(from: home([]), to: next).isEmpty)
            effects.formUnion(cues)
            previous = next
        }
        XCTAssertEqual(effects, [.disc, .flip, .cascade, .finish])
    }

    func testEachSoundDecodesAndContainsAudio() throws {
        for cue in GameSound.allCases {
            #if SWIFT_PACKAGE || os(macOS)
                let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                    .deletingLastPathComponent().deletingLastPathComponent()
                    .appending(path: "Sources/AeroBoard/Sounds/\(cue.rawValue).wav")
            #else
                try XCTSkipUnless(Bundle.main.bundleIdentifier == "org.minifish.aeroboard.testing")
                let url = try XCTUnwrap(Bundle.main.url(forResource: cue.rawValue, withExtension: "wav"))
            #endif
            let player = try AVAudioPlayer(contentsOf: url)
            XCTAssertTrue((0.04...1).contains(player.duration), cue.rawValue)
            let file = try AVAudioFile(forReading: url)
            let samples = try XCTUnwrap(
                AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: samples)
            let channel = try XCTUnwrap(samples.floatChannelData?[0])
            let peak = UnsafeBufferPointer(start: channel, count: Int(samples.frameLength)).reduce(Float.zero) {
                max($0, abs($1))
            }
            XCTAssertTrue((0.02..<1).contains(peak), cue.rawValue)
        }
    }

    func testGroupFinishWaitsForFinalAgreement() throws {
        let keys = [SigningKey(), SigningKey()]
        let setup = RouteSetup(count: 2, pins: keys.map(\.pin))
        var a = try RouteMatch(setup, key: keys[0])
        var b = try RouteMatch(setup, key: keys[1])
        func screen(_ match: RouteMatch, connected: Bool) -> Screen {
            var screen = home([.route(match)])
            let table = RouteTable(
                board: match.board, position: match.position, turn: match.turn,
                locked: match.row.map { $0 != nil }, lockedOrders: match.lockedOrders, seat: match.seat,
                agreed: match.agreed, connected: connected)
            screen.route = RouteScreen(
                nearby: nil, seat: 0, count: 2, roster: nil, table: table, waiting: [], votes: [], note: "")
            return screen
        }
        try a.submit([.pass], for: XCTUnwrap(a.turn))
        try b.submit([.pass], for: XCTUnwrap(b.turn))
        try b.merge(a.history)
        let locked = screen(a, connected: true)
        try a.merge(b.history)
        XCTAssertTrue(a.board.finished)
        let settled = screen(a, connected: false)
        XCTAssertEqual(settled.resumeGames.count, 1)
        XCTAssertEqual(GameSound.changes(from: locked, to: settled), [])
        try a.acknowledge(a.history.head)
        let final = screen(a, connected: true)
        XCTAssertTrue(final.resumeGames.isEmpty)
        XCTAssertEqual(GameSound.changes(from: settled, to: final), [.finish])
        XCTAssertEqual(GameSound.changes(from: final, to: final), [])
        XCTAssertEqual(GameSound.changes(from: home([]), to: final), [])
    }

    func testSealedChoiceSoundsIdenticalUntilReveal() throws {
        let client = try Client(access: .full)
        defer { client.close() }
        client.send(.localRoute(3))
        var last = try client.wait("P1") { $0.route?.table?.turn?.seat == 0 }
        for (i, choice) in [RouteAction.pass, .fly(8), .fly(8)].enumerated() {
            let turn = try XCTUnwrap(last.route?.table?.turn)
            client.send(.plan(turn, [choice]))
            let next = try client.wait("next seat") { $0.route?.table?.turn != turn }
            let table = try XCTUnwrap(next.route?.table)
            let sounds = GameSound.changes(from: last, to: next)
            if i < 2 {
                XCTAssertTrue(table.board.lastFlights.isEmpty)
                XCTAssertNil(table.lockedOrders)
                XCTAssertEqual(sounds, [.lock])
            } else {
                XCTAssertEqual(table.board.lastFlights.first?.pilots, [1, 2])
                XCTAssertEqual(sounds, [.takeoff, .settle])
                let copy = try client.store.loadRecord(table.position.id)
                guard case .route(let saved) = copy else { return XCTFail("Expected AeroRoute") }
                XCTAssertEqual(saved.board.lastFlights, table.board.lastFlights)
                XCTAssertTrue(GameSound.changes(from: home([copy]), to: next).isEmpty)
            }
            last = next
        }
    }
}
