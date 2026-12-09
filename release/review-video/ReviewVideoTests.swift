import XCTest

/// Drives Glass Radio through the App Review demo while `xcrun simctl io … recordVideo` records the simulator.
/// Real directory data (no sample mode); the player is muted with -GRMuted. Each tap is held ~3 s before and after so
/// the video can be followed. Kept in release/review-video/; run by appending it to UITests/ in a scratch copy.
@MainActor
final class ReviewVideoTests: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var log: [String] = []

    func note(_ s: String) { log.append(s); print("REVIEW-STEP: \(s)") }
    func hold(_ s: UInt32 = 3) { sleep(s) }

    func id(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// Hold, tap, hold.
    func tap(_ e: XCUIElement, _ what: String) {
        hold()
        if e.exists { e.tap(); note("tapped \(what)") } else { note("MISSING \(what)") }
        hold()
    }

    func scrollTo(_ e: XCUIElement, attempts: Int = 10) {
        var i = 0
        while (!e.exists || !e.isHittable) && i < attempts {
            app.swipeUp(velocity: .slow)
            i += 1
        }
    }

    func typeSlowly(_ text: String, into field: XCUIElement) {
        for ch in text { field.typeText(String(ch)); usleep(180_000) }
    }

    /// Taps the first button of a system alert whose label is one of `labels`.
    func answerAlert(_ labels: [String], _ what: String, timeout: TimeInterval = 8) -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { note("NO PROMPT: \(what)"); return false }
        hold()
        for l in labels where alert.buttons[l].exists {
            alert.buttons[l].tap(); note("answered \(what) with \(l)"); hold(); return true
        }
        note("PROMPT \(what) had no expected button: \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        return false
    }


    /// Taps play on result rows until one actually plays (some directory streams refuse or time out).
    func playFirstWorking(_ what: String, tries: Int = 5) {
        let buttons = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'play-'"))
        guard buttons.firstMatch.waitForExistence(timeout: 20) else { note("MISSING \(what) results"); return }
        let failing = NSPredicate(format: "label CONTAINS[c] 'isn' OR label CONTAINS[c] 'Reconnecting' OR label CONTAINS[c] 'Couldn'")
        for i in 0..<min(tries, buttons.count) {
            let b = buttons.element(boundBy: i)
            if !b.isHittable { continue }
            tap(b, "play on \(what) result \(i + 1)")
            sleep(6)
            let bad = app.staticTexts.matching(failing).firstMatch.exists
            if !bad, let label = Optional(b.label), label.hasPrefix("Pause") { note("playing: \(label)"); return }
            note("result \(i + 1) did not play (\(b.label)); trying the next")
            if b.label.hasPrefix("Pause") { b.tap(); sleep(1) }
        }
        note("NO WORKING STREAM for \(what)")
    }

    /// Closes the iOS 26 search tab's field (the round X to its right) so the tab bar comes back.
    func closeSearch() {
        let close = app.buttons["Close"]
        if close.waitForExistence(timeout: 3), close.isHittable { tap(close, "close search field") }
        else { note("no search Close button") }
    }

    func testReviewDemo() throws {
        continueAfterFailure = true
        XCUIDevice.shared.press(.home) // make sure the simulator is unlocked before the take
        sleep(2)
        app.launchArguments = ["-GRResetState", "-GRMuted", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        _ = id("play-").waitForExistence(timeout: 20)
        note("Discover loaded")
        hold(4)

        // a. Search "jazz", play a result.
        let tabs = app.tabBars.firstMatch.buttons
        tap(tabs.element(boundBy: tabs.count - 1), "Search tab")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            typeSlowly("jazz", into: field)
        } else { note("MISSING search field") }
        playFirstWorking("jazz")
        hold(3)

        // Search "Thessaloniki" and open a station.
        hold()
        field.tap()
        let clear = field.buttons.firstMatch
        if clear.exists { clear.tap() }
        typeSlowly("Thessaloniki", into: field)
        hold()
        let row = id("station-row-")
        if row.waitForExistence(timeout: 15) {
            scrollTo(row, attempts: 4)
            tap(row, "Thessaloniki station row")
        } else {
            let town = id("search-facet-")
            if town.waitForExistence(timeout: 5) { tap(town, "Thessaloniki town"); if row.waitForExistence(timeout: 15) { tap(row, "station row") } }
            else { note("MISSING Thessaloniki results") }
        }

        // b. Add show (weekly, with a reminder), Save, allow notifications.
        let addShow = app.buttons["add-show"]
        if !addShow.waitForExistence(timeout: 10) || !addShow.isHittable { scrollTo(addShow) }
        tap(addShow, "Add show")
        let title = app.textFields["show-title"]
        if title.waitForExistence(timeout: 5) { title.tap(); typeSlowly("Evening Jazz", into: title); note("typed show name") }
        hold()
        let reminder = app.descendants(matching: .any)["show-reminder"]
        if reminder.waitForExistence(timeout: 3) {
            if !reminder.isHittable { app.swipeUp(velocity: .slow) }
            tap(reminder, "Reminder picker")
            let ten = app.buttons["10 minutes before"]
            if ten.waitForExistence(timeout: 3) { tap(ten, "10 minutes before") }
            else {
                let cell = app.descendants(matching: .any)["10 minutes before"]
                if cell.exists { tap(cell, "10 minutes before (cell)"); app.navigationBars.buttons.firstMatch.tap() } else { note("MISSING reminder option") }
            }
        } else { note("MISSING reminder picker") }
        tap(app.buttons["show-save"], "Save show")
        _ = answerAlert(["Allow"], "notifications")
        hold()
        tap(tabs["Schedule"], "Schedule tab")
        // The tab view's search field stays focused across tabs; close it so the tab bar returns.
        closeSearch()
        if app.descendants(matching: .any)["schedule-Evening Jazz"].waitForExistence(timeout: 5) { note("show listed in Schedule") }
        else { note("MISSING show in Schedule") }
        hold(2)

        // c. Settings: Latin readings off and on; Language row.
        tap(tabs["Discover"], "Discover tab")
        tap(app.buttons["open-settings"], "Settings gear")
        let latin = app.switches["Show Latin readings of names"]
        if latin.waitForExistence(timeout: 5) {
            let knob = latin.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
            hold(); knob.tap(); note("Latin readings -> \(latin.value as? String ?? "?")"); hold()
            knob.tap(); note("Latin readings -> \(latin.value as? String ?? "?")"); hold()
        } else { note("MISSING Latin toggle") }
        let language = app.buttons["Language"]
        scrollTo(language, attempts: 6)
        if language.exists {
            tap(language, "Language (opens iOS Settings for Glass Radio)")
            hold(3)
            app.activate()
            note("back to Glass Radio")
            hold()
        } else { note("MISSING Language row") }
        let done = app.buttons["settings-done"]
        if done.waitForExistence(timeout: 5) { tap(done, "Settings Done") }

        // d. Near Me.
        let nearMe = app.descendants(matching: .any)["browse-location.fill"]
        scrollTo(nearMe)
        tap(nearMe, "Near Me tile")
        let find = app.buttons["Find Stations Near Me"]
        if find.waitForExistence(timeout: 5) { tap(find, "Find Stations Near Me") } else { note("MISSING Find Stations Near Me") }
        _ = answerAlert(["Allow While Using App", "Allow Once"], "location")
        playFirstWorking("Near Me")
        hold(6)

        // e. Lock screen: Now Playing and Live Activity, pause and resume, unlock.
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        note("locked")
        hold()
        XCUIDevice.shared.press(.home) // wake to the Lock Screen
        note("woke to Lock Screen")
        hold(4)
        // First Live Activity: iOS asks on the Lock Screen whether to allow them.
        let allowLA = springboard.buttons["Allow"]
        if allowLA.waitForExistence(timeout: 4) { tap(allowLA, "Allow Live Activities") } else { note("no Live Activities prompt") }
        if springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "")).count > 0 {
            note("Lock Screen texts: \(springboard.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label))")
        }
        hold(2)
        let pause = springboard.buttons["Pause"]
        if pause.waitForExistence(timeout: 5) { tap(pause, "Lock Screen Pause") } else { note("MISSING Lock Screen Pause: \(springboard.buttons.allElementsBoundByIndex.prefix(30).map(\.label))") }
        let play = springboard.buttons["Play"]
        if play.waitForExistence(timeout: 5) { tap(play, "Lock Screen Play") } else { note("MISSING Lock Screen Play") }
        hold(3)
        XCUIDevice.shared.press(.home) // unlock (no passcode)
        hold(2)
        if app.state != .runningForeground { app.activate() }
        note("unlocked, app state \(app.state.rawValue)")
        hold(5)

        let attachment = XCTAttachment(string: log.joined(separator: "\n"))
        attachment.name = "review-steps"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
