#if os(macOS)
    import Darwin
    import Foundation
    import XCTest

    #if SWIFT_PACKAGE
        @testable import AeroBoardCore
    #endif

    final class ImportTests: XCTestCase {
        private func library() throws -> Store {
            let store = try temporaryStore()
            addTeardownBlock { try FileManager.default.removeItem(at: store.directory) }
            return store
        }

        func testMergePreservesSealedOrdersPrivateFleetsDatesAndExistingGame() throws {
            let old = try library()
            let current = try library()
            let key = SigningKey()
            let pins = [key.pin, SigningKey().pin]
            var fleet = try FleetMatch(FleetSetup(players: pins), us: .black, key: key, peer: pins[1])
            try fleet.arrange(testHarbor)
            try fleet.lock()
            _ = try fleet.play(XCTUnwrap(fleet.automatic))
            var route = try RouteMatch(RouteSetup(count: 2, pins: pins), key: key)
            try route.submit([.fly(8)], for: XCTUnwrap(route.turn))
            let previous: [GameRecord] = [.reversi(try Match(playerOne: .white)), .fleet(fleet), .route(route)]
            let date = Date(timeIntervalSince1970: 1_700_000_000)
            for game in previous {
                try old.create(game)
                try FileManager.default.setAttributes(
                    [.modificationDate: date], ofItemAtPath: old.url(game.stamp.id).path)
            }
            let existing = try Match(.easy)
            try current.create(existing)
            let before = try Data(contentsOf: current.url(existing.setup.id))
            XCTAssertEqual(try current.importGames(from: old.directory), .init(imported: 3))
            XCTAssertEqual(try current.importGames(from: old.directory), .init(identical: 3))
            let games = try current.list().games
            XCTAssertEqual(games.count, 4)
            XCTAssertEqual(games.first?.id, existing.setup.id.hex)
            XCTAssertEqual(try Data(contentsOf: current.url(existing.setup.id)), before)
            for game in previous {
                let id = game.stamp.id
                XCTAssertTrue(try current.loadRecord(id) == game)
                XCTAssertEqual(try Data(contentsOf: current.url(id)), try Data(contentsOf: old.url(id)))
                let attrs = try FileManager.default.attributesOfItem(atPath: current.url(id).path)
                XCTAssertEqual(attrs[.modificationDate] as? Date, date)
                XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
            }
        }

        func testDifferentAndDamagedCopiesNeverReplaceDestination() throws {
            let old = try library()
            let current = try library()
            var existing = try Match(.easy)
            try old.create(existing)
            try existing.play(.place(26))
            try current.create(existing)
            let damaged = try Match(.hard)
            try old.create(damaged)
            let bytes = Data("unreadable".utf8)
            try bytes.write(to: current.url(damaged.setup.id))
            try old.create(Match(.medium))
            XCTAssertEqual(try current.importGames(from: old.directory), .init(imported: 1, conflicts: 2))
            XCTAssertEqual(try current.load(existing.setup.id), existing)
            XCTAssertEqual(try Data(contentsOf: current.url(damaged.setup.id)), bytes)
            XCTAssertEqual(try old.load(existing.setup.id).log.count, 0)
        }

        func testRejectsLinksPipesMismatchedIDsAndInvalidFiles() throws {
            let old = try library()
            let current = try library()
            let external = try library()
            let game = try Match(.hard)
            try external.create(game)
            let outside = external.url(game.setup.id)
            try FileManager.default.createSymbolicLink(at: old.url(game.setup.id), withDestinationURL: outside)
            XCTAssertEqual(mkfifo(old.url(.randomID()).path, 0o600), 0)
            try Data(contentsOf: outside).write(to: old.url(.randomID()))
            try Data(repeating: 1, count: 160 * 1024 + 1).write(to: old.url(.randomID()))
            try Data("bad".utf8).write(to: old.url(.randomID()))
            try Data().write(to: old.directory.appending(path: ".writer"))
            XCTAssertEqual(try current.importGames(from: old.directory), .init(unreadable: 5))
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: current.directory.path).isEmpty)
            XCTAssertEqual(try current.importGames(from: current.directory), .init())
            XCTAssertThrowsError(try current.importGames(from: outside))
        }

        func testImportWhileWriterBusyCanBeRetried() throws {
            let old = try library()
            let current = try library()
            try old.create(Match(.medium))
            let lock = open(current.directory.appending(path: ".writer").path, O_CREAT | O_RDWR, 0o600)
            XCTAssertGreaterThanOrEqual(lock, 0)
            defer { close(lock) }
            XCTAssertEqual(flock(lock, LOCK_EX | LOCK_NB), 0)
            XCTAssertEqual(try current.importGames(from: old.directory), .init(failed: 1))
            XCTAssertTrue(try current.list().games.isEmpty)
            XCTAssertEqual(flock(lock, LOCK_UN), 0)
            XCTAssertEqual(try current.importGames(from: old.directory), .init(imported: 1))
        }

        @MainActor
        func testEngineRefreshesLibraryAndGuardsAnOpenGame() async throws {
            let old = try library()
            let current = try library()
            let saved = try Match(playerOne: .white)
            try old.create(saved)
            let (screens, updates) = AsyncStream<Screen>.makeStream()
            let engine = Engine(store: current) { updates.yield($0) }
            defer {
                engine.send(.stop)
                updates.finish()
            }
            var results = screens.makeAsyncIterator()
            let home = await results.next()
            XCTAssertEqual(home?.games.count, 0)
            let report = try await engine.importGames(from: old.directory)
            XCTAssertEqual(report.imported, 1)
            let library = await results.next()
            XCTAssertEqual(library?.games.first?.id, saved.setup.id.hex)
            XCTAssertNil(library?.nearby)
            engine.send(.resume(saved.setup.id.hex))
            let playing = await results.next()
            XCTAssertEqual(playing?.table?.position, saved.stamp)
            try old.create(Match(.hard))
            do {
                _ = try await engine.importGames(from: old.directory)
                XCTFail("An active game must keep its library")
            } catch GameError.illegal {}
            XCTAssertEqual(try current.list().games.count, 1)
        }
    }
#endif
