import XCTest

private let bundleID = "org.minifish.aeroboard.testing"
#if os(macOS)
    import AppKit
    private let desktopProfiles = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/apple/MacUITests/profiles")
    private let desktopURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/apple/ui/mac/debug/AeroBoard.app")
#endif

@MainActor
final class UITests: XCTestCase {
    #if os(macOS)
        private let app = XCUIApplication(url: desktopURL)
        private let offlinePID = ProcessInfo.processInfo.environment["AEROBOARD_OFFLINE_PID"].flatMap(Int32.init)
    #else
        private let app = XCUIApplication(bundleIdentifier: bundleID)
    #endif
    private let profileID = UUID().uuidString

    override func setUp() async throws {
        continueAfterFailure = false
        #if os(macOS)
            let saves = desktopProfiles.appendingPathComponent("test-" + profileID)
            app.launchEnvironment["AEROBOARD_SAVES"] = saves.path
            if offlinePID != nil {
                assertOfflineProcess()
                app.activate()
            } else {
                XCTAssertTrue(
                    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
                    "Close AeroBoard before running the desktop test")
                app.launch()
            }
        #else
            app.launchEnvironment["AEROBOARD_SAVES"] = "Library/Caches/test-\(profileID)"
            app.launch()
        #endif
        XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Resume"].exists)
    }

    private var gameWindow: XCUIElement {
        #if os(macOS)
            app.windows.firstMatch
        #else
            app
        #endif
    }

    private func snapshot(_ name: String) {
        let image = XCTAttachment(screenshot: gameWindow.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private var legal: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'legal move'"))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    #if os(macOS)
        private func assertOfflineProcess() {
            if let pid = offlinePID {
                let instances = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                XCTAssertEqual(instances.map(\.processIdentifier), [pid])
                print("AeroBoard ran with network denied, pid \(pid)")
            }
        }

        private func desktopTurn() -> Bool {
            for _ in 0..<5 {
                app.activate()
                if legal.firstMatch.waitForExistence(timeout: 1) { return true }
                if app.buttons["Rematch"].exists { return false }
            }
            XCTFail("The foreground game did not resume")
            return false
        }

        func testDesktop() {
            defer { app.terminate() }
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            app.buttons["Play AI"].click()
            XCTAssertTrue(desktopTurn())
            XCTAssertEqual(legal.count, 4)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'C4,'")).firstMatch.click()
            XCTAssertTrue(desktopTurn())
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(desktopTurn())
            XCTAssertTrue(element("Game status").label.contains("C5"))
            let before = window.frame
            let handle = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
                .withOffset(CGVector(dx: -2, dy: -2))
            handle.click(forDuration: 0.15, thenDragTo: handle.withOffset(CGVector(dx: -155, dy: -150)))
            XCTAssertLessThan(window.frame.width, before.width)
            for corner in ["A1", "H1", "A8", "H8"] {
                XCTAssertTrue(window.frame.contains(element(corner).frame))
            }
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
            app.buttons["Resume"].click()
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Medium AI'")).firstMatch.click()
            XCTAssertTrue(desktopTurn())
            for _ in 0..<60 {
                if !desktopTurn() { break }
                app.typeKey(.return, modifierFlags: [])
            }
            XCTAssertTrue(app.buttons["Rematch"].waitForExistence(timeout: 5))
            XCTAssertTrue(element("Game status").label.contains("Black 10   White 54"))
            app.typeKey("r", modifierFlags: .command)
            XCTAssertTrue(desktopTurn())
            XCTAssertEqual(legal.count, 3)
            assertOfflineProcess()
        }
    #else
        func testControls() {
            defer { app.terminate() }
            app.buttons["How to play"].tap()
            XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
            snapshot("Rules")
            app.buttons["Back"].tap()
            for level in ["Hard", "Easy"] {
                let option = app.buttons[level]
                option.tap()
                XCTAssertTrue(option.label.contains("selected"))
                app.buttons["Play AI"].tap()
                XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
                app.buttons["C4"].tap()
                app.buttons["New game"].tap()
                XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
                XCTAssertEqual(legal.count, 4)
                app.buttons["Back"].tap()
                app.buttons["Resume"].tap()
                XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(level) AI")).count, 2)
                app.buttons["Back"].tap()
            }
        }

        func testOfflineGame() throws {
            defer { app.terminate() }
            snapshot("Home")
            app.buttons["Play AI"].tap()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
            XCTAssertEqual(Set(legal.allElementsBoundByIndex.map(\.identifier)), ["D3", "C4", "F5", "E6"])
            let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES '[A-H][1-8]'"))
            XCTAssertEqual(cells.count, 64)
            for corner in ["A1", "H1", "A8", "H8"] {
                XCTAssertTrue(app.frame.contains(element(corner).frame))
            }
            snapshot("Opening")
            let c4 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'C4,'")).firstMatch
            XCTAssertTrue(c4.isHittable)
            c4.tap()
            let f2 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'F2,'")).firstMatch
            XCTAssertTrue(f2.waitForExistence(timeout: 8))
            snapshot("After reply")
            app.terminate()
            app.launch()
            let resume = app.buttons["Resume"]
            XCTAssertTrue(resume.waitForExistence(timeout: 8))
            resume.tap()
            let match = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Medium AI'")).firstMatch
            XCTAssertTrue(match.waitForExistence(timeout: 5))
            match.tap()
            XCTAssertTrue(f2.waitForExistence(timeout: 8))
            snapshot("Resumed")
            for _ in 0..<60 {
                let next = legal.firstMatch
                if !next.waitForExistence(timeout: 2) { break }
                XCTAssertTrue(next.isHittable)
                next.tap()
            }
            let rematch = app.buttons["Rematch"]
            XCTAssertTrue(rematch.waitForExistence(timeout: 5))
            XCTAssertTrue(element("Game status").label.contains("Black 7   White 57"))
            snapshot("Final")
            rematch.tap()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
            XCTAssertEqual(legal.count, 3)
            snapshot("Rematch")
        }
    #endif
}

extension XCUIElement {
    // SwiftUI Text can expose its string as AXValue on macOS.
    fileprivate var displayedText: String {
        let text = label
        return text.isEmpty ? (value as? String ?? "") : text
    }

    fileprivate func choose() {
        #if os(macOS)
            click()
        #else
            tap()
        #endif
    }
}

extension UITests {
    // Only the two test runners exchange the names and codes visible to
    // their respective users. No game data goes through this directory.
    #if os(iOS)
        func testNearby() async throws { try await playNearby(fleet: false) }
    #endif
    func testFleetDuel() async throws { try await playNearby(fleet: true) }

    /// Find a valid move from the same labels available to VoiceOver. The
    /// private layout is random and is never supplied to the UI test driver.
    private func dragScout() throws {
        let cells = app.buttons.matching(NSPredicate(format: "identifier MATCHES '[A-F][1-6]'"))
        func squares(_ text: String) -> [Int] {
            cells.matching(NSPredicate(format: "label CONTAINS %@", text)).allElementsBoundByIndex.map {
                let id = Array($0.identifier.utf8)
                return Int(id[1] - 49) * 6 + Int(id[0] - 65)
            }.sorted()
        }
        func name(_ i: Int) -> String { String(UnicodeScalar(65 + i % 6)!) + String(i / 6 + 1) }
        let scout = squares("Scout")
        guard scout.count == 2 else { return XCTFail("Expected a two-square Scout") }
        let stride = scout[1] - scout[0]
        let open = Set(squares("open water"))
        let next = try XCTUnwrap(
            open.sorted().first { i in
                (stride == 6 || i % 6 < 5) && open.contains(i + stride)
            })
        let from = app.buttons[name(scout[0])]
        let to = app.buttons[name(next)]
        #if os(macOS)
            from.click(forDuration: 0.2, thenDragTo: to)
        #else
            from.press(forDuration: 0.2, thenDragTo: to)
        #endif
        XCTAssertEqual(squares("Scout"), [next, next + stride])
    }

    private func playNearby(fleet: Bool) async throws {
        defer { app.terminate() }
        if fleet {
            app.buttons["Fleet Duel"].choose()
            XCTAssertTrue(app.buttons["Fleet Duel rules"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Play AI"].exists)
            snapshot("Fleet cover")
            app.buttons["How to play"].choose()
            XCTAssertTrue(app.staticTexts["Follow the ripples"].waitForExistence(timeout: 6))
            snapshot("Fleet rules")
            app.buttons["Back"].choose()
        }
        #if os(macOS)
            let tmp = URL.cachesDirectory.appending(path: "AeroBoardUI")
        #else
            let tmp = FileManager.default.temporaryDirectory
        #endif
        let id = profileID
        let dir = tmp.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let marker = tmp.appendingPathComponent("AeroBoard.ready")
        try id.write(to: marker, atomically: true, encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: marker)
            try? FileManager.default.removeItem(at: dir)
        }
        func publish(_ name: String, _ data: String) throws {
            try data.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        func read(_ name: String) async throws -> String {
            for _ in 0..<300 {
                if let value = try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) {
                    return value
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw NSError(domain: "Waiting for Mac \(name)", code: 1)
        }
        app.buttons["Nearby"].choose()
        let own = element("Nearby name")
        XCTAssertTrue(own.waitForExistence(timeout: 10))
        let mac = try await read("mac")
        XCTAssertTrue(app.buttons["Invite \(mac)"].waitForExistence(timeout: 15))
        snapshot("Players")
        let name = own.displayedText
        XCTAssertFalse(name.isEmpty)
        try publish("invite-me", name)
        let decline = app.buttons["Decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accept & verify"].exists)
        try publish("declining", "yes")
        decline.choose()
        let second = try await read("mac-again")
        XCTAssertNotEqual(mac, second)
        let invite = app.buttons["Invite \(second)"]
        XCTAssertTrue(invite.waitForExistence(timeout: 15))
        try publish("phone", own.displayedText)
        invite.choose()
        let code = element("Pairing code")
        XCTAssertTrue(code.waitForExistence(timeout: 12))
        snapshot("Compare")
        let other = try await read("mac-code")
        let localCode = code.displayedText
        XCTAssertEqual(localCode, other)
        try publish("phone-code", localCode)
        app.buttons["Codes match"].choose()
        if fleet {
            let ready = app.buttons["Ready"]
            XCTAssertTrue(ready.waitForExistence(timeout: 10))
            let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES '[A-F][1-6]'"))
            XCTAssertEqual(cells.count, 36)
            for id in ["A1", "F1", "A6", "F6", "Shuffle", "Rotate", "Ready"] {
                XCTAssertTrue(gameWindow.frame.contains(element(id).frame), id)
            }
            snapshot("Private deployment")
            #if os(macOS)
                app.typeKey("s", modifierFlags: [])
                app.buttons["Scout"].click()
                app.typeKey("r", modifierFlags: [])
            #else
                app.buttons["Shuffle"].choose()
                app.buttons["Scout"].choose()
                app.buttons["Rotate"].choose()
            #endif
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'open water'")).firstMatch.choose()
            try dragScout()
            ready.choose()
            let aim = app.buttons["Select a target"]
            XCTAssertTrue(aim.waitForExistence(timeout: 12))
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'untried'")).count, 36)
            snapshot("Concealed sea")
            for (i, coordinate) in ["F2", "E1", "A1", "B1", "C1", "D1", "A3", "A4", "A5", "E6", "F6"].enumerated() {
                XCTAssertTrue(aim.waitForExistence(timeout: 12))
                #if os(macOS)
                    if i == 0 {
                        for _ in 0..<5 { app.typeKey(.rightArrow, modifierFlags: []) }
                        app.typeKey(.downArrow, modifierFlags: [])
                        app.typeKey(.return, modifierFlags: [])
                    } else {
                        app.buttons[coordinate].click()
                    }
                #else
                    app.buttons[coordinate].choose()
                #endif
                let fire = app.buttons["Fire at " + coordinate]
                XCTAssertTrue(fire.waitForExistence(timeout: 5))
                if i == 2 { snapshot("Aimed shot") }
                #if os(macOS)
                    if i == 0 { app.typeKey(.space, modifierFlags: []) } else { fire.click() }
                #else
                    fire.choose()
                #endif
                if i == 1 {
                    XCTAssertTrue(aim.waitForExistence(timeout: 12))
                    XCTAssertTrue(element("F2").label.contains("Miss"))
                    XCTAssertTrue(element("E1").label.contains("Ripple"))
                    app.buttons["B2"].choose()
                    XCTAssertTrue(app.buttons["Fire at B2"].exists)
                    app.buttons["F2"].choose()
                    XCTAssertFalse(app.buttons["Fire at B2"].exists)
                    XCTAssertFalse(app.buttons["Fire at F2"].exists)
                    XCTAssertTrue(element("Fleet status").label.contains("F2 · Miss"))
                    XCTAssertFalse(aim.isEnabled)
                    app.terminate()
                    _ = try await read("away")
                    app.launch()
                    XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 8))
                    app.buttons["Resume"].choose()
                    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fleet Duel'")).firstMatch.choose()
                    _ = try await read("restored")
                    XCTAssertTrue(aim.waitForExistence(timeout: 15))
                    XCTAssertTrue(element("E1").label.contains("Ripple"))
                } else if i == 5 {
                    XCTAssertTrue(aim.waitForExistence(timeout: 12))
                    XCTAssertTrue(element("D1").label.contains("Flagship sunk"))
                    snapshot("Flagship sunk")
                    app.buttons["My fleet"].choose()
                    XCTAssertTrue(app.buttons["Back to targets"].waitForExistence(timeout: 6))
                    snapshot("Own waters")
                    app.buttons["Back to targets"].choose()
                }
            }
            XCTAssertTrue(app.buttons["Rematch"].waitForExistence(timeout: 12))
            try publish("verified", "yes")
            let digest = try await read("fleet-final")
            XCTAssertTrue(element("Fleet status").label.contains("Victory"))
            XCTAssertTrue(
                app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", digest, digest))
                    .firstMatch.exists)
            snapshot("Fleet result")
            app.buttons["Rematch"].choose()
            XCTAssertTrue(ready.waitForExistence(timeout: 12))
            XCTAssertTrue(app.staticTexts["They fire first"].exists)
            try publish("leave", "yes")
            XCTAssertTrue(app.buttons["Reconnect"].waitForExistence(timeout: 12))
            XCTAssertFalse(app.buttons["Continue vs AI"].exists)
            snapshot("Fleet paused")
            app.buttons["Back"].choose()
            app.buttons["Resume"].choose()
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fleet Duel'")).count, 2)
            snapshot("Fleet saves")
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Victory'")).firstMatch.choose()
            XCTAssertTrue(app.buttons["Reconnect"].waitForExistence(timeout: 8))
            XCTAssertTrue(element("Fleet status").label.contains("Victory"))
            return
        }
        #if os(iOS)
            let c4 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'C4,'")).firstMatch
            XCTAssertTrue(c4.waitForExistence(timeout: 8))
            c4.tap()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
            snapshot("Shared")
            let available = Set(legal.allElementsBoundByIndex.map(\.identifier))
            XCUIDevice.shared.press(.home)
            // Wait until our opponent has actually observed the lost stream.
            // iOS can pass through runningBackground between XCTest polls.
            _ = try await read("away-1")
            try publish("resuming-1", "yes")
            app.activate()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 20))
            _ = try await read("restored-1")
            XCTAssertEqual(Set(legal.allElementsBoundByIndex.map(\.identifier)), available)
            for interruption in 2...3 {
                app.terminate()
                _ = try await read("away-\(interruption)")
                app.launch()
                let resume = app.buttons["Resume"]
                XCTAssertTrue(resume.waitForExistence(timeout: 8))
                resume.tap()
                try publish("resuming-\(interruption)", "yes")
                app.buttons.matching(NSPredicate(format: "label CONTAINS 'Nearby'")).firstMatch.tap()
                XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 25))
                _ = try await read("restored-\(interruption)")
                XCTAssertEqual(Set(legal.allElementsBoundByIndex.map(\.identifier)), available)
            }
            snapshot("Reconnected")
            for _ in 0..<60 {
                let next = legal.firstMatch
                if !next.waitForExistence(timeout: 4) { break }
                next.tap()
            }
            XCTAssertTrue(app.buttons["Rematch"].waitForExistence(timeout: 10))
            let final = try await read("score")
            XCTAssertTrue(element("Game status").label.contains(final))
            snapshot("Shared result")
            app.buttons["Rematch"].tap()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 10))
            try publish("leave", "yes")
            let branch = app.buttons["Continue vs AI"]
            XCTAssertTrue(branch.waitForExistence(timeout: 25))
            snapshot("Paused")
            branch.tap()
            app.buttons["Create AI copy"].tap()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 10))
            app.buttons["Back"].tap()
            app.buttons["Resume"].tap()
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Nearby'")).count, 2)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Local copy'")).count, 1)
            snapshot("Separate saves")
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Final'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["Reconnect"].waitForExistence(timeout: 5))
            XCTAssertTrue(element("Game status").label.contains(final))
            XCTAssertEqual(legal.count, 0)
            snapshot("Archived result")
        #endif
    }
}
