import XCTest

/// Two-account check of accountability partners. Each test runs on its own simulator:
/// A, D on the test account; B, C on the person chosen as partner (PARTNER_NAME, default Cody).
@MainActor
final class PartnerTests: XCTestCase {
    var app: XCUIApplication!
    var shots: String? { ProcessInfo.processInfo.environment["UNCOVERY_SHOTS"] }
    var partnerName: String { ProcessInfo.processInfo.environment["PARTNER_NAME"] ?? "Cody" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding"]
        app.launch()
        sleep(4)
    }

    func snap(_ name: String) {
        guard let d = shots else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(d)/\(name).png"))
    }

    func el(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @discardableResult
    func tap(_ text: String, wait: Double = 8) -> Bool {
        let e = el(text)
        guard e.waitForExistence(timeout: wait) else { print("PARTNER MISSING: \(text)"); return false }
        e.tap(); sleep(2)
        return true
    }

    func openPartners() {
        app.tabBars.buttons["More"].tap(); sleep(2)
        tap("Accountability partners")
        sleep(2)
    }

    /// Test account: share a phone number, choose the partner, then ask for support.
    func testA_ChooseAndAlert() {
        openPartners()
        snap("a1-partners-before")
        let field = app.textFields["Your phone number"].firstMatch
        if field.waitForExistence(timeout: 5), ((field.value as? String) ?? "").filter(\.isNumber).isEmpty {
            field.tap()
            field.typeText("5550100")
            tap("Save")
        } else { print("PARTNER phone already set: \(field.value ?? "")") }
        snap("a2-phone-saved")
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Add \(partnerName)")).firstMatch
        if add.waitForExistence(timeout: 6) { add.tap(); sleep(2) } else { print("PARTNER MISSING: add \(partnerName)") }
        snap("a3-partner-added")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        app.tabBars.buttons["Today"].tap(); sleep(2)
        tap("Having a hard moment")
        tap("Tell my accountability partners")
        sleep(2)
        snap("a4-told")
        tap("Close", wait: 3)
    }

    /// Partner: Today shows "chose you" and the alert with Call and Text; then the list.
    func testB_PartnerSees() {
        if !app.tabBars.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(2) }
        app.swipeDown(); sleep(4)   // refresh
        snap("b1-today")
        print("PARTNER chose card: \(el("chose you").exists) alert: \(el("is having a hard moment").exists) call: \(el("Call ").exists) text: \(el("Text ").exists)")
        let got = app.buttons["Got it"].firstMatch
        if got.waitForExistence(timeout: 3) { got.tap(); sleep(2) } else { print("PARTNER MISSING: Got it") }
        snap("b2-after-got-it")
        print("PARTNER chose card after Got it: \(el("chose you").exists)")
        openPartners()
        snap("b3-count-on-you")
    }

    /// Partner: step down from being the test account's partner.
    func testC_StepDown() {
        let reached = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "reached out")).firstMatch
        if reached.waitForExistence(timeout: 5) { reached.tap(); sleep(2) } else { print("PARTNER MISSING: reached out") }
        snap("c0-after-reached-out")
        print("PARTNER alert after reached out: \(el("is having a hard moment").exists)")
        openPartners()
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", ProcessInfo.processInfo.environment["TEST_NAME"] ?? "Claude")).firstMatch
        if row.waitForExistence(timeout: 5) {
            row.swipeLeft(); sleep(1)
            tap("Step down", wait: 3)
        } else { print("PARTNER MISSING: chooser row") }
        sleep(2)
        snap("c1-stepped-down")
        print("PARTNER failed alert: \(el("Couldn").exists)")
    }

    /// Test account: clear the phone number and any remaining partner.
    func testD_Cleanup() {
        openPartners()
        // Only a chosen partner: the same name under "From your groups" is an Add button, and a
        // swipe there counts as a tap that picks them again.
        let addButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Add \(partnerName)")).firstMatch
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", partnerName)).firstMatch
        if row.waitForExistence(timeout: 3), !addButton.exists { row.swipeLeft(); sleep(1); tap("Remove", wait: 3) }
        let field = app.textFields["Your phone number"].firstMatch
        if field.waitForExistence(timeout: 5), let v = field.value as? String, !v.isEmpty, v != field.placeholderValue {
            field.tap()
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 3))
            tap("Save")
        }
        snap("d1-clean")
    }
}

extension PartnerTests {
    func testE_OpenPartners() {
        openPartners()
        sleep(5)
        snap("e1-open")
    }
}

extension PartnerTests {
    /// Test account: join a group by invite code (JOIN_CODE).
    func testF_JoinByCode() {
        app.tabBars.buttons["Groups"].tap(); sleep(2)
        let menu = app.buttons["New group or join with code"].firstMatch
        if menu.waitForExistence(timeout: 4) { menu.tap(); sleep(1) }
        tap("Join with a code")
        let field = app.textFields["Invite code"].firstMatch
        guard field.waitForExistence(timeout: 5) else { print("PARTNER MISSING: code field"); return }
        field.tap()
        field.typeText(ProcessInfo.processInfo.environment["JOIN_CODE"] ?? "")
        app.navigationBars.buttons["Join"].firstMatch.tap(); sleep(3)
        snap("f1-after-code")
        let agree = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "I agree")).firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap(); sleep(3) }
        snap("f2-joined")
        print("PARTNER error shown: \(el("No group").exists || el("removed").exists || el("can't").exists)")
    }
}

extension PartnerTests {
    func testG_Frames() {
        if !app.tabBars.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(2) }
        sleep(2)
        for b in app.buttons.allElementsBoundByIndex.prefix(14) { print("PARTNER btn '\(b.label)' \(b.frame) hittable=\(b.isHittable)") }
    }
}
