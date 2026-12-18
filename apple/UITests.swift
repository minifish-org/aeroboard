import XCTest

private let bundleID = "org.minifish.aeroboard.testing"
#if os(macOS)
    import AppKit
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
        private let profileID = UUID().uuidString
    #endif

    override func setUp() async throws {
        continueAfterFailure = false
        #if os(macOS)
            let saves = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent(".build/apple/MacUITests/profiles/\(UUID().uuidString)")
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

    #if os(iOS)
        private func snapshot(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
    #endif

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

#if os(iOS)
    extension UITests {
        // Only the two test runners exchange the names and codes visible to
        // their respective users. No game data goes through this directory.
        func testNearby() async throws {
            defer { app.terminate() }
            let tmp = FileManager.default.temporaryDirectory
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
            app.buttons["Nearby"].tap()
            let own = element("Nearby name")
            XCTAssertTrue(own.waitForExistence(timeout: 10))
            let mac = try await read("mac")
            XCTAssertTrue(app.buttons["Invite \(mac)"].waitForExistence(timeout: 15))
            snapshot("Players")
            try publish("invite-me", own.label)
            let decline = app.buttons["Decline"]
            XCTAssertTrue(decline.waitForExistence(timeout: 15))
            XCTAssertTrue(app.buttons["Accept & verify"].exists)
            try publish("declining", "yes")
            decline.tap()
            let second = try await read("mac-again")
            XCTAssertNotEqual(mac, second)
            let invite = app.buttons["Invite \(second)"]
            XCTAssertTrue(invite.waitForExistence(timeout: 15))
            try publish("phone", own.label)
            invite.tap()
            let code = element("Pairing code")
            XCTAssertTrue(code.waitForExistence(timeout: 12))
            snapshot("Compare")
            let other = try await read("mac-code")
            XCTAssertEqual(code.label, other)
            try publish("phone-code", code.label)
            app.buttons["Codes match"].tap()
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
        }
    }
#endif
