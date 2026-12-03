import XCTest

final class MochyUITests: XCTestCase {
    @MainActor
    func testLaunchAndCreatePlaylist() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 20))
        _ = app.buttons.matching(NSPredicate(format: "label IN %@", ["View", "Play"])).firstMatch.waitForExistence(timeout: 15)
        capture("Mochy Home", app)

        app.buttons["tab-search"].tap()
        XCTAssertTrue(app.staticTexts["Search"].exists)
        XCTAssertTrue(app.textFields["catalog-search"].exists)
        XCTAssertFalse(app.buttons["Source"].exists)
        _ = app.buttons["Chill"].waitForExistence(timeout: 10)
        capture("Mochy Search", app)
        let field = app.textFields["catalog-search"]
        field.tap()
        field.typeText("Rick Astley\n")
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 15))
        field.tap()
        XCTAssertTrue(app.staticTexts["Search history"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Remove Rick Astley from history"].exists)

        app.buttons["tab-library"].tap()
        XCTAssertTrue(app.staticTexts["Library"].exists)
        XCTAssertTrue(app.textFields["library-search"].exists)
        capture("Mochy Library", app)
        if !app.buttons["New playlist"].exists { app.buttons["library-import"].tap() }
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
        XCTAssertTrue(app.staticTexts[playlistName].waitForExistence(timeout: 10))
        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.staticTexts["Version & about app"].waitForExistence(timeout: 10))
        capture("Mochy Profile", app)
        app.buttons["Open profile"].tap()
        XCTAssertTrue(app.buttons["Back to Mochy"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Edit profile"].exists)
        app.buttons["Back to Mochy"].tap()
        XCTAssertTrue(app.staticTexts["Version & about app"].waitForExistence(timeout: 8))

        openCustomisation(app)
        findCustomisation("playlist styles", in: app)
        let minimal = app.buttons["playlist-style-minimal"]
        XCTAssertTrue(minimal.waitForExistence(timeout: 10))
        if !minimal.isHittable { app.buttons["playlist-style-classic"].swipeLeft() }
        minimal.tap()
        app.buttons["tab-library"].tap()
        let header = app.descendants(matching: .any)["playlist-header-minimal"].firstMatch
        if !header.waitForExistence(timeout: 4) { app.staticTexts[playlistName].tap() }
        XCTAssertTrue(header.waitForExistence(timeout: 10))

        openCustomisation(app)
        findCustomisation("playlist styles", in: app)
        let flow = app.buttons["playlist-style-flow"]
        if !flow.isHittable { app.buttons["playlist-style-classic"].swipeRight() }
        flow.tap()
    }

    @MainActor
    func testAnimationSettingsPersistAndDisableSpeedControl() {
        let app = XCUIApplication()
        app.launch()
        openCustomisation(app)
        findCustomisation("animation speed", in: app)

        let toggle = app.switches["app-animation-toggle"]
        let slider = app.descendants(matching: .any)["app-animation-speed"].firstMatch
        let value = app.staticTexts["app-animation-value"]
        let rate = app.staticTexts["app-animation-rate-value"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if toggle.value as? String == "0" { toggle.tap() }
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        let slow = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.5))
        let fast = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.975, dy: 0.5))
        slow.tap()
        XCTAssertEqual(rate.label, "0.5x")
        slow.press(forDuration: 0.1, thenDragTo: fast)
        XCTAssertEqual(rate.label, "2x")
        XCTAssertEqual(value.label, "2x")
        capture("Mochy Animation Settings", app)

        toggle.tap()
        XCTAssertEqual(value.label, "Off")
        slow.tap()
        XCTAssertEqual(rate.label, "2x")

        app.terminate()
        app.launch()
        openCustomisation(app)
        findCustomisation("animation speed", in: app)
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        XCTAssertEqual(value.label, "Off")
        XCTAssertEqual(rate.label, "2x")
        slow.tap()
        XCTAssertEqual(rate.label, "2x")

        toggle.tap()
        slider.coordinate(withNormalizedOffset: CGVector(dx: 1.0 / 3.0, dy: 0.5)).tap()
        XCTAssertEqual(value.label, "1x")
    }

    @MainActor
    private func openCustomisation(_ app: XCUIApplication) {
        let profile = app.buttons["tab-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 20))
        profile.tap()
        if app.textFields["customisation-search"].exists { return }
        let settings = app.buttons["profile-settings"]
        if !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let customisation = app.buttons["settings-customisation"]
        XCTAssertTrue(customisation.waitForExistence(timeout: 10))
        customisation.tap()
    }

    @MainActor
    private func findCustomisation(_ query: String, in app: XCUIApplication) {
        let search = app.textFields["customisation-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        if app.buttons["Clear search"].exists { app.buttons["Clear search"].tap() }
        search.tap()
        search.typeText(query + "\n")
    }

    @MainActor
    func testCoverRoundingAndLyricsCustomisations() {
        let app = XCUIApplication()
        app.launch()
        openCustomisation(app)
        findCustomisation("cover rounding", in: app)
        let value = app.staticTexts["cover-rounding-value"]
        let slider = app.descendants(matching: .any)["cover-rounding-slider"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertNotEqual(value.label, "25px")
        app.buttons["Reset cover rounding"].tap()
        XCTAssertEqual(value.label, "25px")
        capture("Mochy Cover Rounding", app)

        findCustomisation("lyrics animation", in: app)
        let wave = app.buttons["lyrics-style-Style 2"]
        XCTAssertTrue(wave.waitForExistence(timeout: 10))
        wave.tap()
        XCTAssertTrue(wave.isSelected)
        capture("Mochy Lyrics Customisation", app)
        app.buttons["lyrics-style-Style 1"].tap()

        findCustomisation("home styles", in: app)
        app.buttons["home-style-Listen now"].tap()
        app.buttons["tab-home"].tap()
        XCTAssertTrue(app.staticTexts["Start listening"].waitForExistence(timeout: 10))
        openCustomisation(app)
        findCustomisation("home styles", in: app)
        app.buttons["home-style-Mochyy"].tap()
    }

    @MainActor
    func testFlagshipPlayerFromTrackLink() {
        let app = XCUIApplication()
        app.launch()
        let library = app.buttons["tab-library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        app.buttons["library-import"].tap()
        app.buttons["Open a track link"].tap()
        let dialog = app.alerts["Open a track link"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))
        let field = dialog.textFields.firstMatch
        field.tap()
        field.typeText("https://youtu.be/dQw4w9WgXcQ")
        dialog.buttons["Open"].tap()
        let mini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Now playing")).firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 15))
        mini.tap()
        XCTAssertTrue(app.buttons["close-player"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Previous track"].exists)
        XCTAssertTrue(app.buttons["Next track"].exists)
        let duration = app.staticTexts["playback-duration"]
        let enough = expectation(for: NSPredicate(format: "exists == true AND label MATCHES %@", "3:[234][0-9]"),
                                 evaluatedWith: duration)
        wait(for: [enough], timeout: 20)
        XCTAssertNotEqual(duration.label, "7:06")
        capture("Mochy Flagship", app)
        app.buttons["Lyrics page"].tap()
        XCTAssertTrue(app.buttons["Lyrics options"].waitForExistence(timeout: 15))
        _ = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["LRCLIB", "SimpMusic", "Better Lyrics", "LyricsPlus", "YouTube Music"]))
            .matching(NSPredicate(format: "identifier != %@", "lyrics-track-title")).firstMatch
            .waitForExistence(timeout: 13)
        capture("Mochy Lyrics", app)
        app.buttons["close-player"].tap()
        XCTAssertTrue(app.buttons["Previous track"].waitForExistence(timeout: 10))
        let current = app.staticTexts["flagship-track-title"]
        let initialTitle = current.label
        let seek = app.descendants(matching: .any)["playback-seek"].firstMatch
        XCTAssertTrue(seek.waitForExistence(timeout: 10))
        seek.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: 0.5)).tap()
        let advanced = expectation(for: NSPredicate(format: "exists == true AND label != %@", initialTitle),
                                    evaluatedWith: current)
        wait(for: [advanced], timeout: 30)
        app.buttons["close-player"].tap()
    }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
