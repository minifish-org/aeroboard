import XCTest

#if os(iOS)
    import UIKit
#endif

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
            if isPad { XCUIDevice.shared.orientation = .portrait }
            app.launchEnvironment["AEROBOARD_SAVES"] = "Library/Caches/test-\(profileID)"
            app.launch()
        #endif
        XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Resume"].exists)
    }

    #if os(iOS)
        private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

        private func rotate(_ direction: UIDeviceOrientation) {
            XCUIDevice.shared.orientation = direction
            // UIKit may announce an orientation before the accessibility tree
            // publishes the new window bounds, especially after a cold resume.
            let deadline = Date(timeIntervalSinceNow: 5)
            var frame = app.windows.firstMatch.frame
            while (frame.width > frame.height) != direction.isLandscape && Date() < deadline {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
                frame = app.windows.firstMatch.frame
            }
            if (frame.width > frame.height) != direction.isLandscape { snapshot("After rotation") }
            XCTAssertEqual(frame.width > frame.height, direction.isLandscape, "Window bounds \(frame)")
            XCTAssertGreaterThan(min(frame.width, frame.height), 550, "Expected a native iPad window")
        }
    #endif

    private var supportsWideLayout: Bool {
        #if os(macOS)
            true
        #else
            isPad
        #endif
    }

    private func useWideLayout(_ wide: Bool) {
        #if os(macOS)
            // A previous launch can leave either a narrow or a wide window.
            // If one edge hits the screen, grow the rest from the other edge.
            let window = app.windows.firstMatch
            let target = wide ? max(1040, window.frame.height + 80) : 478
            for right in [true, false] {
                let delta = target - window.frame.width
                if abs(delta) < 8 { break }
                let handle = window.coordinate(withNormalizedOffset: CGVector(dx: right ? 1 : 0, dy: 0.5))
                    .withOffset(CGVector(dx: right ? -2 : 2, dy: 0))
                let frame = NSScreen.screens.first { $0.frame.contains(handle.screenPoint) }?.visibleFrame
                let room = frame.map { right ? $0.maxX - handle.screenPoint.x : handle.screenPoint.x - $0.minX }
                let amount = min(delta, (room ?? .infinity) - 5)
                if delta > 0 && amount < 8 { continue }
                let destination = handle.withOffset(CGVector(dx: right ? amount : -amount, dy: 0))
                handle.click(forDuration: 0.15, thenDragTo: destination)
            }
            XCTAssertEqual(window.frame.width > window.frame.height, wide)
        #else
            if isPad { rotate(wide ? .landscapeLeft : .portrait) }
        #endif
    }

    private var gameWindow: XCUIElement {
        #if os(macOS)
            app.windows.firstMatch
        #else
            app
        #endif
    }

    private func snapshot(_ name: String) {
        #if os(iOS)
            // The app-only capture can use a portrait crop after an iPad
            // rotation. Capture the isolated simulator's display instead.
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        #else
            let image = XCTAttachment(screenshot: gameWindow.screenshot())
        #endif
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
            useWideLayout(true)
            snapshot("Wide home on Mac")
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
            useWideLayout(false)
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
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["Same device"].waitForExistence(timeout: 5))
            app.buttons["Same device"].click()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 6))
            app.buttons["C4"].click()
            XCTAssertTrue(element("Game status").label.contains("White to play"))
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(element("Game status").label.contains("Black to play"))
            snapshot("Shared board on Mac")
            useWideLayout(true)
            XCTAssertLessThan(element("H1").frame.maxX, element("Game status").frame.minX)
            XCTAssertTrue(element("C3").label.contains("White"))
            snapshot("Wide shared board on Mac")
            assertOfflineProcess()
        }
    #else
        func testSameDeviceGame() throws {
            defer {
                app.terminate()
                if isPad { XCUIDevice.shared.orientation = .portrait }
            }
            func checkBoard() {
                for name in ["A1", "A8", "H1", "H8"] {
                    XCTAssertTrue(gameWindow.frame.contains(element(name).frame), name)
                }
            }
            if isPad {
                snapshot("Portrait home")
                rotate(.landscapeLeft)
                snapshot("Landscape home")
            }
            app.buttons["Same device"].tap()
            let status = element("Game status")
            XCTAssertTrue(status.waitForExistence(timeout: 5))
            XCTAssertTrue(status.label.contains("Black to play"))
            XCTAssertEqual(legal.count, 4)
            checkBoard()
            app.buttons["C4"].tap()
            XCTAssertTrue(status.label.contains("White to play"))
            XCTAssertEqual(legal.count, 3)
            XCTAssertTrue(element("C4").label.contains("Black"))
            snapshot("Same device")
            if isPad {
                app.buttons["Face to face"].tap()
                XCTAssertTrue(app.buttons["Side by side"].waitForExistence(timeout: 5))
                checkBoard()
                rotate(.portrait)
                XCTAssertTrue(status.label.contains("White to play"))
                XCTAssertTrue(
                    app.descendants(matching: .any).matching(
                        NSPredicate(format: "label CONTAINS 'Player 2, White, 1 disc'")
                    ).firstMatch.exists)
                checkBoard()
                snapshot("Across the table")
                app.buttons["Side by side"].tap()
                XCTAssertTrue(app.buttons["Face to face"].exists)
                snapshot("Portrait shared board")
                rotate(.portraitUpsideDown)
                checkBoard()
                XCTAssertTrue(status.label.contains("White to play"))
                rotate(.portrait)
            }
            app.terminate()
            app.launch()
            XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 8))
            app.buttons["Resume"].tap()
            let local = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reversi · Same device'")).firstMatch
            XCTAssertTrue(local.waitForExistence(timeout: 6))
            XCTAssertTrue(local.label.contains("White to play"))
            local.tap()
            XCTAssertTrue(app.buttons["C3"].waitForExistence(timeout: 5))
            app.buttons["C3"].tap()
            XCTAssertTrue(status.label.contains("Black to play"))
            XCTAssertTrue(element("C3").label.contains("White"))
            if isPad {
                rotate(.landscapeRight)
                checkBoard()
                XCTAssertTrue(element("C3").label.contains("White"))
                for _ in 0..<60 {
                    if app.buttons["Rematch"].exists { break }
                    let next = legal.firstMatch
                    XCTAssertTrue(next.isHittable)
                    next.tap()
                }
                XCTAssertTrue(app.buttons["Rematch"].waitForExistence(timeout: 5))
                XCTAssertTrue(status.label.contains("Final score"))
                XCTAssertFalse(status.label.contains("You "))
                snapshot("Shared result")
                app.buttons["Rematch"].tap()
                XCTAssertTrue(app.buttons["New game"].waitForExistence(timeout: 5))
                XCTAssertTrue(status.label.contains("Black to play"))
                XCTAssertTrue(
                    app.descendants(matching: .any).matching(
                        NSPredicate(format: "label CONTAINS 'Player 2, Black, 2 discs'")
                    ).firstMatch.exists)
            } else {
                app.buttons["New game"].tap()
            }
            XCTAssertEqual(legal.count, 4)
            XCTAssertFalse(app.buttons["Reconnect"].exists)
        }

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
        defer {
            app.terminate()
            #if os(iOS)
                if isPad { XCUIDevice.shared.orientation = .portrait }
            #endif
        }
        if fleet {
            app.buttons["Fleet Duel"].choose()
            XCTAssertTrue(app.buttons["Fleet Duel rules"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Play AI"].exists)
            XCTAssertFalse(app.buttons["Same device"].exists)
            useWideLayout(true)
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
            if supportsWideLayout {
                XCTAssertTrue(element("Targets chart").exists)
                XCTAssertTrue(element("My fleet chart").exists)
                XCTAssertTrue(element("Targets A1").label.contains("untried"))
                XCTAssertFalse(app.buttons["Targets A1"].exists)
                XCTAssertLessThan(element("Targets F1").frame.maxX, element("A1").frame.minX)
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
            if supportsWideLayout {
                XCTAssertFalse(app.buttons["My fleet"].exists)
                XCTAssertEqual(
                    app.descendants(matching: .any).matching(
                        NSPredicate(format: "identifier MATCHES 'My fleet [A-F][1-6]'")
                    ).count, 36)
                XCTAssertFalse(app.buttons["My fleet A1"].exists)
                XCTAssertLessThan(element("F1").frame.maxX, element("My fleet A1").frame.minX)
                XCTAssertTrue(gameWindow.frame.contains(element("My fleet F6").frame))
            }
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
                #if os(iOS)
                    if isPad && i == 0 {
                        element("My fleet B2").tap()
                        XCTAssertTrue(fire.exists)
                        rotate(.portrait)
                        XCTAssertTrue(app.buttons["My fleet"].waitForExistence(timeout: 5))
                        XCTAssertFalse(element("My fleet B2").exists)
                        XCTAssertTrue(fire.exists)
                        snapshot("Portrait aim")
                        rotate(.landscapeRight)
                        XCTAssertTrue(element("Targets chart").waitForExistence(timeout: 5))
                        XCTAssertTrue(fire.isHittable)
                    }
                #endif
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
                    useWideLayout(false)
                    app.buttons["My fleet"].choose()
                    XCTAssertTrue(app.buttons["Back to targets"].waitForExistence(timeout: 6))
                    snapshot("Own waters")
                    if supportsWideLayout {
                        useWideLayout(true)
                        XCTAssertTrue(element("My fleet chart").waitForExistence(timeout: 5))
                        XCTAssertTrue(aim.exists)
                    } else {
                        app.buttons["Back to targets"].choose()
                    }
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
            XCTAssertTrue(
                app.staticTexts["They fire first"].exists || element("Targets chart").label.contains("They fire first"))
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
