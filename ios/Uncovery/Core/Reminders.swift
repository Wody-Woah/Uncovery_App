import Foundation
import UserNotifications

/// The daily reading reminder. These are local notifications scheduled on the phone, so nothing goes
/// through a server and no push setup is needed. The next 14 days are queued one by one so that a day
/// already read is skipped instead of nagging.
@Observable final class Reminders {
    static let shared = Reminders()

    private(set) var enabled: Bool
    private(set) var hour: Int
    /// Notifications are turned off for the app in Settings.
    private(set) var denied = false
    /// The one-time "want a reminder?" question has been answered.
    var asked: Bool { didSet { defaults.set(asked, forKey: askedKey) } }

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private let onKey = "uncovery_reminder_on", hourKey = "uncovery_reminder_hour"
    private let askedKey = "uncovery_reminder_asked", lastReadKey = "uncovery_last_read_day"
    private let days = 14

    private init() {
        enabled = defaults.bool(forKey: onKey)
        hour = defaults.object(forKey: hourKey) as? Int ?? 7
        asked = defaults.bool(forKey: askedKey)
    }

    static func label(_ hour: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "h a"
        return f.string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now)
    }

    /// Asks iOS for permission (the system prompt appears only the first time) and starts the reminders.
    @discardableResult
    func turnOn(hour: Int) async -> Bool {
        asked = true
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            denied = true
            setEnabled(false)
            return false
        }
        denied = false
        self.hour = hour
        defaults.set(hour, forKey: hourKey)
        setEnabled(true)
        await reschedule()
        return true
    }

    func turnOff() {
        setEnabled(false)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func setHour(_ hour: Int) async {
        self.hour = hour
        defaults.set(hour, forKey: hourKey)
        await reschedule()
    }

    /// Today's devotion was read: drop today's reminder if it hasn't gone off yet.
    func readToday() async {
        defaults.set(Dates.localDateString(), forKey: lastReadKey)
        await reschedule()
    }

    /// Run when the app comes to the front, so the queue never runs dry and a change in Settings shows up.
    func refresh() async {
        guard enabled else { return }
        await reschedule()
    }

    private func setEnabled(_ on: Bool) {
        enabled = on
        defaults.set(on, forKey: onKey)
    }

    private var ids: [String] { (0..<days).map { "uncovery-daily-\($0)" } }

    private func reschedule() async {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled else { return }
        let status = await center.notificationSettings().authorizationStatus
        denied = status == .denied
        guard status == .authorized || status == .provisional else { return }

        let cal = Calendar.current
        let readToday = defaults.string(forKey: lastReadKey) == Dates.localDateString()
        let startOfToday = cal.startOfDay(for: .now)
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: startOfToday),
                  let fire = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { continue }
            if offset == 0 && (readToday || fire <= .now) { continue }
            let content = UNMutableNotificationContent()
            content.title = "The Uncovery"
            content.body = Self.messages[cal.ordinality(of: .day, in: .era, for: day).map { $0 % Self.messages.count } ?? 0]
            content.sound = .default
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let request = UNNotificationRequest(identifier: ids[offset], content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            try? await center.add(request)
        }
    }

    private static let messages = [
        "Today\u{2019}s reading is ready. A few quiet minutes, whenever you are.",
        "Your devotion for today is waiting. Rather listen? Tap Listen and we\u{2019}ll read it to you.",
        "One day at a time. Today\u{2019}s reading is here.",
        "A short reading for today, and a moment to breathe.",
        "Today\u{2019}s devotion is ready when you are. No rush.",
    ]
}
