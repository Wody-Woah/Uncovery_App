import Foundation
import Supabase

/// The published book and month themes kept on the phone, so Today and the reader still work
/// with no signal. The network stays the source of truth: screens use the cache only when a
/// fetch fails. Refreshed in the background at most once a day.
enum DevotionCache {
    private nonisolated struct Book: Codable, Sendable {
        var devotions: [Devotion]
        var themes: [Int: String]
    }

    private nonisolated struct ThemeRow: Decodable, Sendable { let month: Int; let theme_title: String? }

    private static let refreshedKey = "devotion_cache_refreshed"
    private static var memory: Book?

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("devotion-cache.json")
    }

    private static func book() -> Book? {
        if let memory { return memory }
        guard let data = try? Data(contentsOf: fileURL), let b = try? JSONDecoder().decode(Book.self, from: data) else { return nil }
        memory = b
        return b
    }

    static func devotion(month: Int, day: Int) -> Devotion? {
        book()?.devotions.first { $0.month == month && $0.day == day }
    }

    static func themeTitle(month: Int) -> String? { book()?.themes[month] }

    /// Downloads the whole published book once a day (about 1 MB). Silent on failure.
    static func refreshIfNeeded() async {
        let today = Dates.localDateString()
        guard UserDefaults.standard.string(forKey: refreshedKey) != today || book() == nil else { return }
        let client = supabase
        guard let devs: [Devotion] = try? await client.from("devotions").select()
            .eq("published", value: true).limit(1000).execute().value, !devs.isEmpty else { return }
        let rows: [ThemeRow] = (try? await client.from("month_themes").select("month, theme_title").execute().value) ?? []
        var themes: [Int: String] = [:]
        for r in rows { if let t = r.theme_title { themes[r.month] = t } }
        let b = Book(devotions: devs, themes: themes)
        guard let data = try? JSONEncoder().encode(b) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: fileURL, options: .atomic)) != nil else { return }
        memory = b
        UserDefaults.standard.set(today, forKey: refreshedKey)
    }
}
