import XCTest

final class ArchiveWalkthrough: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func launch() throws -> XCUIApplication {
        let port = try XCTUnwrap(ProcessInfo.processInfo.environment["COMPANION_FIXTURE_PORT"],
                                 "Run python3 tools/check_demo.py to start and stop the sample source.")
        let app = XCUIApplication()
        app.launchArguments = ["-sample-port", port]
        app.launch()
        return app
    }

    func testSaveFromSource() throws {
        let app = try launch()
        let save = app.buttons["Save recording"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        save.tap()
        XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Which bench needs watering?"].exists)
        XCTAssertTrue(app.staticTexts["The seedlings on bench three."].exists)
        app.terminate()
    }

    func testPlayAfterOfflineRelaunch() throws {
        let app = try launch()
        let offline = NSPredicate(format: "label == %@", "Source offline")
        let status = app.descendants(matching: .any)["sourceStatus"].firstMatch
        expectation(for: offline, evaluatedWith: status)
        waitForExpectations(timeout: 12)
        XCTAssertTrue(app.staticTexts["Greenhouse rounds"].exists)
        XCTAssertTrue(app.staticTexts["Which bench needs watering?"].exists)
        XCTAssertTrue(app.staticTexts["The seedlings on bench three."].exists)
        let play = app.buttons["Play recording"]
        XCTAssertTrue(play.isEnabled)
        play.tap()
        let state = app.staticTexts["playbackState"]
        expectation(for: NSPredicate(format: "label == %@", "Playing from archive"), evaluatedWith: state)
        waitForExpectations(timeout: 4)
        expectation(for: NSPredicate(format: "label == %@", "Playback complete"), evaluatedWith: state)
        waitForExpectations(timeout: 12)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Offline archive after playback"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
