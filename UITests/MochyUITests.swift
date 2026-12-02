import XCTest

final class MochyUITests: XCTestCase {
    @MainActor
    func testLaunchAndCreatePlaylist() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["For you"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Explore"].exists)
        _ = app.staticTexts["Loading music…"].waitForNonExistence(timeout: 15)
        capture("Mochy Home", app)

        app.buttons["tab-search"].tap()
        XCTAssertTrue(app.navigationBars["Search"].exists)
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["Source"].exists)
        _ = app.buttons["Chill"].waitForExistence(timeout: 10)
        capture("Mochy Search", app)

        app.buttons["tab-library"].tap()
        XCTAssertTrue(app.navigationBars["Library"].exists)
        app.buttons["New playlist"].tap()

        let prompt = app.alerts["New playlist"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        let name = prompt.textFields.firstMatch
        name.tap()
        let playlistName = "Test " + String(UUID().uuidString.prefix(8))
        name.typeText(playlistName)
        prompt.buttons["Create"].tap()
        XCTAssertTrue(app.staticTexts[playlistName].waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        app.buttons["tab-library"].tap()
        XCTAssertTrue(app.staticTexts[playlistName].waitForExistence(timeout: 10))
        app.staticTexts[playlistName].tap()
        XCTAssertTrue(app.navigationBars[playlistName].waitForExistence(timeout: 10))
    }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
