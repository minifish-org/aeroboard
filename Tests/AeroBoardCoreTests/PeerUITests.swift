#if os(macOS)
    import Foundation
    import XCTest
    #if SWIFT_PACKAGE
        @testable import AeroBoardCore
    #endif

    /// The iOS or Mac UI and independent Swift clients play over the real transport. The test
    /// runners exchange only human-visible information and synchronization markers.
    final class PeerUITests: XCTestCase {
        private enum RunnerError: Error {
            case stopped(status: Int32, waitingFor: String)
            case timedOut(waitingFor: String)

            init(_ runner: Process, waitingFor marker: String) {
                self =
                    runner.isRunning
                    ? .timedOut(waitingFor: marker)
                    : .stopped(status: runner.terminationStatus, waitingFor: marker)
            }
        }

        private let desktopProfiles = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: ".build/apple/MacUITests/profiles")

        private func container(_ simulator: String, _ bundle: String) throws -> URL? {
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(filePath: "/usr/bin/xcrun")
            process.arguments = ["simctl", "get_app_container", simulator, bundle, "data"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let path = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return URL(filePath: path.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        private func rendezvous(_ simulator: String?, since: Date, runner: Process) throws -> URL {
            // The macOS XCTest runner has its own sandbox. Its rendezvous file
            // belongs in its cache, separate from the debug app’s test saves.
            var root: URL? =
                simulator == nil
                ? FileManager.default.homeDirectoryForCurrentUser.appending(
                    path: "Library/Containers/org.minifish.aeroboard.uitests.xctrunner/Data/Library/Caches/AeroBoardUI")
                : nil
            var nextLookup = Date.distantPast
            while runner.isRunning && Date().timeIntervalSince(since) < 180 {
                // Reinstalling the runner may change the container. Avoid starting
                // a separate simctl process on every poll while XCTest launches.
                if let simulator, Date() >= nextLookup {
                    root = try container(simulator, "org.minifish.aeroboard.uitests.xctrunner")?.appending(path: "tmp")
                    nextLookup = Date().addingTimeInterval(5)
                }
                if let root {
                    let marker = root.appending(path: "AeroBoard.ready")
                    if let date = try? marker.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate,
                        date >= since, let id = try? String(contentsOf: marker, encoding: .utf8),
                        UUID(uuidString: id) != nil
                    {
                        return root.appending(path: id)
                    }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            throw RunnerError(runner, waitingFor: "AeroBoard.ready")
        }

        func testSimulatorAgainstMac() throws { try runGame(.reversi) }
        func testSharedLobbySimulatorAgainstMac() throws { try runGame(.route, lobby: true) }
        func testFleetSimulatorAgainstMac() throws { try runGame(.fleet) }
        func testFleetDesktopAgainstPeer() throws { try runGame(.fleet, desktop: true) }
        func testRouteSimulatorAgainstGroup() throws { try runGame(.route) }
        func testRouteDesktopAgainstGroup() throws { try runGame(.route, desktop: true) }

        private func runGame(_ game: GameKind, desktop: Bool = false, lobby: Bool = false) throws {
            let env = ProcessInfo.processInfo.environment
            let sim = desktop ? nil : env["SIM_ID"]
            if desktop {
                try XCTSkipUnless(env["AEROBOARD_DESKTOP_TEST"] == "1", "Run scripts/test-mac.sh fleet or route.")
            } else if env["AEROBOARD_SIMULATOR_TEST"] != "1" || sim == nil {
                throw XCTSkip("Run scripts/test-ios.sh nearby, lobby, fleet or route with an iOS simulator.")
            }
            let test =
                switch game {
                case .reversi: "testNearby"
                case .fleet: "testFleetDuel"
                case .route: lobby ? "testGuestLobby" : "testRouteNearby"
                }
            let runner = Process()
            runner.executableURL = URL(filePath: "/usr/bin/xcodebuild")
            runner.arguments = [
                "test-without-building", "-quiet", "-jobs", "2", "-project", "AeroBoard.xcodeproj", "-scheme",
                "UITests",
                "-only-testing:UITests/UITests/" + test,
                "-destination",
                sim.map { "platform=iOS Simulator,id=" + $0 } ?? "platform=macOS",
                "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
                "-derivedDataPath", desktop ? ".build/apple/MacUITests" : ".build/apple/UITests",
            ]
            let start = Date()
            try runner.run()
            defer {
                if runner.isRunning {
                    runner.terminate()
                    runner.waitUntilExit()
                }
            }
            let folder = try rendezvous(sim, since: start, runner: runner)
            func publish(_ name: String, _ value: String = "yes") throws {
                try value.write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
            }
            func read(_ name: String) throws -> String {
                let end = Date().addingTimeInterval(30)
                while runner.isRunning && Date() < end {
                    if let value = try? String(contentsOf: folder.appending(path: name), encoding: .utf8) {
                        return value
                    }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                throw RunnerError(runner, waitingFor: name)
            }

            if game == .route {
                if lobby {
                    let inviter = try Client(access: .full)
                    defer { inviter.close() }
                    let result = try inviteApp([inviter], publish, read)
                    let root = try XCTUnwrap(container(XCTUnwrap(sim), "org.minifish.aeroboard.testing"))
                    let saves = root.appending(path: "Library/Caches/test-" + folder.lastPathComponent)
                    let mobile = Store(directory: saves)
                    guard case .route(let host) = try inviter.store.loadRecord(result.position.id),
                        case .route(let guest) = try mobile.loadRecord(result.position.id)
                    else { throw GameError.invalid }
                    XCTAssertEqual(guest.seat, 1)
                    XCTAssertEqual(guest.history, host.history)
                    XCTAssertEqual(guest.board, result.board)
                    XCTAssertEqual(try mobile.list().games.map(\.kind), [.route])
                    print("Reversi → Nearby → AeroRoute \(result.id), P2 round 1, histories agree \(result.digest)")
                } else {
                    try runRoute(sim, folder, publish, read)
                }
                runner.waitUntilExit()
                XCTAssertEqual(runner.terminationStatus, 0)
                return
            }
            let mac = try Client(access: game == .fleet ? .full : .free)
            defer { mac.close() }
            mac.send(.nearby(game))
            let first = try XCTUnwrap(mac.lobby(.browsing).name)
            try publish("mac", first)
            let phone = try read("invite-me")
            mac.send(.invite(game, try mac.find(phone)))
            _ = try mac.lobby(.comparing)
            _ = try read("declining")
            var next = try mac.wait("decline") { $0.nearby?.state == .browsing && $0.nearby?.name != first }
            if game == .fleet {
                mac.updateAccess(.free)
                mac.send(.nearby(.fleet))
                next = try mac.wait("Join after switching roles") {
                    $0.access == .free && $0.nearby?.state == .browsing
                }
            }
            try publish("mac-again", XCTUnwrap(next.nearby?.name))
            let invitation = try mac.lobby(.comparing, timeout: 20)
            guard invitation.incoming == true, try invitation.name == read("phone") else { throw GameError.identity }
            let code = try XCTUnwrap(invitation.code)
            try publish("mac-code", code)
            guard try read("phone-code") == code else { throw GameError.identity }
            mac.send(.confirm(code))
            _ = try mac.lobby(.connected)
            if game == .fleet {
                let first = try mac.duel("Fleet ready") { $0.playable }
                let id = first.position.id
                mac.send(.arrange(id, testHarbor))
                mac.send(.lockFleet(id))
                for (i, square) in [0, 2, 4, 7, 9, 11, 12, 14, 16, 19].enumerated() {
                    let turn = try mac.duel("Fleet turn \(i)", timeout: i == 0 ? 60 : 35) {
                        $0.canAim && $0.sea.shots.count == 2 * i + 1
                    }
                    guard turn.opponent == nil else { throw GameError.invalid }
                    mac.send(.fire(turn.position, square))
                    if i == 1 {
                        let saved = try mac.duel("Fourth shot") { $0.sea.shots.count == 4 && !$0.pending }
                        _ = try mac.lobby(.reconnecting, timeout: 35)
                        try publish("away")
                        _ = try mac.lobby(.connected, timeout: 45)
                        let resumed = try mac.duel("Fleet recovered") { $0.playable }
                        XCTAssertEqual(resumed.position, saved.position)
                        try publish("restored")
                    }
                }
                let final = try mac.duel("Final reveal", timeout: 30) { $0.finished }
                XCTAssertEqual(final.sea.winner, .black)
                XCTAssertEqual(final.sea.shots.count, 21)
                XCTAssertEqual(final.sea.shots.first?.reading, .water)
                XCTAssertEqual(final.sea.shots[2].reading, .ripple)
                _ = try read("verified")
                let root: URL
                if let sim {
                    root = try XCTUnwrap(container(sim, "org.minifish.aeroboard.testing")).appending(
                        path: "Library/Caches")
                } else {
                    root = desktopProfiles
                }
                let uiStore = Store(directory: root.appending(path: "test-" + folder.lastPathComponent))
                let one = try XCTUnwrap(mac.store.loadRecord(id).duel)
                let two = try XCTUnwrap(uiStore.loadRecord(id).duel)
                XCTAssertEqual(try one.history(), try two.history())
                XCTAssertEqual(final.opponent, two.layout)
                XCTAssertEqual(one.confirmed, one.stamp.seq)
                try publish("fleet-final", final.digest)
                print("Fleet Duel verified on both clients after \(final.sea.shots.count) shots.")
                _ = try mac.lobby(.offered, timeout: 30)
                mac.send(.rematch)
                let rematch = try mac.duel("Swapped first player") { $0.position.id != id && $0.playable }
                XCTAssertEqual(rematch.us, .black)
                _ = try read("leave")
                mac.send(.home)
                runner.waitUntilExit()
                XCTAssertEqual(runner.terminationStatus, 0)
                return
            }
            let simID = try XCTUnwrap(sim)
            let board = try mac.table(1, playable: true)
            mac.send(.place(board.position, board.legal.trailingZeroBitCount))
            let saved = try mac.table(2).position
            for i in 1...3 {
                _ = try mac.lobby(.reconnecting, timeout: 30)
                let lost = Date()
                try publish("away-\(i)")
                // Include simulator cold start in the app's existing 45-second
                // recovery window. Record the user's Resume action separately.
                let state = try mac.wait("recovery \(i)", timeout: 50) {
                    $0.nearby?.state == .connected || $0.nearby?.state == .paused
                }
                guard state.nearby?.state == .connected else { throw GameError.timeout }
                let connected = Date()
                let marker = folder.appending(path: "resuming-\(i)")
                let resume = try XCTUnwrap(
                    marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                let recovered = try mac.table(2).position
                guard recovered == saved else { throw GameError.divergent }
                print(
                    "Interruption \(i), move 2. Before Resume \(resume.timeIntervalSince(lost)) s, from Resume \(connected.timeIntervalSince(resume)) s."
                )
                try publish("restored-\(i)")
            }
            var sequence = 2
            while sequence < 120 {
                let state = try mac.wait("simulator move", timeout: 25) {
                    guard let table = $0.table else { return false }
                    return table.sequence > sequence && !table.pending && (table.legal != 0 || table.finished)
                }
                let table = try XCTUnwrap(state.table)
                sequence = table.sequence
                if table.finished {
                    let score = "Black \(table.score(.black))   White \(table.score(.white))"
                    try publish("score", score)
                    print("Shared result after \(sequence) actions, \(score).")
                    break
                }
                mac.send(.place(table.position, table.legal.trailingZeroBitCount))
            }
            _ = try mac.lobby(.offered, timeout: 25)
            mac.send(.rematch)
            let opening = try mac.table(0, playable: true)
            mac.send(.place(opening.position, opening.legal.trailingZeroBitCount))
            _ = try read("leave")
            let root = try XCTUnwrap(container(simID, "org.minifish.aeroboard.testing"))
            let simulator = Store(directory: root.appending(path: "Library/Caches/test-" + folder.lastPathComponent))
            for id in [saved.id, opening.position.id] {
                let one = try mac.store.load(id).history()
                let two = try simulator.load(id).history()
                XCTAssertEqual(one, two)
                XCTAssertEqual(one.confirmed, one.head)
            }
            mac.send(.home)
            runner.waitUntilExit()
            XCTAssertEqual(runner.terminationStatus, 0)
        }
    }
#endif

#if os(macOS)
    extension PeerUITests {
        /// Three independent Swift clients join the app through Bonjour. The
        /// rendezvous directory carries only human-readable UI coordination.
        private func runRoute(
            _ sim: String?, _ folder: URL, _ publish: (String, String) throws -> Void,
            _ read: (String) throws -> String
        ) throws {
            let guests = try (1...3).map { _ in try Client() }
            defer { for client in guests { client.close() } }
            for (i, guest) in guests.enumerated() {
                guest.send(.nearby([GameKind.reversi, .fleet, .route][i]))
                let name = try XCTUnwrap(guest.lobby(.browsing).name)
                try publish("airline-\(i)", name)
                let inviter = try read("inviter-\(i)")
                if i == 0 { _ = try guest.find(inviter) }
                try publish("found-\(i)", "yes")
                let invitation = try guest.invitation(.route, incoming: true, timeout: 35)
                let code = try XCTUnwrap(invitation.code)
                guard invitation.name == inviter else { throw GameError.identity }
                try publish("route-mac-\(i)", code)
                guard try read("route-ui-\(i)") == code else { throw GameError.identity }
                guest.send(.confirm(code))
                _ = try guest.route("Joined group") { $0.count == i + 2 && $0.seat == i + 1 }
            }
            let first = try guests[0].airline(0)
            let id = first.position.id
            // The UI passes on the first row, then the four players cover
            // all 91 seats. Rows describe the three independent guests.
            let flights = [
                [8, 8, 9], [10, 10, 9], [12, 12, 11], [14, 14, 13], [7, 7, 7],
                [5, 5, 6], [4, 3, 4], [2, 2, 3], [1, 0, 1],
            ]
            for round in flights.indices {
                if round == 2 {
                    _ = try guests[2].airline(round)
                    guests[2].send(.suspend(true))
                    _ = try guests[0].route("Game paused") { $0.waiting == [3] }
                    try publish("paused", "yes")
                    _ = try read("resume")
                    guests[2].send(.suspend(false))
                }
                for (i, guest) in guests.enumerated() {
                    let table = try guest.airline(round)
                    if i == 0 {
                        try publish("round-\(round)", "yes")
                        _ = try guest.route("App plan \(round)", timeout: 55) {
                            $0.table?.locked[0] == true && $0.table?.board.completed == round
                        }
                        if round == 0 {
                            try publish("sealed", "yes")
                            _ = try guest.route("Inviter quit during planning") { $0.nearby?.state == .reconnecting }
                            try publish("away", "yes")
                            for peer in guests {
                                let restored = try peer.airline(0)
                                XCTAssertEqual(restored.position.id, id)
                                XCTAssertEqual(restored.locked, [true, false, false, false])
                            }
                            try publish("rejoined", "yes")
                            _ = try read("locked")
                        }
                    }
                    guest.send(.plan(try XCTUnwrap(table.turn), [.fly(flights[round][i])]))
                }
            }
            let final = try guests[0].airline(flights.count)
            XCTAssertEqual(final.board.end, .covered)
            XCTAssertEqual(final.board.waiting, 0)
            XCTAssertEqual(final.board.scores.map(\.description), ["$2.67", "$7.67", "$7.67", "$15"])
            _ = try read("complete")
            let root: URL
            if let sim {
                root = try XCTUnwrap(container(sim, "org.minifish.aeroboard.testing")).appending(path: "Library/Caches")
            } else {
                root = desktopProfiles
            }
            let store = Store(directory: root.appending(path: "test-" + folder.lastPathComponent))
            guard case .route(let saved) = try store.loadRecord(id), saved.agreed, saved.seat == 0 else {
                throw GameError.invalid
            }
            for (i, guest) in guests.enumerated() {
                let table = try guest.airline(flights.count)
                XCTAssertEqual(table.position, final.position)
                guard case .route(let other) = try guest.store.loadRecord(id), other.seat == i + 1,
                    other.history == saved.history && other.agreed && table.board == saved.board
                else { throw GameError.divergent }
            }
            try publish("digest", final.digest)
            print("AeroRoute UI and three peers agreed \(final.digest) \(saved.board.scores)")
            for guest in guests {
                _ = try guest.route("Vote to play again") { $0.votes.contains(0) }
                guest.send(.rematch)
            }
            for guest in guests {
                let next = try guest.airline(0)
                XCTAssertNotEqual(next.position.id, id)
                XCTAssertEqual(next.board.airlines[0].home, .hkg)
            }
            // Reverse the roles. The app must also be able to receive an
            // invitation into an existing party and submit as its third seat.
            _ = try read("leave")
            for guest in guests { guest.send(.home) }
            _ = try inviteApp(Array(guests.prefix(2)), publish, read)
        }

        private func inviteApp(
            _ players: [Client], _ publish: (String, String) throws -> Void, _ read: (String) throws -> String
        ) throws -> RouteTable {
            let inviter = players[0]
            inviter.updateAccess(.full)
            inviter.send(.nearby(.route))
            if players.count == 2 {
                players[1].send(.nearby(.fleet))
                try inviter.inviteRoute(players[1], count: 2)
            }
            let name = try XCTUnwrap(inviter.lobby(.browsing).name)
            try publish("leader", name)
            inviter.send(.invite(.route, try inviter.find(read("guest"))))
            let code = try XCTUnwrap(inviter.invitation(.route, incoming: false).code)
            try publish("invitation", code)
            guard try read("accept") == code else { throw GameError.identity }
            inviter.send(.confirm(code))
            let party = try inviter.route("App joined") { $0.count == players.count + 1 && $0.canStart }
            _ = try read("seated")
            inviter.send(.depart(try XCTUnwrap(party.roster)))
            for client in players {
                let turn = try XCTUnwrap(client.airline(0).turn)
                client.send(.plan(turn, [.pass]))
            }
            let result = try inviter.airline(1)
            XCTAssertEqual(result.board.airlines[players.count].flights[8], 1)
            for player in players.dropFirst() { XCTAssertEqual(try player.airline(1).position, result.position) }
            try publish("guest-settled", "yes")
            _ = try read("guest-finished")
            try publish("closed", "yes")
            return result
        }
    }
#endif
