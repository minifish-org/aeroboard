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
        let chinese = name.contains("Chinese")
        app.launchArguments = [
            "-AppleLanguages", chinese ? "(zh-Hans)" : "(en)", "-AppleLocale", chinese ? "zh_CN" : "en_US",
        ]
        #if os(macOS)
            let saves = desktopProfiles.appendingPathComponent("test-" + profileID)
            app.launchEnvironment["AEROBOARD_SAVES"] =
                name.contains("ImportSavedGames") ? saves.appendingPathComponent("Matches").path : saves.path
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
            if name.contains("Checkout") {
                try XCTSkipUnless(ProcessInfo.processInfo.environment["AEROBOARD_CHECKOUT"] == "1")
            } else {
                let guest = name.contains("Guest") || name.contains("FleetDuel")
                app.launchEnvironment["AEROBOARD_TEST_ACCESS"] = guest ? "free" : "full"
            }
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
            // During rotation the accessibility frame can report the new
            // orientation at a transient scale. Require the native size and
            // two stable readings before checking the board or taking a shot.
            let deadline = Date(timeIntervalSinceNow: 5)
            let window = app.windows.firstMatch
            var frame = window.frame
            var stable = 0
            while stable < 2 && Date() < deadline {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
                let next = window.frame
                if (next.width > next.height) == direction.isLandscape, min(next.width, next.height) > 550,
                    next == frame
                {
                    stable += 1
                } else {
                    stable = 0
                }
                frame = next
            }
            if stable < 2 { snapshot("After rotation") }
            XCTAssertEqual(stable, 2, "iPad window did not settle at native size")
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
            // A restored window may still be moving. Wait for each actual
            // resize, try the opposite edge at the screen boundary, and
            // allow a second attempt if the first drag just took focus.
            let window = app.windows.firstMatch
            let target = wide ? max(1040, window.frame.height + 80) : 478
            for right in [true, false, true, false] {
                let before = window.frame.width
                let delta = target - before
                if abs(delta) < 8 { break }
                app.activate()
                // The right side of a short window contains the scroll
                // indicator. Grab the edge beside the title bar instead.
                let handle = window.coordinate(withNormalizedOffset: CGVector(dx: right ? 1 : 0, dy: 0))
                    .withOffset(CGVector(dx: right ? -1 : 1, dy: 18))
                let frame = NSScreen.screens.first { $0.frame.contains(handle.screenPoint) }?.visibleFrame
                let room = frame.map { right ? $0.maxX - handle.screenPoint.x : handle.screenPoint.x - $0.minX }
                let amount = min(delta, (room ?? .infinity) - 5)
                if delta > 0 && amount < 8 { continue }
                let destination = handle.withOffset(CGVector(dx: right ? amount : -amount, dy: 0))
                handle.click(forDuration: 0.15, thenDragTo: destination)
                let deadline = Date(timeIntervalSinceNow: 1)
                while abs(window.frame.width - before) < 2 && Date() < deadline {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
                }
            }
            let frame = window.frame
            if (frame.width > frame.height) != wide { snapshot("Window after resize") }
            XCTAssertEqual(frame.width > frame.height, wide, "Window \(frame) after resizing toward \(target)")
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
            // rotation. Capture the simulator display including the status bar.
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

    // Saving and publishing an accepted move can outlast the tap. Observe
    // the new screen without issuing a second action or delaying a fast one.
    private func waitForUpdate(_ ready: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline {
            if ready() { return true }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        return ready()
    }

    // Exercise empty padding with a single physical click, without an accessibility fallback.
    private func hit(_ name: String, x: CGFloat, y: CGFloat) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 4), "Missing \(name)")
        let point = button.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        #if os(macOS)
            point.click()
        #else
            point.tap()
        #endif
    }

    func testChinesePlay() {
        defer { app.terminate() }
        #if os(macOS)
            useWideLayout(false)
        #endif
        XCTAssertEqual(app.buttons["Play AI"].label, "人机对战")
        XCTAssertEqual(app.buttons["Fleet Duel"].label, "海战棋")
        XCTAssertEqual(app.buttons["AeroRoute"].label, "航线争夺战")
        snapshot("Chinese home")
        routeButton("Same device")
        XCTAssertTrue(element("Game status").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Game status").label.contains("黑棋"))
        XCTAssertTrue(element("C4").label.contains("可以落子"))
        routeButton("C4")
        XCTAssertTrue(waitForUpdate { element("Game status").label.contains("轮到白棋落子") })
        snapshot("Chinese board")
        routeButton("Back")
        routeButton("Fleet Duel")
        routeButton("How to play")
        XCTAssertTrue(app.staticTexts["观察水波"].waitForExistence(timeout: 6))
        routeButton("Privacy policy")
        XCTAssertTrue(element("AeroBoard 隐私政策").waitForExistence(timeout: 5))
        snapshot("Chinese privacy")
        routeButton("Close privacy")
        routeButton("Back")
        routeButton("AeroRoute")
        routeButton("Same device")
        routeButton("4 人")
        XCTAssertTrue(element("Chosen route").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Chosen route").displayedText.contains("曼谷"))
        XCTAssertTrue(element("Route estimate").displayedText.contains("若其他人跳过"))
        snapshot("Chinese route")
        for seat in 1...4 {
            if seat > 1 { routeButton("开始回合") }
            routeButton("Send plane")
            if seat < 4 {
                XCTAssertTrue(element("Pass player").waitForExistence(timeout: 6))
                XCTAssertFalse(element("Round P1").exists)
                XCTAssertFalse(element("Round everyone").exists)
                XCTAssertFalse(element("Fare split BKK–HKG").exists)
            }
        }
        let split = element("Fare split BKK–HKG")
        XCTAssertTrue(split.waitForExistence(timeout: 6))
        XCTAssertTrue(split.displayedText.contains("6 名乘客"))
        XCTAssertTrue(split.displayedText.contains("1 架，共 4 架"))
        XCTAssertTrue(element("Round everyone").displayedText.contains("曼谷"))
        XCTAssertTrue(split.displayedText.contains("$12"))
        XCTAssertTrue(element("Round everyone").displayedText.contains("机场费 $3"))
        snapshot("Chinese reveal")
        XCTAssertTrue(gameWindow.frame.contains(split.frame), "Split \(split.frame) outside \(gameWindow.frame)")
        routeButton("开始回合")
        routeButton("Standings")
        XCTAssertTrue(element("Fare split BKK–HKG").waitForExistence(timeout: 5))
        routeButton("Done")

        // Two contested routes need more room than one shared result. Scroll
        // the breakdown on short displays and keep the next turn accessible.
        for seat in 1...4 {
            if seat > 1 { routeButton("开始回合") }
            routeButton(seat <= 2 ? "Market SHA–TYO" : "Market BKK–KUL")
            routeButton("Send plane")
        }
        let top = element("Fare split SHA–TYO")
        let bottom = element("Fare split BKK–KUL")
        let start = app.buttons["开始回合"]
        XCTAssertTrue(top.waitForExistence(timeout: 6))
        XCTAssertTrue(bottom.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isHittable)
        let original = start.frame
        snapshot("Two contested routes")
        if bottom.frame.maxY > original.minY {
            #if os(macOS)
                app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -520)
            #else
                app.scrollViews.firstMatch.swipeUp()
            #endif
            XCTAssertTrue(waitForUpdate { bottom.frame.maxY <= original.minY })
            snapshot("Second fare split")
        }
        XCTAssertTrue(gameWindow.frame.contains(bottom.frame))
        XCTAssertTrue(bottom.displayedText.contains("1 架，共 2 架"))
        XCTAssertEqual(start.frame, original)
        XCTAssertTrue(start.isHittable)
        routeButton("Back")
        resumeFromHome()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS '黑白棋'")).firstMatch.waitForExistence(
                timeout: 5))
        XCTAssertFalse(app.buttons["导入存档…"].exists)
        snapshot("Chinese saves")
        let hide = app.buttons.matching(identifier: "Hide from Resume")
        XCTAssertEqual(hide.count, 2)
        hide.firstMatch.choose()
        XCTAssertTrue(waitForUpdate { hide.count == 1 })
        routeButton("Back")
        showOtherSaves()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS '航线争夺战'")).firstMatch.waitForExistence(timeout: 5))
        snapshot("Chinese archive")
    }

    #if os(iOS)
        func testChineseGuest() {
            defer { app.terminate() }
            routeButton("Fleet Duel")
            XCTAssertEqual(app.buttons["Unlock both games"].label, "解锁两款游戏")
            routeButton("Unlock both games")
            XCTAssertTrue(app.buttons["Restore purchases"].waitForExistence(timeout: 8))
            XCTAssertEqual(app.buttons["Restore purchases"].label, "恢复购买")
            snapshot("Chinese store")
            routeButton("Close purchase")
            routeButton("Nearby")
            XCTAssertTrue(element("Waiting for invitation").waitForExistence(timeout: 10))
            XCTAssertEqual(element("Waiting for invitation").displayedText, "正在等待邀请")
            snapshot("Chinese guest lobby")
        }

        func testResumeAndSound() throws {
            defer { app.terminate() }
            routeButton("How to play")
            let toggle = app.switches["Sound effects"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 6))
            let original = try XCTUnwrap(toggle.value as? String)
            XCTAssertTrue(["0", "1"].contains(original))
            let changed = original == "1" ? "0" : "1"
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -24, dy: 0)).tap()
            XCTAssertTrue(waitForUpdate { toggle.value as? String == changed })
            app.terminate()
            app.launch()
            routeButton("How to play")
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            XCTAssertTrue(waitForUpdate { toggle.value as? String == changed })
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -24, dy: 0)).tap()
            XCTAssertTrue(waitForUpdate { toggle.value as? String == original })
            routeButton("Back")
            routeButton("Same device")
            routeButton("C4")
            XCTAssertTrue(waitForUpdate { element("Game status").label.contains("White to play") })
            routeButton("Back")
            routeButton("Play AI")
            routeButton("New game")
            routeButton("Back")
            resumeFromHome()
            let hide = app.buttons.matching(identifier: "Hide from Resume")
            XCTAssertTrue(hide.firstMatch.waitForExistence(timeout: 6))
            XCTAssertEqual(hide.count, 2)
            snapshot("Only current slots")
            hide.firstMatch.tap()
            XCTAssertTrue(waitForUpdate { hide.count == 1 })
            hide.firstMatch.tap()
            XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Resume"].exists)
            app.terminate()
            app.launch()
            XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Resume"].exists)
            showOtherSaves()
            let board = app.buttons.matching(NSPredicate(format: "label CONTAINS 'White to play'")).firstMatch
            XCTAssertTrue(board.waitForExistence(timeout: 6))
            board.tap()
            XCTAssertTrue(element("Game status").waitForExistence(timeout: 6))
            XCTAssertTrue(element("Game status").label.contains("White to play"))
            routeButton("Back")
            resumeFromHome()
            XCTAssertTrue(element("Game status").waitForExistence(timeout: 6))
        }

        func testCheckout() throws {
            defer { app.terminate() }
            routeButton("Fleet Duel")
            routeButton("Unlock both games")
            let purchase = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'Buy once'")).firstMatch
            guard purchase.waitForExistence(timeout: 12) else {
                snapshot("No test product")
                return XCTFail("Local StoreKit product not loaded")
            }
            XCTAssertTrue(purchase.identifier.contains("2.99"))
            snapshot("Full game purchase")
            purchase.choose()
            XCTAssertTrue(app.buttons["Start playing"].waitForExistence(timeout: 18))
            snapshot("Both games unlocked")
            routeButton("Start playing")
            XCTAssertTrue(app.buttons["Nearby"].waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["Unlock both games"].exists)
            routeButton("AeroRoute")
            XCTAssertTrue(app.buttons["Same device"].waitForExistence(timeout: 4))
            app.terminate()
            app.launch()
            routeButton("AeroRoute")
            XCTAssertTrue(app.buttons["Same device"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Unlock both games"].exists)
        }

    #endif

    func testGuestAccess() {
        defer { app.terminate() }
        func checkPrivacy() {
            routeButton("Privacy policy")
            XCTAssertTrue(element("AeroBoard privacy policy").waitForExistence(timeout: 5))
            snapshot("Privacy policy")
            routeButton("Close privacy")
        }
        XCTAssertTrue(app.buttons["Same device"].exists)
        XCTAssertTrue(app.buttons["Nearby"].exists)
        XCTAssertFalse(app.buttons["Unlock both games"].exists)
        snapshot("Free Reversi")
        routeButton("How to play")
        checkPrivacy()
        routeButton("Back")
        for game in ["Fleet Duel", "AeroRoute"] {
            routeButton(game)
            #if os(macOS)
                XCTAssertTrue(app.buttons["Nearby"].waitForExistence(timeout: 4))
                XCTAssertEqual(app.buttons["Same device"].exists, game == "AeroRoute")
                XCTAssertFalse(app.buttons["Unlock both games"].exists)
                XCTAssertFalse(app.buttons["Join Nearby"].exists)
                snapshot("Mac includes " + game)
            #else
                XCTAssertTrue(app.buttons["Nearby"].waitForExistence(timeout: 4))
                XCTAssertFalse(app.buttons["Play AI"].exists)
                XCTAssertFalse(app.buttons["Same device"].exists)
                XCTAssertFalse(app.buttons["Join Nearby"].exists)
                snapshot("Guest " + game)
                routeButton("Unlock both games")
                XCTAssertTrue(app.buttons["Restore purchases"].waitForExistence(timeout: 5))
                snapshot("Upgrade " + game)
                if game == "Fleet Duel" { checkPrivacy() }
                routeButton("Close purchase")
                routeButton("Nearby")
                XCTAssertTrue(element("Waiting for invitation").waitForExistence(timeout: 10))
                XCTAssertTrue(element("Nearby name").exists)
                let invites = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'Invite '"))
                XCTAssertFalse(invites.firstMatch.exists)
                snapshot("Join " + game)
                let name = element("Nearby name").displayedText
                routeButton("Switch to Reversi to invite")
                XCTAssertTrue(app.staticTexts["Invite to Reversi"].waitForExistence(timeout: 4))
                XCTAssertEqual(element("Nearby name").displayedText, name)
                routeButton("Back")
            #endif
        }
        routeButton("Reversi")
        XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Resume"].exists)
    }

    func testHomeSwitching() {
        defer { app.terminate() }
        if supportsWideLayout { useWideLayout(false) }
        func checkPicker(_ layout: String, saved: Bool) {
            let tab = app.buttons["Fleet Duel"]
            let nearby = app.buttons["Nearby"]
            let start = tab.frame
            let action = nearby.frame
            let resume = saved ? app.buttons["Resume"].frame : nil
            XCTAssertGreaterThanOrEqual(start.height, 44)
            for (name, marker) in [
                ("Fleet Duel", "Fleet Duel rules"), ("AeroRoute", "AeroRoute rules"), ("Reversi", "Play AI"),
            ] {
                hit(name, x: name == "AeroRoute" ? 0.015 : 0.17, y: name == "AeroRoute" ? 0.5 : 0.95)
                XCTAssertTrue(app.buttons[marker].waitForExistence(timeout: 3), "One tap should select \(name)")
                snapshot("\(layout) \(name)")
                XCTAssertEqual(tab.frame, start, name)
                XCTAssertEqual(nearby.frame, action, name)
                if let resume { XCTAssertEqual(app.buttons["Resume"].frame, resume, name) }
            }
        }
        checkPicker("Portrait", saved: false)
        hit("Same device", x: 0.82, y: 0.12)
        XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 6))
        app.buttons["Back"].choose()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        checkPicker("Saved", saved: true)
        hit("Resume", x: 0.79, y: 0.86)
        XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 6))
        app.buttons["Back"].choose()
        if supportsWideLayout {
            useWideLayout(true)
            checkPicker("Wide", saved: true)
        }
        hit("Fleet Duel", x: 0.86, y: 0.12)
        hit("Fleet Duel rules", x: 0.82, y: 0.14)
        XCTAssertTrue(app.staticTexts["Follow the ripples"].waitForExistence(timeout: 4))
        app.buttons["Back"].choose()
        hit("AeroRoute", x: 0.11, y: 0.89)
        hit("How to play", x: 0.16, y: 0.81)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 4))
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

        func testImportSavedGames() throws {
            defer { app.terminate() }
            let files = FileManager.default
            let profile = desktopProfiles.appendingPathComponent("test-" + profileID)
            let source = profile.appendingPathComponent("Matches")
            let saves = profile.appendingPathComponent("Current")
            routeButton("Same device")
            routeButton("C4")
            XCTAssertTrue(waitForUpdate { element("Game status").label.contains("White to play") })
            routeButton("Back")
            XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
            app.terminate()
            app.launchEnvironment["AEROBOARD_SAVES"] = saves.path
            let name = try XCTUnwrap(files.contentsOfDirectory(atPath: source.path).first { $0.hasSuffix(".json") })
            let original = try Data(contentsOf: source.appendingPathComponent(name))
            app.launch()
            XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["Resume"].exists)

            func pickSource() {
                let panel = app.sheets.firstMatch
                XCTAssertTrue(panel.waitForExistence(timeout: 6))
                let folder = panel.popUpButtons["where popup"]
                XCTAssertEqual(folder.value as? String, profile.lastPathComponent)
                let matches = panel.textFields.matching(NSPredicate(format: "value == 'Matches'")).firstMatch
                XCTAssertTrue(matches.waitForExistence(timeout: 5))
                matches.click()
                let confirm = panel.buttons["Import"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                confirm.click()
                XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
                XCTAssertTrue(element("Import result").waitForExistence(timeout: 8))
            }
            app.typeKey("i", modifierFlags: [.command, .shift])
            XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.sheets.firstMatch.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Resume"].exists)
            app.typeKey("i", modifierFlags: [.command, .shift])
            pickSource()
            XCTAssertEqual(element("Import result").displayedText, "Imported 1 game.")
            routeButton("Import saved games…")
            pickSource()
            XCTAssertEqual(element("Import result").displayedText, "1 already saved.")
            XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent(name)), original)
            XCTAssertEqual(try Data(contentsOf: saves.appendingPathComponent(name)), original)
            app.terminate()
            app.launch()
            resumeFromHome()
            XCTAssertTrue(element("Game status").waitForExistence(timeout: 5))
            XCTAssertTrue(element("Game status").label.contains("White to play"))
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
            let before = element("Game status").label
            let moves = Set(legal.allElementsBoundByIndex.map(\.identifier))
            app.typeKey(.escape, modifierFlags: [])
            resumeFromHome()
            XCTAssertTrue(desktopTurn())
            XCTAssertEqual(element("Game status").label, before)
            XCTAssertEqual(Set(legal.allElementsBoundByIndex.map(\.identifier)), moves)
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
            XCTAssertTrue(waitForUpdate { element("Game status").label.contains("White to play") })
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(waitForUpdate { element("Game status").label.contains("Black to play") })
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
            XCTAssertTrue(waitForUpdate { status.label.contains("White to play") })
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
            XCTAssertTrue(status.waitForExistence(timeout: 6))
            XCTAssertTrue(status.label.contains("White to play"))
            XCTAssertTrue(app.buttons["C3"].waitForExistence(timeout: 5))
            app.buttons["C3"].tap()
            XCTAssertTrue(waitForUpdate { status.label.contains("Black to play") })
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
                XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 6))
                XCTAssertEqual(legal.count, 4)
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

    func testRouteNearby() async throws { try await playNearby(fleet: false, route: true) }
    func testGuestLobby() async throws { try await playNearby(fleet: false, lobby: true) }

    private func playNearby(fleet: Bool, route: Bool = false, lobby: Bool = false) async throws {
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
        if lobby {
            try await joinFromReversi(players: 2, publish, read)
            return
        }
        if route {
            try await routeGroup(publish, read)
            return
        }
        let guest = fleet && app.launchEnvironment["AEROBOARD_TEST_ACCESS"] == "free"
        routeButton("Nearby")
        let own = element("Nearby name")
        XCTAssertTrue(own.waitForExistence(timeout: 10))
        let mac = try await read("mac")
        if guest {
            XCTAssertTrue(element("Waiting for invitation").exists)
            XCTAssertFalse(app.buttons["Invite \(mac)"].exists)
        } else {
            XCTAssertTrue(app.buttons["Invite \(mac)"].waitForExistence(timeout: 15))
        }
        snapshot("Players")
        let name = own.displayedText
        XCTAssertFalse(name.isEmpty)
        try publish("invite-me", name)
        let decline = app.buttons["Decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accept & verify"].exists)
        XCTAssertEqual(element("Invitation game").displayedText, fleet ? "Fleet Duel" : "Reversi")
        try publish("declining", "yes")
        decline.choose()
        let second = try await read("mac-again")
        XCTAssertNotEqual(mac, second)
        if guest {
            // Swap the paid and guest roles after declining the first invitation.
            app.terminate()
            app.launchEnvironment["AEROBOARD_TEST_ACCESS"] = "full"
            app.launch()
            routeButton("Fleet Duel")
            routeButton("Nearby")
        }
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
                    resumeFromHome()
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
            checkDetails(digest)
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
            resumeFromHome()
            XCTAssertTrue(app.buttons["Stop searching"].waitForExistence(timeout: 10))
            XCTAssertFalse(element("Fleet status").label.contains("Victory"))
            routeButton("Back")
            showOtherSaves()
            snapshot("Fleet saves")
            let victory = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Victory'")).firstMatch
            XCTAssertTrue(victory.waitForExistence(timeout: 6))
            victory.choose()
            XCTAssertTrue(app.buttons["Reconnect"].waitForExistence(timeout: 8))
            XCTAssertTrue(element("Fleet status").label.contains("Victory"))
            return
        }
        #if os(iOS)
            let c4 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'C4,'")).firstMatch
            XCTAssertTrue(c4.waitForExistence(timeout: 8))
            c4.tap()
            // The opening position also has legal moves. Wait for the peer's
            // reply before taking the baseline for all three interruptions.
            let reply = app.staticTexts.matching(NSPredicate(format: "label == 'Move 2'")).firstMatch
            XCTAssertTrue(reply.waitForExistence(timeout: 12))
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
            let receipt = positionCode()
            snapshot("Shared")
            let available = Set(legal.allElementsBoundByIndex.map(\.identifier))
            XCTAssertEqual(available, ["C2", "D3", "E6", "F5"])
            XCUIDevice.shared.press(.home)
            // Wait until our opponent has actually observed the lost stream.
            // iOS can pass through runningBackground between XCTest polls.
            _ = try await read("away-1")
            try publish("resuming-1", "yes")
            app.activate()
            XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 20))
            _ = try await read("restored-1")
            XCTAssertEqual(positionCode(), receipt)
            XCTAssertEqual(Set(legal.allElementsBoundByIndex.map(\.identifier)), available)
            for interruption in 2...3 {
                app.terminate()
                _ = try await read("away-\(interruption)")
                app.launch()
                let resume = app.buttons["Resume"]
                XCTAssertTrue(resume.waitForExistence(timeout: 8))
                try publish("resuming-\(interruption)", "yes")
                resume.tap()
                XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 25))
                _ = try await read("restored-\(interruption)")
                XCTAssertEqual(positionCode(), receipt)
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
            XCTAssertTrue(
                app.buttons.matching(NSPredicate(format: "label CONTAINS 'Local copy'")).firstMatch.waitForExistence(
                    timeout: 6))
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Nearby'")).count, 1)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Local copy'")).count, 1)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Final'")).firstMatch.exists)
            snapshot("Separate saves")
            routeButton("Back")
            showOtherSaves()
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Final'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["Reconnect"].waitForExistence(timeout: 5))
            XCTAssertTrue(element("Game status").label.contains(final))
            XCTAssertEqual(legal.count, 0)
            snapshot("Archived result")
        #endif
    }
}

extension UITests {
    private func resumeFromHome() {
        let button = app.buttons["Resume"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        #if os(macOS)
            // XCTest can calculate an infinite automatic hit point after
            // resizing the scroll area. Verify the actual row and pointer.
            XCTAssertTrue(gameWindow.frame.contains(button.frame))
            hit("Resume", x: 0.5, y: 0.5)
        #else
            button.tap()
        #endif
    }

    private func showOtherSaves() {
        let options = element("Options")
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.choose()
        let manage = element("Manage saved games")
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.choose()
        let more = app.buttons["Other saves"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.choose()
    }

    private func positionCode() -> String {
        XCTAssertFalse(element("Position code").exists)
        routeButton("Game details")
        let code = element("Position code")
        XCTAssertTrue(code.waitForExistence(timeout: 6))
        let message = code.displayedText
        routeButton("Close details")
        XCTAssertTrue(code.waitForNonExistence(timeout: 5))
        return message
    }

    private func checkDetails(_ digest: String) {
        XCTAssertTrue(positionCode().contains(digest))
    }
    private func routeButton(_ id: String, timeout: TimeInterval = 8) {
        let button = app.buttons[id].firstMatch
        if !button.exists && !button.waitForExistence(timeout: timeout) {
            snapshot("Route stop")
            XCTFail("Expected button \(id)")
            return
        }
        button.choose()
    }

    private func resizeAirline(_ wide: Bool) {
        useWideLayout(wide)
        // On iPad the window bounds can change while the old map is still
        // rotating. Check the actual layout before recording the new screen.
        let airport = app.buttons["Airport DPS"]
        let lock = app.buttons["Send plane"]
        XCTAssertTrue(airport.waitForExistence(timeout: 6))
        XCTAssertTrue(lock.waitForExistence(timeout: 6))
        XCTAssertTrue(gameWindow.frame.contains(airport.frame))
        XCTAssertTrue(gameWindow.frame.contains(lock.frame))
        if wide {
            XCTAssertLessThan(airport.frame.maxX, lock.frame.minX)
        } else {
            XCTAssertLessThan(airport.frame.maxY, lock.frame.minY)
        }
    }

    func testRouteLocal() {
        defer {
            app.terminate()
            #if os(iOS)
                if isPad { XCUIDevice.shared.orientation = .portrait }
            #endif
        }
        useWideLayout(false)
        routeButton("AeroRoute")
        XCTAssertTrue(app.buttons["AeroRoute rules"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Play AI"].exists)
        snapshot("Route home")
        routeButton("Same device")
        routeButton("3 players")
        XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 6))
        snapshot("Route opening")
        let markets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'Market '"))
        let airports = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'Airport '"))
        XCTAssertEqual(markets.count, 16)
        XCTAssertEqual(airports.count, 12)
        for id in [
            "Airport PEK", "Airport DPS", "Send plane", "Pass round", "Route round", "Your airline", "Route estimate",
            "Route endings",
        ] {
            XCTAssertTrue(gameWindow.frame.contains(element(id).frame), "\(id) outside window")
        }
        XCTAssertFalse(app.buttons["Buy plane"].exists)
        XCTAssertFalse(app.buttons["Manage airline"].exists)
        XCTAssertTrue(element("Your airline").displayedText.contains("You · P1"))
        XCTAssertTrue(element("Waiting passengers").displayedText.contains("91"))
        let estimate = element("Route estimate")
        XCTAssertTrue(estimate.displayedText.contains("3 seats"))
        XCTAssertTrue(estimate.displayedText.contains("$2 per ticket"))
        XCTAssertTrue(estimate.displayedText.contains("Bangkok $3"))
        XCTAssertTrue(estimate.displayedText.contains("+$3"))
        routeButton("Market SHA–TYO")
        XCTAssertTrue(estimate.displayedText.contains("Shanghai $5 + Tokyo $6"))
        XCTAssertTrue(estimate.displayedText.contains("−$5"))
        snapshot("Route airport costs")
        if supportsWideLayout {
            resizeAirline(true)
            XCTAssertTrue(element("Chosen route").displayedText.contains("Tokyo"))
            snapshot("Route wide")
        }
        routeButton("Airport HKG")
        XCTAssertTrue(app.buttons["Select BKK–HKG"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Select PEK–ICN"].exists)
        snapshot("Route airport")
        routeButton("Select BKK–HKG")
        XCTAssertTrue(element("Chosen route").displayedText.contains("Bangkok"))
        routeButton("How to play")
        XCTAssertTrue(app.staticTexts["First flight"].waitForExistence(timeout: 5))
        snapshot("Route guide")
        routeButton("Done")
        #if os(macOS)
            app.typeKey(.return, modifierFlags: .command)
        #else
            routeButton("Send plane")
        #endif
        XCTAssertTrue(app.buttons["Start turn"].waitForExistence(timeout: 6))
        XCTAssertFalse(estimate.exists)
        snapshot("Route handoff")
        routeButton("Back")
        resumeFromHome()
        XCTAssertTrue(element("Pass player").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Pass player").displayedText.contains("2"))
        routeButton("Start turn")
        XCTAssertTrue(element("Your airline").displayedText.contains("You · P2"))
        XCTAssertTrue(element("Waiting passengers").displayedText.contains("91"))
        routeButton("Market BKK–KUL")
        routeButton("Send plane")
        routeButton("Start turn")
        XCTAssertTrue(element("Your airline").displayedText.contains("You · P3"))
        routeButton("Pass round")
        XCTAssertTrue(element("Round P1").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Round P1").displayedText.contains("+$3"))
        snapshot("Round one reveal")
        routeButton("Start turn")
        XCTAssertTrue(element("Route round").displayedText.contains("Round 2"))
        XCTAssertTrue(element("Waiting passengers").displayedText.contains("85"))
        XCTAssertTrue(element("Chosen route").displayedText.contains("Bangkok"))
        XCTAssertTrue(element("Route passengers").displayedText.contains("3/6"))
        routeButton("Standings")
        XCTAssertTrue(element("Score P3").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Score P1").displayedText.contains("BKK–HKG"))
        XCTAssertTrue(element("Score P3").displayedText.contains("Pass"))
        snapshot("Route ledger")
        routeButton("Done")
        if supportsWideLayout { resizeAirline(false) }
        XCTAssertTrue(estimate.displayedText.contains("+$6"))
        routeButton("Send plane")
        for _ in 0..<2 {
            routeButton("Start turn")
            routeButton("Pass round")
        }
        routeButton("Start turn")
        routeButton("Market BKK–HKG")
        XCTAssertFalse(app.buttons["Send plane"].isEnabled)
        XCTAssertTrue(element("Route unavailable").displayedText.contains("already fly"))
        routeButton("Pass round")
        routeButton("Start turn")
        routeButton("Market BKK–HKG")
        XCTAssertTrue(estimate.displayedText.contains("+$4"))
        XCTAssertTrue(estimate.displayedText.contains("P1 −$4"))
        snapshot("Route competition")
        routeButton("Send plane")
        routeButton("Start turn")
        routeButton("Market BKK–HKG")
        XCTAssertFalse(app.buttons["Send plane"].isEnabled)
        XCTAssertTrue(element("Route unavailable").displayedText.contains("BKK"))
        snapshot("Route missing airport")
        routeButton("Pass round")
        XCTAssertTrue(element("Fare split BKK–HKG").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Fare split BKK–HKG").displayedText.contains("$12"))
        XCTAssertTrue(element("Round P1").displayedText.contains("−$4"))
        snapshot("Competition reveal")
        for _ in 0..<3 {
            routeButton("Start turn")
            routeButton("Pass round")
        }
        XCTAssertTrue(element("Route result").waitForExistence(timeout: 6))
        XCTAssertTrue(element("Route result").displayedText.contains("Shared victory"))
        XCTAssertTrue(element("Route ending").displayedText.contains("Everyone passed"))
        XCTAssertTrue(element("Route ending").displayedText.contains("82"))
        snapshot("Route passed result")
        routeButton("Rematch")
        XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("Waiting passengers").displayedText.contains("91"))
        routeButton("All routes")
        routeButton("Select PEK–ICN")
        XCTAssertTrue(estimate.displayedText.contains("Beijing $5 + Seoul $4"))
        routeButton("Back")
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        #if os(macOS)
            assertOfflineProcess()
        #endif
    }
}

extension UITests {
    private func routeGroup(
        _ publish: (String, String) throws -> Void, _ read: (String) async throws -> String
    ) async throws {
        useWideLayout(true)
        routeButton("AeroRoute")
        snapshot("Airline cover")
        routeButton("Nearby")
        let own = element("Nearby name")
        XCTAssertTrue(own.waitForExistence(timeout: 10))
        let original = own.displayedText
        for game in ["Reversi", "Fleet Duel", "AeroRoute"] {
            routeButton(game)
            XCTAssertTrue(app.buttons[game].isSelected)
            XCTAssertEqual(own.displayedText, original)
        }
        snapshot("Inviting to AeroRoute")
        for i in 0..<3 {
            let guest = try await read("airline-\(i)")
            let invite = app.buttons["Invite \(guest)"]
            XCTAssertTrue(invite.waitForExistence(timeout: 16))
            let name = element("Nearby name").displayedText
            try publish("inviter-\(i)", name)
            _ = try await read("found-\(i)")
            invite.choose()
            let code = element("Pairing code")
            XCTAssertTrue(code.waitForExistence(timeout: 10))
            let other = try await read("route-mac-\(i)")
            XCTAssertEqual(code.displayedText, other)
            try publish("route-ui-\(i)", code.displayedText)
            routeButton("Codes match")
            XCTAssertTrue(app.buttons["Start with \(i + 2) players"].waitForExistence(timeout: 10))
        }
        snapshot("Flight group")
        routeButton("Start with 4 players")
        let itinerary = [
            "", "SIN–KUL", "SIN–MNL", "CGK–DPS", "TPE–HKG", "SHA–HKG", "SHA–TYO", "PEK–SHA", "PEK–ICN",
        ]
        for (round, line) in itinerary.enumerated() {
            if round == 2 {
                _ = try await read("paused")
                XCTAssertTrue(app.staticTexts["Reconnecting…"].waitForExistence(timeout: 8))
                XCTAssertFalse(app.buttons["Pass round"].exists)
                snapshot("Flight reconnect")
                try publish("resume", "yes")
            }
            _ = try await read("round-\(round)")
            XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 15))
            XCTAssertTrue(element("Route round").displayedText.contains("Round \(round + 1)"))
            if round == 0 {
                snapshot("Flight opening")
                XCTAssertTrue(element("Your airline").displayedText.contains("You · P1"))
                routeButton("Pass round")
                XCTAssertTrue(element("Locked plan").waitForExistence(timeout: 8))
                XCTAssertTrue(element("Locked plan").displayedText.contains("You passed"))
                XCTAssertFalse(element("Route estimate").exists)
                XCTAssertTrue(element("Route decision").displayedText.contains("everyone passes"))
                snapshot("Flight locked")
                _ = try await read("sealed")
                app.terminate()
                _ = try await read("away")
                app.launch()
                resumeFromHome()
                _ = try await read("rejoined")
                XCTAssertTrue(element("Locked plan").waitForExistence(timeout: 8))
                XCTAssertTrue(element("Your airline").displayedText.contains("You · P1"))
                XCTAssertFalse(app.buttons["Pass round"].exists)
                XCTAssertTrue(element("Locked plan").displayedText.contains("You passed"))
                XCTAssertFalse(element("Route estimate").exists)
                snapshot("Flight restored")
                try publish("locked", "yes")
            } else {
                if round == 3, supportsWideLayout {
                    resizeAirline(false)
                    snapshot("Flight narrow")
                }
                if round == 5, supportsWideLayout { resizeAirline(true) }
                routeButton("Market \(line)")
                XCTAssertTrue(app.buttons["Send plane"].isEnabled)
                if round == 8 { snapshot("Flight network") }
                routeButton("Send plane")
            }
        }
        XCTAssertTrue(element("Route result").waitForExistence(timeout: 15))
        snapshot("Flight result")
        // The first seat finishes fourth in this fixture. Keep both numbers visible.
        let result = element("Your result")
        XCTAssertTrue(gameWindow.frame.contains(result.frame))
        XCTAssertTrue(result.displayedText.contains("You · P1"))
        XCTAssertTrue(element("Route ending").displayedText.contains("All passengers seated"))
        XCTAssertTrue(result.displayedText.contains("4th place"))
        for seat in 1...4 {
            let id = (supportsWideLayout ? "Score P" : "Rank P") + String(seat)
            XCTAssertTrue(gameWindow.frame.contains(element(id).frame), "\(id) outside final standings")
        }
        try publish("complete", "yes")
        let digest = try await read("digest")
        XCTAssertTrue(gameWindow.frame.contains(app.buttons["Rematch"].frame))
        checkDetails(digest)
        routeButton("Rematch")
        XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 15))
        XCTAssertTrue(element("Chosen route").displayedText.contains("Hong Kong"))
        XCTAssertTrue(element("Your airline").displayedText.contains("You · P1"))
        XCTAssertTrue(element("Waiting passengers").displayedText.contains("91"))
        snapshot("Flight rematch")
        routeButton("Back")
        try publish("leave", "yes")
        #if os(iOS)
            app.terminate()
            app.launchEnvironment["AEROBOARD_TEST_ACCESS"] = "free"
            app.launch()
        #else
            routeButton("Reversi")
        #endif
        try await joinFromReversi(players: 3, publish, read)
    }

    private func joinFromReversi(
        players: Int, _ publish: (String, String) throws -> Void, _ read: (String) async throws -> String
    ) async throws {
        XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 8))
        snapshot("Reversi entry")
        routeButton("Nearby")
        let leader = try await read("leader")
        XCTAssertTrue(element("Nearby name").waitForExistence(timeout: 10))
        #if os(iOS)
            XCTAssertTrue(app.staticTexts["Invite to Reversi"].exists)
        #endif
        if players == 2 {
            XCTAssertTrue(app.buttons["Invite \(leader)"].waitForExistence(timeout: 15))
        } else {
            // An inviter with a group can add us but cannot join our table.
            XCTAssertFalse(app.buttons["Invite \(leader)"].exists)
        }
        snapshot("Shared Nearby lobby")
        try publish("guest", element("Nearby name").displayedText)
        let code = try await read("invitation")
        let received = element("Pairing code")
        XCTAssertTrue(received.waitForExistence(timeout: 8))
        XCTAssertEqual(element("Invitation game").displayedText, "AeroRoute")
        XCTAssertTrue(app.staticTexts[leader].exists)
        XCTAssertTrue(app.buttons["Decline"].exists)
        XCTAssertFalse(element("Route roster").exists)
        XCTAssertFalse(app.buttons["Unlock both games"].exists)
        XCTAssertEqual(code, received.displayedText)
        XCTAssertEqual(code.filter { $0.isHexDigit }.count, 12)
        snapshot("AeroRoute invitation")
        try publish("accept", received.displayedText)
        routeButton("Accept & verify")
        XCTAssertTrue(app.staticTexts["Waiting for the group to start…"].waitForExistence(timeout: 8))
        XCTAssertTrue(element("Route roster").displayedText.contains("\(players) of 4"))
        XCTAssertFalse(app.buttons["Start with \(players) players"].exists)
        snapshot("Flight guest")
        try publish("seated", "yes")
        XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 15))
        XCTAssertTrue(element("Chosen route").displayedText.contains("Hong Kong"))
        XCTAssertTrue(element("Your airline").displayedText.contains("You · P\(players)"))
        routeButton("Send plane")
        _ = try await read("guest-settled")
        XCTAssertTrue(app.buttons["Send plane"].waitForExistence(timeout: 12))
        XCTAssertTrue(element("Route round").displayedText.contains("Round 2"))
        XCTAssertFalse(app.buttons["Unlock both games"].exists)
        snapshot("Flight guest map")
        try publish("guest-finished", "yes")
        _ = try await read("closed")
    }
}
