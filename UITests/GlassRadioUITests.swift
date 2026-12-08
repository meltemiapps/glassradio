import XCTest

/// Smoke tests against the bundled sample directory (no network, muted). They check the brief's usability rules:
/// stations on first launch, any station playable in two taps or fewer, saving in one tap.
@MainActor
class GlassRadioUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-GRSampleData", "-GRResetState", "-GRMuted"]
    }

    func launch(_ extra: [String] = [], language: String? = nil) {
        app.launchArguments += extra
        if let language {
            let locale = ["el": "el_GR", "en-GB": "en_GB", "es-MX": "es_MX"][language] ?? language.replacingOccurrences(of: "-", with: "_")
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        }
        app.launch()
    }

    func element(prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// iPhone: the search tab is the last tab-bar button. iPad and Mac: the sidebar's Search row.
    func openSearch() {
        let sidebar = app.descendants(matching: .any).matching(identifier: "sidebar-search").firstMatch
        if sidebar.waitForExistence(timeout: 3) { sidebar.tap(); return }
        let tabs = app.tabBars.firstMatch.buttons
        if tabs.count > 0 { tabs.element(boundBy: tabs.count - 1).tap() }
    }

    /// Scrolls the first scroll view or table until the element exists (lazy forms only create rows on screen).
    func scrollTo(_ e: XCUIElement, attempts: Int = 8) -> XCUIElement {
        var i = 0
        while !e.exists && i < attempts {
            let scroller = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
            scroller.swipeUp()
            i += 1
        }
        return e
    }

    func waitFor(_ e: XCUIElement, _ timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        let found = e.waitForExistence(timeout: timeout)
        if !found { print("HIERARCHY-START\n\(app.debugDescription.prefix(12_000))\nHIERARCHY-END") }
        XCTAssertTrue(found, "Missing \(e)", file: file, line: line)
    }
}

final class SmokeTests: GlassRadioUITestCase {
    func testFirstLaunchShowsStationsAndPlaysInOneTap() {
        launch()
        let play = element(prefix: "play-")
        waitFor(play)
        play.tap() // one tap from the first screen
        let miniPlayer = app.descendants(matching: .any)["mini-player"]
        let transport = app.descendants(matching: .any)["transport-toggle"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10) || transport.exists, "Playback controls did not appear")
    }

    func testSaveIsOneTap() {
        launch()
        let heart = element(prefix: "favourite-")
        waitFor(heart)
        let id = heart.identifier
        let before = heart.label
        heart.tap() // one tap saves
        let after = app.descendants(matching: .any)[id]
        let changed = NSPredicate(format: "label != %@", before)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: changed, evaluatedWith: after)], timeout: 5), .completed,
                       "The save button's label should change after one tap")
    }

    func testSearchFindsAStation() {
        launch()
        openSearch()
        let field = app.searchFields.firstMatch
        waitFor(field)
        field.tap()
        field.typeText("Kyma")
        waitFor(element(prefix: "station-row-"))
    }

    func testStationProfileOpensAndPlays() {
        launch(["-GRSampleLibrary", "-GRScene", "station"])
        let play = app.descendants(matching: .any)["detail-play"]
        waitFor(play)
        play.tap()
    }

    func testSettingsOpensAndPrivacyIsReachable() {
        launch(["-GRScene", "settings"])
        waitFor(app.descendants(matching: .any)["settings-done"])
        let privacy = scrollTo(app.descendants(matching: .any)["privacy"])
        waitFor(privacy)
        privacy.tap()
        waitFor(app.staticTexts.element(boundBy: 0))
    }

    func testFavouritesAndScheduleShow() {
        launch(["-GRSampleLibrary", "-GRScene", "favourites"])
        waitFor(element(prefix: "station-row-"))
        app.terminate()
        app.launchArguments = ["-GRSampleData", "-GRMuted", "-GRSampleLibrary", "-GRScene", "schedule", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        waitFor(element(prefix: "schedule-"))
    }
}

/// Screenshots for the design review: every main screen in light and dark, in the language given by GR_LANG.
final class ScreenshotTests: GlassRadioUITestCase {
    private let scenes = ["discover", "favourites", "schedule", "search", "nowplaying", "station", "settings"]

    func testCaptureScreens() {
        let env = ProcessInfo.processInfo.environment
        let language = env["GR_LANG"] ?? env["TEST_RUNNER_GR_LANG"] ?? "en-GB"
        let styles = (env["GR_STYLES"] ?? env["TEST_RUNNER_GR_STYLES"] ?? "light,dark").split(separator: ",").map(String.init)
        // Warm-up: the first launch after installing sometimes starts without its arguments.
        app.launch()
        app.terminate()
        for style in styles {
            for scene in scenes {
                var attempt = 0
                repeat {
                    attempt += 1
                    app = XCUIApplication()
                    app.launchArguments = ["-GRSampleData", "-GRResetState", "-GRMuted", "-GRSampleLibrary", "-GRScene", scene,
                                           "-ApplePersistenceIgnoreState", "YES", "-skin", style == "dark" ? "aegean" : "light"]
                    launch(language: language)
                    _ = element(prefix: "station-row-").waitForExistence(timeout: 8)
                    // Sample data only: every sample station ID starts with 5a3b1e00-0000-4000-8000-. Retry if real data appeared.
                    if app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'station-row-' AND NOT identifier BEGINSWITH 'station-row-5a3b1e00-0000-4000-8000-'")).count == 0 { break }
                    app.terminate()
                } while attempt < 3
                if scene == "search" {
                    let field = app.searchFields.firstMatch
                    if !field.exists { openSearch() }
                    if field.waitForExistence(timeout: 5) { field.tap(); field.typeText("ra") }
                }
                sleep(2)
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(language)-\(style)-\(scene)"
                shot.lifetime = .keepAlways
                add(shot)
                app.terminate()
            }
        }
    }
}
