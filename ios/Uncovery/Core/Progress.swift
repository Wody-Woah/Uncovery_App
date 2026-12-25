import Foundation

/// Ports of lib/streaks.ts (current run) and lib/cleanTime.ts (next milestone).
nonisolated enum Streaks {
    /// Reads and grace days are ET YYYY-MM-DD strings. Today unread does not break the run.
    static func current(reads: [String], graceDays: [String], today: String) -> Int {
        let covered = Set(reads + graceDays)
        var cursor: String
        if covered.contains(today) { cursor = today }
        else if covered.contains(Dates.addDays(today, -1)) { cursor = Dates.addDays(today, -1) }
        else { return 0 }
        var run = 0
        while covered.contains(cursor) {
            run += 1
            cursor = Dates.addDays(cursor, -1)
        }
        return run
    }
}

nonisolated enum CleanTime {
    struct Milestone { let days: Int; let label: String }

    static func daysClean(_ cleanDate: String, today: String) -> Int {
        max(0, Dates.daysBetween(cleanDate, today))
    }

    /// 1, 7, 30, 60, 90 days, then calendar months 6–11, then yearly.
    static func points(_ cleanDate: String) -> [Milestone] {
        var pts: [Milestone] = [
            .init(days: 1, label: "1 day"), .init(days: 7, label: "1 week"),
            .init(days: 30, label: "30 days"), .init(days: 60, label: "60 days"),
            .init(days: 90, label: "90 days"),
        ]
        let (y, m, d) = Dates.parts(cleanDate)
        for k in 6...11 {
            pts.append(.init(days: daysClean(cleanDate, today: Dates.rolled(year: y, month: m + k, day: d)), label: "\(k) months"))
        }
        for k in 1...30 {
            pts.append(.init(days: daysClean(cleanDate, today: Dates.rolled(year: y + k, month: m, day: d)), label: k == 1 ? "1 year" : "\(k) years"))
        }
        return pts
    }

    static func next(_ cleanDate: String, today: String) -> (label: String, daysAway: Int)? {
        let now = daysClean(cleanDate, today: today)
        guard let n = points(cleanDate).first(where: { $0.days > now }) else { return nil }
        return (n.label, n.days - now)
    }

    static func since(_ cleanDate: String) -> String {
        let (y, m, d) = Dates.parts(cleanDate)
        let date = Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) ?? .now
        return date.formatted(.dateTime.month(.wide).day())
    }
}

nonisolated enum Reading {
    /// ~200 words per minute, never below 1.
    static func minutes(_ text: String) -> Int {
        max(1, Int((Double(text.split(whereSeparator: \.isWhitespace).count) / 200).rounded()))
    }

    /// Paragraphs split on blank lines; single newlines are soft breaks.
    static func paragraphs(_ body: String) -> [String] {
        body.components(separatedBy: "\n")
            .split(whereSeparator: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            .map { $0.joined(separator: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
