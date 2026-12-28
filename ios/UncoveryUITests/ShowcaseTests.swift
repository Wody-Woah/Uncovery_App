import XCTest
import StoreKitTest

/// A paced tour of the whole app for a screen recording. Run only on the test account: it goes
/// through onboarding (name, clean date, look), saves a reflection, an evening check-in, and a
/// group message in Claude Test Group.
///
/// Run: xcodebuild … test -only-testing:UncoveryUITests/ShowcaseTests/testShowcase
/// Set SHOWCASE_NAME to change the name typed in onboarding (default Jordan).
@MainActor
final class ShowcaseTests: XCTestCase {
    var app: XCUIApplication!
    var store: SKTestSession?

    override func setUp() {
        continueAfterFailure = true
        // Real-looking prices in the tip jar, with purchases that charge nothing.
        store = try? SKTestSession(configurationFileNamed: "Tips")
        store?.disableDialogs = true
        store?.clearTransactions()
    }

    // MARK: Pacing helpers

    func beat(_ s: Double = 1.6) { Thread.sleep(forTimeInterval: s) }

    func el(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @discardableResult
    func tap(_ text: String, wait: Double = 8, after: Double = 1.6) -> Bool {
        let e = el(text)
        guard e.waitForExistence(timeout: wait) else { print("SHOWCASE MISSING: \(text)"); return false }
        e.tap()
        beat(after)
        return true
    }

    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// Types like a person, not a paste.
    func typeSlowly(_ text: String, into field: XCUIElement) {
        guard field.waitForExistence(timeout: 6) else { print("SHOWCASE MISSING field"); return }
        field.tap()
        beat(0.5)
        for ch in text {
            field.typeText(String(ch))
            Thread.sleep(forTimeInterval: 0.045)
        }
        beat(0.8)
    }

    func clear(_ field: XCUIElement) {
        guard let v = field.value as? String, !v.isEmpty, v != field.placeholderValue else { return }
        // Cursor to the very end first, so every character gets deleted.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        beat(0.4)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 4))
    }

    func scrollDown(_ times: Int, pause: Double = 1.4) {
        for _ in 0..<times { app.swipeUp(velocity: .slow); beat(pause) }
    }

    func scrollUp(_ times: Int) {
        for _ in 0..<times { app.swipeDown(velocity: .fast) }
        beat(1)
    }

    func tab(_ name: String) {
        app.tabBars.buttons[name].firstMatch.tap()
        beat(2.2)
    }

    func back() {
        app.navigationBars.buttons.firstMatch.tap()
        beat(1.4)
    }

    // MARK: Narration cues
    // With TEST_RUNNER_SHOWCASE_DIR set, reads cues.json (narration seconds per section) and writes
    // marks.json (wall-clock time of each section and voice sample), so the edit lines up exactly.

    var cueDir: String? { ProcessInfo.processInfo.environment["SHOWCASE_DIR"] }
    lazy var cues: [String: Double] = {
        guard let d = cueDir, let data = FileManager.default.contents(atPath: d + "/cues.json"),
              let c = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else { return [:] }
        return c
    }()
    var marks: [[String: Any]] = []
    var narrationEnds = Date.distantPast

    /// Waits until the current narration line has finished.
    func sync() {
        let w = narrationEnds.timeIntervalSinceNow
        if w > 0 { Thread.sleep(forTimeInterval: w) }
    }

    /// Starts a narrated section (after the previous line ends). hold: also wait out this line.
    func mark(_ id: String, hold: Bool = false) {
        sync()
        record(id, kind: "section")
        narrationEnds = Date().addingTimeInterval(0.3 + (cues[id] ?? 0) + 0.5)
        if hold { sync() }
    }

    /// A voice sample about to play in the app (its audio is added in the edit).
    func sample(_ voice: String) { record(voice, kind: "sample") }

    func record(_ id: String, kind: String) {
        marks.append(["id": id, "kind": kind, "t": Date().timeIntervalSince1970])
        guard let d = cueDir, let data = try? JSONSerialization.data(withJSONObject: marks, options: .prettyPrinted) else { return }
        FileManager.default.createFile(atPath: d + "/marks.json", contents: data)
    }

    // MARK: Tour

    func testShowcase() {
        let name = ProcessInfo.processInfo.environment["SHOWCASE_NAME"] ?? "Jordan"

        // Home screen first, so the new icon is the opening shot.
        XCUIDevice.shared.press(.home)
        beat(1)
        // Page over to the app's icon so it's on screen while the icon is introduced.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Uncovery")).firstMatch
        for _ in 0..<5 {
            if icon.exists && icon.isHittable { break }
            springboard.swipeLeft()
            beat(1)
        }
        if !(icon.exists && icon.isHittable) { print("SHOWCASE MISSING: home screen icon") }
        beat(0.5)
        mark("home", hold: true)

        app = XCUIApplication()
        app.launchArguments = ["-showOnboarding", "-showCheckIn", "-showUnread", "-showTouches", "-resetVoices"]
        app.launch()
        beat(3)

        // 1. Onboarding
        if el("What brings you here").waitForExistence(timeout: 8) {
            mark("welcome")
            beat(1.5)
            tap("in recovery", after: 1.2)
            tap("Continue", after: 1.8)
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 4) {
                clear(field)
                typeSlowly(name, into: field)
            }
            tap("Continue", after: 1.8)
            let toggle = app.switches.firstMatch
            if toggle.waitForExistence(timeout: 4) {
                if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
                beat(1.5)
                // The 1st of this month as the clean date.
                let day = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " 1")).firstMatch
                if day.waitForExistence(timeout: 3) { day.tap() }
                beat(1.8)
            }
            tap("Continue", after: 1.8)
            mark("look")
            tap("Light", after: 2.2)
            tap("Calm navy", after: 2)
            tap("Continue", after: 1.8)
            // Voices: each tap plays that voice's real sample.
            mark("voices", hold: true)
            sample("af_heart"); tap("Heart", after: 6.5)
            sample("am_michael"); tap("Michael", after: 6)
            tap("Heart", after: 1.5)
            // Leave the 90 MB download for Wi-Fi later; the simulator can't run the voices anyway.
            // The only switch on this step.
            let ready = app.switches.firstMatch
            if ready.waitForExistence(timeout: 2), (ready.value as? String) == "1" {
                ready.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                beat(1.2)
            }
            tap("Continue", after: 2.5)
            beat(1.5)
            tap("Start today", after: 3.5)
        }

        // 2. Today
        mark("today")
        beat(2)
        scrollDown(2)
        scrollUp(2)

        // 3. Reading today's devotion, then reflecting
        sync()
        mark("reading")
        if tap("Read", after: 3) {
            beat(1.5)
            // Text size: larger, largest, then back to where it was.
            tap("Text size", after: 1.6)
            tap("Text size", after: 1.6)
            tap("Text size", after: 1.4)
            scrollDown(5, pause: 1.8)
            beat(1)
            mark("reflect")
            if tap("Reflect on today", wait: 5, after: 2.5) {
                typeSlowly("He came small, so I can come as I am.", into: app.textFields.firstMatch)
                tap("Save to my journal", after: 2.5)
                tap("Done", after: 2)
            }
            back()
        }
        // Back on Today: the card has flipped to read, and the streak counts today.
        mark("streak", hold: true)
        mark("george")
        if tap("From George", after: 4) { back() }

        // 4. A hard moment
        mark("hard")
        tap("Having a hard moment", after: 3)
        mark("breathe")
        tap("Breathe for 60 seconds", after: 15)
        tap("Back", after: 1.5)
        mark("verses")
        tap("Read a verse", after: 4)
        tap("Another verse", after: 4)
        button("Back").firstMatch.tap(); beat(1.5)
        tap("Close", after: 2)

        // 5. Closing the day
        mark("checkin")
        if tap("Close the day", wait: 5, after: 2.5) {
            tap("Yes", after: 1.2)
            tap("Good", after: 1.2)
            let fields = app.textFields
            // Lift the field above the keyboard and the floating button before typing.
            app.swipeUp(velocity: .slow); beat(1)
            if fields.count > 0 {
                let grateful = fields.element(boundBy: 0)
                clear(grateful)
                typeSlowly("A friend checked in on me", into: grateful)
            }
            // Keyboard away, so the finished check-in is on screen for a moment.
            app.swipeDown(); beat(2.5)
            button("Close the day").tap()
            beat(4)
            tap("Back to Today", after: 2.5)
        }

        // 6. Journey
        mark("journey")
        tab("Journey")
        scrollDown(3, pause: 1.8)
        scrollUp(3)
        if app.buttons["Calendar"].exists { app.buttons["Calendar"].tap(); beat(3); back() }

        // 7. Groups
        mark("groups")
        tab("Groups")
        beat(1.5)
        if tap("Claude Test Group", after: 3) {
            let composer = app.textFields.firstMatch
            typeSlowly("Today\u{2019}s reading reminded me I don\u{2019}t have to be strong all the time.", into: composer)
            button("Send").tap()
            beat(2.5)
            let mine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "strong all the time")).firstMatch
            if mine.waitForExistence(timeout: 4) {
                mine.press(forDuration: 0.8)
                beat(1.5)
                let pray = app.buttons["🙏"].firstMatch
                if pray.waitForExistence(timeout: 3) { pray.tap() } else { app.tap() }
                beat(2.5)
            }
            back()
        }

        // 8. Journal
        mark("journal")
        tab("Journal")
        beat(1.5)
        tap("Check-ins", after: 3)
        back()

        // 9. More: look, voices, reminder, tip jar
        mark("more")
        tab("More")
        tap("Light", after: 2)
        tab("Today")
        beat(1.5)
        tab("More")
        tap("Dark", after: 2)
        if tap("Reading voice", after: 2) {
            sync()
            sample("af_heart"); tap("Hear Heart", after: 6.5)
            sample("af_nicole"); tap("Hear Nicole", after: 6)
            back()
        }
        let reminder = app.switches["Daily reading reminder"].firstMatch
        mark("reminder")
        if reminder.waitForExistence(timeout: 3) {
            if (reminder.value as? String) != "1" { reminder.switches.firstMatch.tap() }
            beat(2.5)
        }
        app.swipeUp(velocity: .slow); beat(1.5)
        mark("tip")
        if tap("Support the developer", after: 4) {
            beat(2)
            back()
        }
        app.swipeDown(velocity: .fast); beat(1)
        sync()
        tab("Today")
        beat(3)
        record("end", kind: "end")
    }

    /// Clears test clutter from the test account before a take: every journal entry, and the
    /// account's own messages in Claude Test Group.
    func testTidy() {
        app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding"]
        app.launch()
        beat(4)

        tab("Journal")
        var guardCount = 0
        while guardCount < 40 {
            guardCount += 1
            let del = app.buttons.matching(NSPredicate(format: "label == %@", "Delete")).firstMatch
            guard del.waitForExistence(timeout: 3) else { break }
            del.tap()
            let confirm = app.sheets.buttons["Delete"].firstMatch.exists ? app.sheets.buttons["Delete"].firstMatch
                : app.buttons.matching(NSPredicate(format: "label == %@", "Delete")).element(boundBy: 0)
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            beat(1.5)
        }
        print("TIDY journal deletions: \(guardCount - 1)")

        tab("Groups")
        if tap("Claude Test Group", after: 3) {
            var n = 0
            while n < 30 {
                // Own messages are trailing bubbles; long-press the last one, delete, confirm.
                let bubbles = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                                                                   "walkthrough", "Replying to myself", "strong all the time", "check my"))
                guard bubbles.count > 0 else { break }
                bubbles.element(boundBy: bubbles.count - 1).press(forDuration: 0.8)
                beat(1)
                guard tap("Delete", wait: 3, after: 1) else { app.tap(); break }
                let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Delete")).firstMatch
                if confirm.waitForExistence(timeout: 3) { confirm.tap() }
                beat(2)
                n += 1
            }
            print("TIDY chat deletions: \(n)")
        }
    }
}
