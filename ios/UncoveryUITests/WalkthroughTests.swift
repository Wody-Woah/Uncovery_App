import XCTest

/// Clicks through every screen on the signed-in test account and saves a screenshot at each
/// step to $UNCOVERY_SHOTS (default /tmp/uncovery-shots). Uses the live backend: run it only
/// with a test account.
@MainActor
final class WalkthroughTests: XCTestCase {
    var app: XCUIApplication!
    let dir = ProcessInfo.processInfo.environment["UNCOVERY_SHOTS"] ?? "/tmp/uncovery-shots"

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    func launch(_ args: [String] = ["-skipOnboarding"]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        sleep(4)
    }

    func snap(_ name: String) {
        sleep(1)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    /// First element of any kind whose label contains `text`.
    func el(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @discardableResult
    func tap(_ text: String, timeout: Double = 8) -> Bool {
        let e = el(text)
        guard e.waitForExistence(timeout: timeout) else { print("MISSING: \(text)"); return false }
        e.tap()
        return true
    }

    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    func type(into field: XCUIElement, _ text: String) {
        guard field.waitForExistence(timeout: 6) else { print("MISSING field"); return }
        field.tap()
        field.typeText(text)
    }

    func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap(); sleep(2) }

    // MARK: -

    func test01_Onboarding() {
        launch([])
        // Already onboarded: just put the account back on Dark from More.
        if !el("What brings you here").waitForExistence(timeout: 5) {
            tab("More")
            app.buttons.matching(NSPredicate(format: "label == %@", "Dark")).firstMatch.tap()
            sleep(2)
            snap("01-more-dark")
            return
        }
        snap("01-onboarding-1")
        tap("Continue")
        snap("01-onboarding-2-name")
        let f = app.textFields.firstMatch
        if f.waitForExistence(timeout: 4) {
            f.tap()
            if let v = f.value as? String, !v.isEmpty, v != f.placeholderValue { } else { f.typeText("Tester") }
        }
        tap("Continue")
        snap("01-onboarding-3-clean")
        tap("Skip for now")
        snap("01-onboarding-4-look")
        tap("Light")
        snap("01-onboarding-4-look-light")
        button("Calm navy").tap()
        sleep(1)
        snap("01-onboarding-4-look-dark-again")
        tap("Continue")
        snap("01-onboarding-5-time")
        tap("Start today")
        sleep(3)
        snap("01-onboarding-done")
    }

    func test02_TodayAndCheckIn() {
        launch()
        snap("02-today")
        app.swipeUp()
        snap("02-today-scrolled")
        app.swipeDown()
        if tap("Close the day", timeout: 4) {
            sleep(2)
            snap("02-checkin")
            tap("Yes")
            tap("Good")
            let fields = app.textFields
            if fields.count > 0 { type(into: fields.element(boundBy: 0), "My sister called") }
            snap("02-checkin-filled")
            app.swipeDown()
            button("Close the day").tap()
            sleep(3)
            snap("02-checkin-done")
            tap("Back to Today")
            sleep(2)
            snap("02-today-after-checkin")
        }
    }

    func test03_Support() {
        launch()
        tap("Having a hard moment")
        sleep(2)
        snap("03-support")
        tap("Breathe for 60 seconds")
        sleep(2)
        snap("03-support-breathe-in")
        sleep(3)
        snap("03-support-breathe-hold")
        sleep(4)
        snap("03-support-breathe-out")
        tap("Back")
        tap("Tell my accountability partners")
        sleep(2)
        snap("03-support-partners")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        tap("Read a verse")
        snap("03-support-verse")
        tap("Another verse")
        snap("03-support-verse-2")
        button("Back").firstMatch.tap()
        tap("20-minute timer")
        snap("03-support-timer")
        tap("Stop the timer")
        app.swipeUp()
        snap("03-support-bottom")
        tap("Close")
    }

    func test04_ReaderAndReflect() {
        launch()
        tap("Read today")
        sleep(3)
        snap("04-reader")
        if tap("Listen", timeout: 4) {
            sleep(4)
            snap("04-reader-listening")
            tap("Stop")
        }
        for _ in 0..<12 { app.swipeUp(velocity: .fast) }
        sleep(2)
        snap("04-reader-end")
        // First finished reading offers the daily reminder once.
        let ask = app.alerts["Want a daily reminder?"]
        if ask.waitForExistence(timeout: 4) {
            snap("04-reminder-offer")
            ask.buttons["Not now"].tap()
            sleep(1)
        }
        if tap("Reflect on today", timeout: 5) {
            sleep(3)
            snap("04-reflect")
            let tf = app.textFields.firstMatch
            type(into: tf, "Wonder is noticing what was always there.")
            snap("04-reflect-typed")
            tap("Save to my journal")
            sleep(2)
            snap("04-reflect-saved")
            tap("Done")
        }
    }

    func test05_Journal() {
        launch(["-skipOnboarding", "-startTab", "journal"])
        snap("05-journal")
        tap("New entry")
        sleep(1)
        type(into: app.textFields.firstMatch, "A test entry from the walkthrough.")
        snap("05-journal-compose")
        tap("Save")
        sleep(2)
        snap("05-journal-list")
        if tap("Edit", timeout: 3) {
            app.textFields.firstMatch.typeText(" Edited.")
            tap("Save")
            sleep(2)
            snap("05-journal-edited")
        }
        tap("Check-ins")
        sleep(2)
        snap("05-checkin-history")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Bookmarks")
        sleep(2)
        snap("05-bookmarks")
    }

    func test06_Journey() {
        launch(["-skipOnboarding", "-startTab", "journey"])
        snap("06-journey")
        app.swipeUp()
        snap("06-journey-bottom")
        app.swipeDown()
        tap("Calendar")
        sleep(2)
        snap("06-calendar")
    }

    func test07_Groups() {
        launch(["-skipOnboarding", "-startTab", "groups"])
        // Community guidelines are agreed to once per device before groups show.
        if el("Before you join the conversation").waitForExistence(timeout: 4) {
            snap("07-guidelines")
            tap("I agree")
            sleep(2)
        }
        snap("07-groups")
        if el("Claude Test Group").waitForExistence(timeout: 4) {
            el("Claude Test Group").tap()
        } else {
            tap("Create a group")
            sleep(1)
            type(into: app.textFields.firstMatch, "Claude Test Group")
            snap("07-create")
            button("Create").tap()
        }
        sleep(4)
        snap("07-chat-empty")
        let composer = app.textFields.firstMatch
        type(into: composer, "Hello from the walkthrough")
        button("Send").tap()
        sleep(3)
        snap("07-chat-sent")
        let msg = app.staticTexts.matching(NSPredicate(format: "label == %@", "Hello from the walkthrough")).element(boundBy: max(0, app.staticTexts.matching(NSPredicate(format: "label == %@", "Hello from the walkthrough")).count - 1))
        if msg.waitForExistence(timeout: 5) {
            msg.press(forDuration: 1.2)
            sleep(1)
            snap("07-chat-menu")
            if button("🙏").exists { button("🙏").tap() } else { tap("🙏") }
            sleep(2)
            snap("07-chat-reacted")
            msg.press(forDuration: 1.2)
            tap("Reply")
            composer.typeText("Replying to myself")
            button("Send").tap()
            sleep(3)
            snap("07-chat-reply")
            msg.press(forDuration: 1.2)
            tap("Edit")
            sleep(1)
            app.textFields.firstMatch.typeText(" (edited)")
            snap("07-chat-edit")
            tap("Save")
            sleep(2)
            snap("07-chat-edited")
        }
        // Safety card shows while typing crisis language (nothing is sent).
        type(into: composer, "I want to die")
        sleep(1)
        snap("07-chat-safety")
        if let v = composer.value as? String { composer.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        // Blocked-term filter.
        composer.typeText("check my onlyfans")
        button("Send").tap()
        sleep(3)
        snap("07-chat-blocked")
        if let v = composer.value as? String { composer.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        app.navigationBars.buttons["Members"].firstMatch.tap()
        sleep(2)
        snap("07-members")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(3)
        snap("07-groups-after")
    }

    func test08_More() {
        launch(["-skipOnboarding", "-startTab", "more"])
        snap("08-more")
        app.swipeUp()
        snap("08-more-bottom")
        app.swipeDown()
        tap("Accountability partners")
        sleep(2)
        snap("08-partners")
        app.navigationBars.buttons.firstMatch.tap()
        for _ in 0..<4 where !el("Reading voice").isHittable { app.swipeUp() }
        tap("Reading voice")
        sleep(2)
        snap("08-voice")
        app.navigationBars.buttons.firstMatch.tap()
        // The backdrop grid makes the list long: scroll until the row can be tapped.
        for _ in 0..<5 where !el("Blocked people").isHittable { app.swipeUp() }
        tap("Blocked people")
        sleep(2)
        snap("08-blocked")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Delete my account")
        sleep(1)
        snap("08-delete")
        app.navigationBars.buttons.firstMatch.tap()
    }

    /// Sets a clean date 7 days back from the profile screen, then checks the milestone on Today.
    func test09_ProfileAndMilestone() {
        launch(["-skipOnboarding", "-startTab", "more"])
        app.cells.firstMatch.tap()
        sleep(3)
        snap("09-profile")
        let toggle = app.switches["I have a clean date"].firstMatch
        if toggle.waitForExistence(timeout: 4) {
            if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
            sleep(1)
            let picker = app.datePickers.firstMatch
            if picker.waitForExistence(timeout: 3) {
                picker.tap()
                sleep(1)
                snap("09-profile-datepicker")
                let cal = Calendar.current
                let target = cal.date(byAdding: .day, value: -7, to: .now)!
                let label = target.formatted(.dateTime.weekday(.wide).month(.wide).day())
                let day = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
                if day.waitForExistence(timeout: 3) { day.tap() } else { print("MISSING day \(label)") }
                sleep(1)
                app.tap()
                sleep(2)
            }
        }
        snap("09-profile-set")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        tab("Today")
        app.terminate()
        launch()
        sleep(3)
        snap("09-milestone")
        if tap("Keep going", timeout: 4) { sleep(2) }
        snap("09-today-with-clean")
        tab("Journey")
        snap("09-journey-with-clean")
    }

    func test10_Light() {
        for t in ["today", "journey", "groups", "journal", "more"] {
            launch(["-skipOnboarding", "-uncovery_theme_mode", "light", "-startTab", t])
            snap("10-light-\(t)")
            app.terminate()
        }
    }

    /// Moves the clean date off and back to 7 days ago (which resets shown milestones), then watches Today.
    func test11_MilestoneLive() {
        launch(["-skipOnboarding", "-startTab", "more"])
        app.cells.firstMatch.tap()
        sleep(3)
        for offset in [-8, -7] {
            let picker = app.datePickers.firstMatch
            guard picker.waitForExistence(timeout: 4) else { print("MISSING picker"); return }
            picker.tap()
            sleep(1)
            let target = Calendar.current.date(byAdding: .day, value: offset, to: .now)!
            let label = target.formatted(.dateTime.weekday(.wide).month(.wide).day())
            let day = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
            if day.waitForExistence(timeout: 3) { day.tap() } else { print("MISSING day \(label)") }
            sleep(1)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            sleep(1)
            app.navigationBars.buttons.firstMatch.tap()
            sleep(3)
            if offset == -8 { app.cells.firstMatch.tap(); sleep(3) }
        }
        tab("Today")
        for i in 0..<3 { snap("11-today-\(i)"); sleep(2) }
        if tap("Keep going", timeout: 3) { sleep(2); snap("11-after") }
    }

    /// Admin, browsing only: nothing here saves (Cody's real account, live data).
    func test12_AdminBrowse() {
        launch(["-skipOnboarding", "-startTab", "more"])
        snap("12-more")
        guard tap("Admin", timeout: 6) else { return }
        sleep(2)
        snap("12-admin")
        tap("Devotions"); sleep(3); snap("12-devotions")
        app.swipeUp(); snap("12-devotions-scrolled")
        app.cells.element(boundBy: 3).tap(); sleep(3); snap("12-devotion-edit")
        app.swipeUp(); snap("12-devotion-edit-2")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tap("Author updates"); sleep(3); snap("12-updates")
        if app.cells.count > 0 { app.cells.firstMatch.tap(); sleep(2); snap("12-update-edit"); app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tap("Reports"); sleep(3); snap("12-reports")
        tap("Resolved"); sleep(3); snap("12-reports-resolved")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tap("Users"); sleep(4); snap("12-users")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tap("Analytics"); sleep(4); snap("12-analytics")
        app.swipeUp(); snap("12-analytics-2")
    }

    /// Joins Claude Test Group as the admin and moderates the test account's messages there.
    func test13_Moderation() {
        launch(["-skipOnboarding", "-startTab", "groups"])
        if !el("Claude Test Group").waitForExistence(timeout: 5) {
            if !button("Join with a code").exists { tap("New group or join with code"); sleep(1) }
            tap("Join with a code"); sleep(2)
            type(into: app.textFields.firstMatch, "NZZZKV")
            snap("13-join")
            button("Join").tap(); sleep(4)
        }
        snap("13-groups")
        if app.navigationBars.buttons["Members"].waitForExistence(timeout: 3) == false {
            app.staticTexts["Claude Test Group"].firstMatch.tap(); sleep(4)
        }
        snap("13-chat")
        // Delete someone else's message as a moderator.
        let target = app.staticTexts.matching(NSPredicate(format: "label == %@", "Hello from the walkthrough (edited)")).firstMatch
        let fallback = app.staticTexts.matching(NSPredicate(format: "label == %@", "Hello from the walkthrough")).firstMatch
        let msg = target.exists ? target : fallback
        if msg.waitForExistence(timeout: 4) {
            msg.press(forDuration: 1.2); sleep(1)
            snap("13-menu-other")
            if tap("Delete message", timeout: 3) {
                sleep(1); snap("13-delete-confirm")
                app.buttons.matching(NSPredicate(format: "label == %@", "Delete")).firstMatch.tap()
                sleep(3); snap("13-after-delete")
            }
        } else { print("MISSING other message") }
        // Report a message, then handle it from Admin → Reports.
        let reply = app.staticTexts.matching(NSPredicate(format: "label == %@", "Replying to myself")).firstMatch
        if reply.waitForExistence(timeout: 4) {
            reply.press(forDuration: 1.2); sleep(1)
            tap("Report message"); sleep(2)
            tap("Spam"); snap("13-report")
            button("Submit").tap(); sleep(3); snap("13-reported")
            tap("Done")
        } else { print("MISSING reply message") }
        // Members: the moderator menu.
        app.navigationBars.buttons["Members"].firstMatch.tap(); sleep(3)
        snap("13-members")
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for")).firstMatch
        if options.waitForExistence(timeout: 3) { options.tap(); sleep(1); snap("13-member-menu"); app.tap() }
    }

    /// Bans the reported test account from Admin → Reports, checks it took, then unbans.
    func test14_ReportBanUnban() {
        launch(["-skipOnboarding", "-startTab", "more"])
        tap("Admin"); sleep(2)
        tap("Reports"); sleep(3)
        snap("14-reports")
        let ban = app.buttons.matching(NSPredicate(format: "label == %@", "Ban")).firstMatch
        guard ban.waitForExistence(timeout: 4) else { print("MISSING Ban"); return }
        ban.tap(); sleep(1); snap("14-ban-confirm")
        tap("Ban and remove their messages"); sleep(4)
        tap("Resolved"); sleep(3); snap("14-resolved-banned")
        tab("Groups"); el("Claude Test Group").tap(); sleep(4); snap("14-chat-after-ban")
        app.navigationBars.buttons["Members"].firstMatch.tap(); sleep(3); snap("14-members-after-ban")
        tab("More")
        if !app.navigationBars["Reports"].exists { tap("Admin"); sleep(2); tap("Reports"); sleep(3); tap("Resolved"); sleep(3) }
        if tap("Unban", timeout: 4) { sleep(3); snap("14-unbanned") }
    }

    /// Lifts the test account's ban in Claude Test Group from Admin → Reports → Resolved.
    func test15_Unban() {
        launch(["-skipOnboarding", "-startTab", "more"])
        tap("Admin"); sleep(2)
        tap("Reports"); sleep(3)
        tap("Resolved"); sleep(3)
        snap("15-before")
        if tap("Unban", timeout: 5) { sleep(3) } else { print("MISSING Unban") }
        snap("15-after")
    }

    /// Listening: Today's card, Listen (phone voice while Kokoro downloads), the voice screen,
    /// then Listen again with Heart once the download is done.
    /// Phase 4 screens: Listen on Today, voices, the daily reminder, and the tip jar.
    func test17_NewFeatures() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        launch()
        snap("17-today")
        tab("More")
        snap("17-more")
        for _ in 0..<4 where !el("Reading voice").isHittable { app.swipeUp() }
        tap("Reading voice")
        sleep(2)
        snap("17-voices")
        if tap("Hear Heart", timeout: 3) { sleep(4) }
        snap("17-voices-preview")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        let toggle = app.switches["Daily reading reminder"].firstMatch
        if toggle.waitForExistence(timeout: 4) {
            if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { snap("17-reminder-permission"); allow.tap() }
            sleep(2)
            snap("17-reminder-on")
        }
        for _ in 0..<5 where !el("Support the developer").isHittable { app.swipeUp() }
        tap("Support the developer")
        sleep(4)
        snap("17-tipjar")
        app.navigationBars.buttons.firstMatch.tap()
    }

    func test16_Listen() {
        launch()
        snap("16-today")
        let listen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Listen to today")).firstMatch
        guard listen.waitForExistence(timeout: 6) else { print("MISSING listen"); return }
        listen.tap(); sleep(4)
        snap("16-reader-listening-phone")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tab("More")
        tap("Reading voice"); sleep(2)
        snap("16-voices")
        let done = app.staticTexts["Downloaded"]
        var waited = 0
        while !done.exists && waited < 1500 && !el("Try again").exists { sleep(10); waited += 10 }
        print("DOWNLOAD waited \(waited)s, done=\(done.exists)")
        snap("16-voices-after")
        app.swipeUp(); snap("16-voices-bottom")
        app.terminate()
        launch()
        listen.tap(); sleep(15)
        snap("16-reader-listening-heart")
        sleep(10)
        snap("16-reader-listening-heart-2")
    }
}
