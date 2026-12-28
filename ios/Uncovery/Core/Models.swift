import Foundation

nonisolated struct Devotion: Decodable, Sendable, Hashable {
    let id: String
    let title: String
    let verseReference: String
    let verseText: String?
    let body: String
    let prayer: String?
    let month: Int
    let day: Int

    enum CodingKeys: String, CodingKey {
        case id, title, body, prayer, month, day
        case verseReference = "verse_reference"
        case verseText = "verse_text"
    }
}

/// Columns added by the redesign migrations are optional so the app still works before they run.
nonisolated struct Profile: Decodable, Sendable {
    let id: String
    let displayName: String?
    let avatarUrl: String?
    let cleanDate: String?
    let intent: String?
    let themeMode: String?
    let graceDaysUsed: [String]?
    let streakFreezes: Int?
    let graceAwardedOn: String?
    let dailySpend: Double?
    let bio: String?
    let reminderHour: Int?

    enum CodingKeys: String, CodingKey {
        case id, intent, bio
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case cleanDate = "clean_date"
        case themeMode = "theme_mode"
        case graceDaysUsed = "grace_days_used"
        case streakFreezes = "streak_freezes"
        case graceAwardedOn = "grace_awarded_on"
        case dailySpend = "daily_spend"
        case reminderHour = "reminder_hour"
    }

    /// Recovery features show for people in recovery, and for anyone who has not said otherwise.
    var inRecovery: Bool { cleanDate != nil || intent == nil || intent == "recovery" }

    var firstName: String { (displayName ?? "").split(separator: " ").first.map(String.init) ?? "" }
}

nonisolated struct ReadRow: Decodable, Sendable {
    let read_on: String
    var month: Int?
    var day: Int?
    /// That date's own devotion, read on that date. Only these count toward the streak:
    /// reading another day adds to the book total but never fills or protects a streak day.
    var onTime: Bool {
        guard let month, let day else { return true }
        let (_, m, d) = Dates.parts(read_on)
        return m == month && d == day
    }
}

nonisolated extension Array where Element == ReadRow {
    /// Dates that count toward the streak.
    var streakDates: [String] { filter(\.onTime).map(\.read_on) }
    /// Devotions read this year as their own dates (YYYY-MM-DD), for the calendar.
    func devotionsRead(year: Int) -> Set<String> {
        Set(filter { $0.read_on.hasPrefix("\(year)-") }.compactMap { r in
            r.month.flatMap { m in r.day.map { Dates.ymd(year, m, $0) } }
        })
    }
}
nonisolated struct ThemeTitleRow: Decodable, Sendable { let theme_title: String? }
nonisolated struct HighlightRow: Decodable, Sendable { let id: String; let selected_text: String? }
nonisolated struct ExistsRow: Decodable, Sendable { let month: Int }

let monthNames = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
