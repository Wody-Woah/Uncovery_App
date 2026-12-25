import Foundation
import Supabase

/// Ports of the rest of lib/streaks.ts, lib/grace.ts and lib/cleanTime.ts.
nonisolated extension Streaks {
    static func longest(reads: [String], graceDays: [String]) -> Int {
        let sorted = Set(reads + graceDays).sorted()
        var best = 0, run = 0
        var prev: String?
        for d in sorted {
            run = (prev.map { Dates.daysBetween($0, d) == 1 } ?? false) ? run + 1 : 1
            best = max(best, run)
            prev = d
        }
        return best
    }

    /// Monday..Sunday of the week containing `today`.
    static func week(_ today: String) -> [String] {
        let (y, m, d) = Dates.parts(today)
        let date = Dates.calendar(TimeZone(identifier: "UTC")!).date(from: DateComponents(year: y, month: m, day: d))!
        let weekday = Dates.calendar(TimeZone(identifier: "UTC")!).component(.weekday, from: date) // 1 = Sunday
        let monday = Dates.addDays(today, -((weekday + 5) % 7))
        return (0..<7).map { Dates.addDays(monday, $0) }
    }

    /// Complete Mon–Sun weeks in which every day was read.
    static func perfectWeeks(_ reads: [String]) -> Int {
        let set = Set(reads)
        let mondays = Set(reads.map { week($0)[0] })
        return mondays.filter { m in (0..<7).allSatisfy { set.contains(Dates.addDays(m, $0)) } }.count
    }

    static func readsInRun(_ reads: Set<String>, today: String) -> Int {
        var n = 0
        var c = reads.contains(today) ? today : Dates.addDays(today, -1)
        while reads.contains(c) { n += 1; c = Dates.addDays(c, -1) }
        return n
    }
}

/// Grace days: earn one per 7 consecutive read days (bank up to 2); a banked one covers a missed
/// yesterday so the streak survives. State lives on the profile so every device agrees.
enum Grace {
    static let earnEvery = 7
    static let maxBanked = 2

    nonisolated struct Result: Sendable { let banked: Int; let graceDays: [String]; let spentOn: String? }

    static func apply(userId: String, reads: [String], profile: Profile?, today: String) async -> Result {
        var bank = profile?.streakFreezes ?? 0
        var graceDays = profile?.graceDaysUsed ?? []
        var awardedOn = profile?.graceAwardedOn
        var spentOn: String?

        let covered = Set(reads + graceDays)
        let yesterday = Dates.addDays(today, -1)
        if bank > 0 && !covered.contains(yesterday) && covered.contains(Dates.addDays(today, -2)) {
            bank -= 1
            graceDays.append(yesterday)
            spentOn = yesterday
        }

        let readSet = Set(reads)
        if readSet.contains(today) && awardedOn != today && bank < maxBanked {
            let run = Streaks.readsInRun(readSet, today: today)
            if run > 0 && run % earnEvery == 0 {
                bank += 1
                awardedOn = today
            }
        }

        if bank != (profile?.streakFreezes ?? 0) || spentOn != nil || awardedOn != profile?.graceAwardedOn {
            _ = try? await supabase.from("profiles").update([
                "streak_freezes": AnyJSON.integer(bank),
                "grace_days_used": .array(graceDays.map(AnyJSON.string)),
                "grace_awarded_on": awardedOn.map(AnyJSON.string) ?? .null,
                "updated_at": .string(ISODate.now()),
            ]).eq("id", value: userId).execute()
        }
        return Result(banked: bank, graceDays: graceDays, spentOn: spentOn)
    }
}

nonisolated extension CleanTime {
    static let badges: [(days: Int, label: String)] = [(1, "1"), (7, "7"), (30, "30"), (60, "60"), (90, "90"), (180, "180"), (365, "1y")]

    /// "1 year, 2 months, 1 week, 3 days" on the local calendar.
    static func breakdown(_ cleanDate: String, today: String) -> String {
        let (cy, cm, cd) = Dates.parts(cleanDate)
        let (ty, tm, td) = Dates.parts(today)
        var years = ty - cy, months = tm - cm, days = td - cd
        if days < 0 {
            months -= 1
            // Days in the month before `today`'s month.
            days += Dates.daysBetween(Dates.rolled(year: ty, month: tm - 1, day: 1), Dates.rolled(year: ty, month: tm, day: 1))
        }
        if months < 0 { years -= 1; months += 12 }
        let weeks = days / 7
        days -= weeks * 7
        func unit(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
        var parts: [String] = []
        if years > 0 { parts.append(unit(years, "year")) }
        parts += [unit(months, "month"), unit(weeks, "week"), unit(days, "day")]
        return parts.joined(separator: ", ")
    }

    /// The milestone reached exactly today, if any.
    static func today(_ cleanDate: String, today: String) -> Milestone? {
        let n = daysClean(cleanDate, today: today)
        guard n > 0 else { return nil }
        return points(cleanDate).first { $0.days == n }
    }

    static func verse(for days: Int) -> (text: String, reference: String) {
        switch days {
        case ...1: ("Wake up, sleeper, rise from the dead, and Christ will shine on you.", "Ephesians 5:14")
        case ...7: ("The path of the righteous is like the morning sun, shining ever brighter till the full light of day.", "Proverbs 4:18")
        case ...30: ("Blessed is the one whose roots go down deep into the water.", "Jeremiah 17:7-8")
        case ...90: ("Be transformed by the renewing of your mind.", "Romans 12:2")
        case ...364: ("He brought me out into a spacious place; he rescued me because he delighted in me.", "Psalm 18:19")
        default: ("If anyone is in Christ, the new creation has come.", "2 Corinthians 5:17")
        }
    }
}

nonisolated struct Verse: Decodable, Sendable, Hashable { let reference: String; let text: String }

let fallbackVerses: [Verse] = [
    .init(reference: "Psalm 34:18", text: "The Lord is close to the brokenhearted and saves those who are crushed in spirit."),
    .init(reference: "Isaiah 41:10", text: "So do not fear, for I am with you; do not be dismayed, for I am your God. I will strengthen you and help you."),
    .init(reference: "Matthew 11:28", text: "Come to me, all you who are weary and burdened, and I will give you rest."),
    .init(reference: "1 Corinthians 10:13", text: "God is faithful; he will not let you be tempted beyond what you can bear. But when you are tempted, he will also provide a way out."),
]

nonisolated struct Mood: Sendable { let value: Int; let label: String; let color: UInt32 }
let moods: [Mood] = [
    .init(value: 1, label: "Rough", color: 0xB26A5C), .init(value: 2, label: "Low", color: 0xC98A5E),
    .init(value: 3, label: "Okay", color: 0xE0B35A), .init(value: 4, label: "Good", color: 0x8FB38A),
    .init(value: 5, label: "Strong", color: 0x6FA3C7),
]

nonisolated struct CheckIn: Decodable, Sendable, Identifiable {
    let checkinDate: String
    let stayedClean: Bool?
    let mood: Int
    let gratitude: String?
    let note: String?
    var id: String { checkinDate }

    enum CodingKeys: String, CodingKey {
        case mood, gratitude, note
        case checkinDate = "checkin_date"
        case stayedClean = "stayed_clean"
    }
}

nonisolated struct JournalNote: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let month: Int
    let day: Int
    var note: String?
    let selectedText: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, month, day, note
        case selectedText = "selected_text"
        case createdAt = "created_at"
    }
}

/// user_flags reads and writes (lib/userFlags.ts).
enum UserFlags {
    nonisolated struct Row: Decodable, Sendable {
        let has_seen_onboarding: Bool?
        let shown_clean_milestones: [Int]?
        let read_update_ids: [String]?
    }

    static func get(_ uid: String) async -> Row? {
        try? await supabase.from("user_flags").select("has_seen_onboarding, shown_clean_milestones, read_update_ids")
            .eq("user_id", value: uid).limit(1).single().execute().value
    }

    static func set(_ uid: String, _ fields: [String: AnyJSON]) async {
        var row = fields
        row["user_id"] = .string(uid)
        _ = try? await supabase.from("user_flags").upsert(row, onConflict: "user_id").execute()
    }
}
