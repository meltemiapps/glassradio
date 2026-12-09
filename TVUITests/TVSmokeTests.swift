import XCTest

/// Drives the Apple TV app with the Siri Remote, against the offline sample directory.
@MainActor
final class TVSmokeTests: XCTestCase {
    private var app: XCUIApplication!
    private var remote: XCUIRemote { XCUIRemote.shared }

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-GRSampleData", "-GRSampleLibrary", "-GRMuted", "-GRResetState"]
        app.launch()
    }

    /// Down from the tab bar lands on the first favourite; Select plays it and the playing card appears.
    func testSelectPlaysStationAndShowsNowPlaying() {
        XCTAssertTrue(app.buttons["Discover"].waitForExistence(timeout: 10))
        remote.press(.down)
        let focused = app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
        XCTAssertTrue(focused.waitForExistence(timeout: 5))
        XCTAssertTrue(focused.identifier.hasPrefix("tile-"), "Focus should be on a station tile, was \(focused.identifier)")
        remote.press(.select)
        // The hero card with controls appears on Discover.
        XCTAssertTrue(app.buttons["hero-play"].waitForExistence(timeout: 10), "Selecting a tile should start playback")
        // Remote Play/Pause pauses.
        remote.press(.playPause)
        let paused = app.buttons["hero-play"]
        XCTAssertTrue(paused.waitForExistence(timeout: 5))
        XCTAssertEqual(paused.label, "Play")
        // The Now Playing button opens the full-screen player.
        remote.press(.up)
        remote.press(.right)
        remote.press(.select)
        XCTAssertTrue(app.buttons["nowplaying-play"].waitForExistence(timeout: 5), "Now Playing should open")
    }

    /// Moving right walks along the shelf, and the station page opens from the long-press menu.
    func testLongPressOpensStationProfile() {
        XCTAssertTrue(app.buttons["Discover"].waitForExistence(timeout: 10))
        remote.press(.down)
        remote.press(.right)
        sleep(1)
        remote.press(.select, forDuration: 2.5)
        sleep(1)
        // tvOS menu items are exposed as plain elements, not buttons.
        let profile = app.descendants(matching: .any)["Station profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5), "Long press should show the station menu")
        // Menu items: Play, Save/Remove, Station profile. Move to the last one and select.
        remote.press(.down); remote.press(.down)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["station-name"].waitForExistence(timeout: 5) || app.buttons["station-play"].waitForExistence(timeout: 5))
    }

    /// Browse lists countries and opens one.
    func testBrowseCountry() {
        XCTAssertTrue(app.buttons["Browse"].waitForExistence(timeout: 10))
        remote.press(.right)
        XCTAssertTrue(app.buttons["segment-countries"].waitForExistence(timeout: 5))
        remote.press(.down); remote.press(.down)
        remote.press(.select)
        XCTAssertTrue(app.buttons["segment-popular"].waitForExistence(timeout: 10), "A country's station list should open")
    }
}
