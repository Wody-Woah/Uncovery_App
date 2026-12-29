import Foundation

/// Everything runs on the person's own local day: which devotion is "today", reading streaks,
/// clean time, journal dates, check-ins. (The web app still uses Eastern Time for the book day,
/// so someone west of Eastern saw tomorrow's devotion late at night; iOS does not.)
nonisolated enum Dates {
    static func calendar(_ tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    /// Today's devotion day, on the phone's local calendar.
    static func bookToday(_ now: Date = .now) -> (year: Int, month: Int, day: Int) {
        let c = calendar(.current).dateComponents([.year, .month, .day], from: now)
        return (c.year!, c.month!, c.day!)
    }

    static func localDateString(_ d: Date = .now) -> String {
        let c = calendar(.current).dateComponents([.year, .month, .day], from: d)
        return ymd(c.year!, c.month!, c.day!)
    }

    /// The day an evening check-in belongs to: the evening runs until 5 AM, so closing the day
    /// at 1 AM still closes the day before.
    static func checkInDay(_ now: Date = .now) -> String {
        let h = calendar(.current).component(.hour, from: now)
        let d = localDateString(now)
        return h < 5 ? addDays(d, -1) : d
    }

    static func ymd(_ y: Int, _ m: Int, _ d: Int) -> String {
        String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func parts(_ s: String) -> (Int, Int, Int) {
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : (1970, 1, 1)
    }

    /// Day number on a UTC calendar so DST never shifts the math.
    private static func dayNumber(_ s: String) -> Int {
        let (y, m, d) = parts(s)
        let date = calendar(TimeZone(identifier: "UTC")!).date(from: DateComponents(year: y, month: m, day: d))!
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    /// Whole days between two YYYY-MM-DD strings (b - a).
    static func daysBetween(_ a: String, _ b: String) -> Int { dayNumber(b) - dayNumber(a) }

    static func addDays(_ s: String, _ n: Int) -> String {
        let (y, m, d) = parts(s)
        let c = calendar(TimeZone(identifier: "UTC")!)
        let date = c.date(from: DateComponents(year: y, month: m, day: d + n))!
        let r = c.dateComponents([.year, .month, .day], from: date)
        return ymd(r.year!, r.month!, r.day!)
    }

    /// Like JS `new Date(y, m, d)`: out-of-range parts roll over.
    static func rolled(year: Int, month: Int, day: Int) -> String {
        let c = calendar(TimeZone(identifier: "UTC")!)
        let date = c.date(from: DateComponents(year: year, month: month, day: day))!
        let r = c.dateComponents([.year, .month, .day], from: date)
        return ymd(r.year!, r.month!, r.day!)
    }

    /// 1-based day on the book's 365-day calendar (Feb 29 counts as day 60).
    static func dayOfYear(month: Int, day: Int) -> Int {
        if month == 2 && day == 29 { return 60 }
        return daysBetween("2025-01-01", ymd(2025, month, day)) + 1
    }

    static func longDate(_ d: Date = .now) -> String {
        d.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    static func greeting(hour: Int) -> String {
        hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening"
    }
}
