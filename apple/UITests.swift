// Native XCTest harness only. The installed app, including its UI, is Rust.
import XCTest

@MainActor
final class UITests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "org.minifish.aeroboard")

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["AEROBOARD_SAVES"] = "Library/Caches/test-\(UUID().uuidString)"
        app.launch()
        XCTAssertTrue(app.buttons["Play AI"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Resume"].exists)
    }

    private func snapshot(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private var legal: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'legal move'"))
    }

    func testOfflineGame() throws {
        snapshot("Home")
        app.buttons["Play AI"].tap()
        XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(legal.count, 4)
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
        snapshot("Final")
        rematch.tap()
        XCTAssertTrue(legal.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(legal.count, 3)
        snapshot("Rematch")
    }
}
