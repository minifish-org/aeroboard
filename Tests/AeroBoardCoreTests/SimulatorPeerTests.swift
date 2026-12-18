#if os(macOS)
    import Foundation
    import XCTest
    #if SWIFT_PACKAGE
        @testable import AeroBoardCore
    #endif

    /// The simulator UI and a second Swift engine play over the real transport. The test
    /// runners exchange only human-visible information and synchronization markers.
    final class SimulatorPeerTests: XCTestCase {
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

        private func rendezvous(_ simulator: String, since: Date, runner: Process) throws -> URL {
            var root: URL?
            var nextLookup = Date.distantPast
            while runner.isRunning && Date().timeIntervalSince(since) < 180 {
                // Reinstalling the runner may change the container. Avoid starting
                // a separate simctl process on every poll while XCTest launches.
                if Date() >= nextLookup {
                    root = try container(simulator, "org.minifish.aeroboard.uitests.xctrunner")
                    nextLookup = Date().addingTimeInterval(5)
                }
                if let root {
                    let marker = root.appending(path: "tmp/AeroBoard.ready")
                    if let date = try? marker.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate,
                        date >= since, let id = try? String(contentsOf: marker, encoding: .utf8),
                        UUID(uuidString: id) != nil
                    {
                        return root.appending(path: "tmp/\(id)")
                    }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            throw GameError.timeout
        }

        func testSimulatorAgainstMac() throws {
            let env = ProcessInfo.processInfo.environment
            guard env["AEROBOARD_SIMULATOR_TEST"] == "1", let sim = env["SIM_ID"] else {
                throw XCTSkip("Run scripts/test-ios.sh nearby with a dedicated simulator.")
            }
            let runner = Process()
            runner.executableURL = URL(filePath: "/usr/bin/xcodebuild")
            runner.arguments = [
                "test-without-building", "-quiet", "-jobs", "2", "-project", "AeroBoard.xcodeproj", "-scheme",
                "UITests",
                "-only-testing:UITests/UITests/testNearby", "-destination", "platform=iOS Simulator,id=" + sim,
                "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
                "-derivedDataPath", ".build/apple/UITests",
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
                throw GameError.timeout
            }

            let mac = try Client()
            defer { mac.close() }
            mac.send(.nearby)
            let first = try XCTUnwrap(mac.lobby(.browsing).name)
            try publish("mac", first)
            let phone = try read("invite-me")
            mac.send(.invite(try mac.find(phone)))
            _ = try mac.lobby(.comparing)
            _ = try read("declining")
            let next = try mac.wait("decline") { $0.nearby?.state == .browsing && $0.nearby?.name != first }
            try publish("mac-again", XCTUnwrap(next.nearby?.name))
            let invitation = try mac.lobby(.comparing, timeout: 20)
            guard invitation.incoming == true, try invitation.name == read("phone") else { throw GameError.identity }
            let code = try XCTUnwrap(invitation.code)
            try publish("mac-code", code)
            guard try read("phone-code") == code else { throw GameError.identity }
            mac.send(.confirm(code))
            _ = try mac.lobby(.connected)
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
            let root = try XCTUnwrap(container(sim, "org.minifish.aeroboard.testing"))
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
