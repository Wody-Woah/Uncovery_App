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

nonisolated struct ReadRow: Decodable, Sendable { let read_on: String }
nonisolated struct ThemeTitleRow: Decodable, Sendable { let theme_title: String? }
nonisolated struct HighlightRow: Decodable, Sendable { let id: String; let selected_text: String? }
nonisolated struct ExistsRow: Decodable, Sendable { let month: Int }

let monthNames = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
