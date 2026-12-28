import SwiftUI
import Supabase

/// app/journey/page.tsx: clean time, reading streak with grace days, metrics, progress through
/// the book, and badges.
struct JourneyView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var path = NavigationPath()
    @State private var ready = false
    @State private var reads: [String] = []
    @State private var readDevotions: Set<String> = []
    @State private var bookDays = 0
    @State private var totalDevotions = 365
    @State private var noteCount = 0
    @State private var groupCount = 0
    @State private var checkinStreak = 0
    @State private var checkinTotal = 0

    private var profile: Profile? { session.profile }
    private var today: String { Dates.localDateString() }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    if !ready {
                        ForEach([160, 180, 80, 60], id: \.self) { h in
                            RoundedRectangle(cornerRadius: 18).fill(palette.card).frame(height: CGFloat(h))
                        }
                    } else {
                        cleanCard
                        streakCard
                        metrics
                        bookCard
                        badgeGrid
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background { AppBackground() }
            .navigationTitle("Your journey")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: BrowseRoute()) { Label("Calendar", systemImage: "calendar") }
                }
            }
            .navigationDestination(for: ReaderRoute.self) { r in ReaderView(route: r) }
            .navigationDestination(for: BrowseRoute.self) { _ in BrowseView(reads: readDevotions) }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    // MARK: - Clean time

    @ViewBuilder
    private var cleanCard: some View {
        if let clean = profile?.cleanDate {
            let days = CleanTime.daysClean(clean, today: today)
            let next = CleanTime.next(clean, today: today)
            let saved = profile?.dailySpend.map { Int((Double(days) * $0).rounded()) }
            NavigationLink { ProfileEditView() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Eyebrow(text: "Clean since \(CleanTime.since(clean))", color: .white.opacity(0.7))
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(days.formatted()).font(.serif(44)).monospacedDigit()
                                Text("days").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.7))
                            }
                            Text(CleanTime.breakdown(clean, today: today)).font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                        if let saved, saved > 0 {
                            VStack(alignment: .trailing, spacing: 3) {
                                Eyebrow(text: "Saved", color: .white.opacity(0.7))
                                Text("$\(saved.formatted())").font(.serif(22)).monospacedDigit()
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(CleanTime.badges, id: \.days) { b in
                            let hit = days >= b.days
                            Text(b.label).font(.system(size: 9, weight: .bold))
                                .frame(width: 26, height: 26)
                                .foregroundStyle(hit ? Color(hex: 0x1E2A3A) : .white.opacity(0.7))
                                .background(hit ? Palette.light.gold : .clear, in: .circle)
                                .overlay { if !hit { Circle().strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [3])) } }
                        }
                        Spacer(minLength: 4)
                        if let next {
                            Text("\(next.daysAway) \(next.daysAway == 1 ? "day" : "days") to \(next.label)")
                                .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Palette.light.gold)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 16)
                .background {
                    ZStack(alignment: .bottomTrailing) {
                        palette.navy
                        Circle().fill(Palette.light.gold.opacity(0.14)).frame(width: 180).offset(x: 30, y: 90)
                        Circle().fill(Palette.light.gold.opacity(0.2)).frame(width: 104).offset(x: -8, y: 52)
                    }
                    .clipShape(.rect(cornerRadius: 18))
                }
            }
            .buttonStyle(.plain)
        } else if profile?.inRecovery ?? true {
            NavigationLink { ProfileEditView() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add your clean date").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                        Text("Count your days and mark the milestones. Never shared.").font(.caption).foregroundStyle(palette.muted)
                    }
                    Spacer()
                    Text("Add").font(.caption.weight(.semibold)).foregroundStyle(palette.link)
                }
                .padding(.horizontal, 18).padding(.vertical, 16)
                .background(palette.card, in: .rect(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4])))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Streak

    private var streakCard: some View {
        let grace = profile?.graceDaysUsed ?? []
        let readSet = Set(reads), graceSet = Set(grace)
        let current = Streaks.current(reads: reads, graceDays: grace, today: today)
        let best = max(current, Streaks.longest(reads: reads, graceDays: grace))
        let freezes = profile?.streakFreezes ?? 0
        let week = Streaks.week(today)
        let run = Streaks.readsInRun(readSet, today: today)
        let nextGraceAt = run > 0 ? Int((Double(run + 1) / 7).rounded(.up)) * 7 : 7
        let graceThisWeek = week.first { graceSet.contains($0) && !readSet.contains($0) }
        let footer: String = {
            if let g = graceThisWeek {
                let (y, m, d) = Dates.parts(g)
                let name = Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!.formatted(.dateTime.weekday(.wide))
                return "\(name) used your grace day. You earn another at \(nextGraceAt) days."
            }
            if readSet.contains(today) {
                return freezes < Grace.maxBanked ? "Today counted. You earn a grace day at \(nextGraceAt) days." : "Today counted. Two grace days banked, the most you can hold."
            }
            return "Today is still open."
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Eyebrow(text: "Reading streak", color: palette.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(current)").font(.serif(34)).foregroundStyle(palette.ink).monospacedDigit()
                        Text(current == 1 ? "day" : "days").font(.subheadline.weight(.medium)).foregroundStyle(palette.muted)
                    }
                }
                Spacer()
                stat("Best", "\(best)", palette.ink)
                stat("Grace", "\(freezes)", palette.accent).padding(.leading, 14)
            }
            if freezes > 0 {
                HStack(spacing: 10) {
                    Image(systemName: "star.fill").foregroundStyle(palette.gold)
                    Text("\(Text("\(freezes) grace \(freezes == 1 ? "day" : "days") saved.").fontWeight(.semibold)) Miss a day and it\u{2019}s used for you. You earn one every 7 days.")
                        .font(.caption).foregroundStyle(palette.ink)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.gold.opacity(0.1), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.gold.opacity(0.35)))
            }
            HStack(spacing: 0) {
                ForEach(Array(week.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 4) {
                        Text(["M", "T", "W", "T", "F", "S", "S"][i])
                            .font(.system(size: 10, weight: d == today ? .semibold : .regular))
                            .foregroundStyle(d == today ? palette.ink : palette.muted)
                        dayDot(d, read: readSet.contains(d), grace: !readSet.contains(d) && graceSet.contains(d))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text(footer).font(.caption2).foregroundStyle(palette.muted)
        }
        .padding(16)
        .cardSurface(radius: 16)
    }

    @ViewBuilder
    private func dayDot(_ d: String, read: Bool, grace: Bool) -> some View {
        if read {
            Circle().fill(palette.accent).frame(width: 26, height: 26)
        } else if grace {
            Circle().strokeBorder(palette.accent, style: StrokeStyle(lineWidth: 2, dash: [3])).frame(width: 26, height: 26)
                .overlay(Text("G").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.accent))
        } else if d == today {
            Circle().strokeBorder(palette.accent, lineWidth: 2).frame(width: 26, height: 26)
        } else {
            Circle().fill(d > today ? .clear : palette.ground).frame(width: 26, height: 26)
                .overlay(Circle().stroke(d > today ? palette.line : palette.lineStrong))
        }
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            Eyebrow(text: label, color: palette.muted)
            Text(value).font(.serif(20)).foregroundStyle(color)
        }
    }

    // MARK: - Metrics, book, badges

    private var metrics: some View {
        let year = Dates.bookToday().year
        let items = [
            (reads.filter { $0.hasPrefix("\(year)-") }.count, "days read\nthis year"),
            (Streaks.perfectWeeks(reads), "perfect\nweeks"),
            (checkinStreak, "check-ins\nin a row"),
        ]
        return HStack(spacing: 10) {
            ForEach(items, id: \.1) { n, label in
                VStack(spacing: 2) {
                    Text("\(n)").font(.serif(22)).foregroundStyle(palette.ink).monospacedDigit()
                    Text(label).font(.system(size: 10.5)).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(12)
                .cardSurface(radius: 14)
            }
        }
    }

    private var bookCard: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Through the book").foregroundStyle(palette.muted)
                Spacer()
                Text("\(bookDays) / \(totalDevotions)").fontWeight(.semibold).foregroundStyle(palette.ink).monospacedDigit()
            }
            .font(.caption)
            ProgressBar(value: Double(bookDays) / Double(max(1, totalDevotions)), tint: palette.link)
        }
        .padding(16)
        .cardSurface(radius: 14)
    }

    private var badgeGrid: some View {
        let grace = profile?.graceDaysUsed ?? []
        let longest = max(Streaks.longest(reads: reads, graceDays: grace), Streaks.current(reads: reads, graceDays: grace, today: today))
        let clean = profile?.cleanDate.map { CleanTime.daysClean($0, today: today) } ?? 0
        let badges: [(String, String, Bool)] = [
            ("First day", "sunrise.fill", !reads.isEmpty),
            ("First note", "note.text", noteCount > 0),
            ("Joined a group", "person.2.fill", groupCount > 0),
            ("7-day streak", "sun.max.fill", longest >= 7),
            ("30-day streak", "star.fill", longest >= 30),
            ("Perfect week", "checkmark", Streaks.perfectWeeks(reads) >= 1),
            ("100 days read", "book.fill", bookDays >= 100),
            ("First check-in", "heart.fill", checkinTotal > 0),
            ("7 check-ins", "heart.circle.fill", checkinStreak >= 7),
            ("30 days clean", "star.fill", clean >= 30),
            ("90 days clean", "star.fill", clean >= 90),
            ("1 year clean", "star.fill", clean >= 365),
        ]
        let memberSince = session.user.map { $0.createdAt.formatted(.dateTime.month(.wide).year()) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Eyebrow(text: "Badges · \(badges.filter(\.2).count) of \(badges.count)", color: palette.muted)
                Spacer()
                if let memberSince { Text("Member since \(memberSince)").font(.caption).foregroundStyle(palette.muted) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                ForEach(badges, id: \.0) { label, icon, earned in
                    VStack(spacing: 6) {
                        // Not earned yet: the outline icon at full strength on a quiet disc (a goal, not a ghost).
                        Image(systemName: earned ? icon : icon.replacingOccurrences(of: ".fill", with: ""))
                            .font(.system(size: 20, weight: earned ? .regular : .medium))
                            .foregroundStyle(earned ? (palette.isDark ? palette.gold : Color(hex: 0x8A6618)) : palette.muted)
                            .frame(width: 52, height: 52)
                            .background(earned ? palette.gold.opacity(palette.isDark ? 0.22 : 0.26) : (palette.isDark ? Color.white.opacity(0.06) : Palette.light.ground), in: .circle)
                            .overlay {
                                if earned { Circle().stroke(Color(hex: 0xC9A046), lineWidth: 1.5) }
                                else { Circle().strokeBorder(palette.muted.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])) }
                            }
                        Text(label).font(.system(size: 11, weight: earned ? .semibold : .medium)).multilineTextAlignment(.center)
                            .foregroundStyle(earned ? palette.ink : palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(label), \(earned ? "earned" : "not yet earned")")
                }
            }
        }
        .padding(16)
        .cardSurface()
    }

    // MARK: - Data

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        async let readsRes: [ReadRow]? = try? supabase.from("devotion_reads").select("read_on, month, day").eq("user_id", value: uid)
            .order("read_on", ascending: false).limit(2000).execute().value
        async let devCount = try? supabase.from("devotions").select("id", head: true, count: .exact).eq("published", value: true).execute().count
        async let notes = try? supabase.from("devotion_notes").select("id", head: true, count: .exact).eq("user_id", value: uid).execute().count
        async let groups = try? supabase.from("group_members").select("group_id", head: true, count: .exact).eq("user_id", value: uid).execute().count
        // check_ins arrives with migration 0003.
        struct CiRow: Decodable { let checkin_date: String }
        async let ci: [CiRow]? = try? supabase.from("check_ins").select("checkin_date").eq("user_id", value: uid)
            .order("checkin_date", ascending: false).limit(400).execute().value
        async let refreshed: Void = session.loadProfile()

        let rows = await readsRes ?? []
        reads = rows.streakDates
        readDevotions = rows.devotionsRead(year: Dates.bookToday().year)
        bookDays = Set(rows.map { "\($0.month ?? 0)-\($0.day ?? 0)" }).count
        totalDevotions = (await devCount ?? nil) ?? 365
        noteCount = (await notes ?? nil) ?? 0
        groupCount = (await groups ?? nil) ?? 0
        let dates = Set((await ci ?? []).map(\.checkin_date))
        checkinTotal = dates.count
        checkinStreak = Streaks.readsInRun(dates, today: today)
        await refreshed
        ready = true
    }
}

/// Opens BrowseView as a navigation value, like every other screen in these stacks.
struct BrowseRoute: Hashable {}

/// app/browse: the book as a calendar. Read days are filled; tap any day to read it.
struct BrowseView: View {
    let reads: Set<String>
    @Environment(\.palette) private var palette
    @State private var month = Dates.bookToday().month

    var body: some View {
        let year = Dates.bookToday().year
        let t = Dates.bookToday()
        let firstWeekday = Calendar.current.component(.weekday, from: Calendar.current.date(from: DateComponents(year: year, month: month, day: 1))!)
        let count = Calendar.current.range(of: .day, in: .month, for: Calendar.current.date(from: DateComponents(year: year, month: month, day: 1))!)!.count
        let lead = (firstWeekday + 5) % 7
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { month = month == 1 ? 12 : month - 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("Previous month")
                    Spacer()
                    Text(monthNames[month - 1]).font(.serif(22)).foregroundStyle(palette.ink)
                    Spacer()
                    Button { month = month == 12 ? 1 : month + 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("Next month")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                    // Weekday labels and leading blanks get their own ids so they never collide with day numbers.
                    ForEach(100..<107, id: \.self) { i in
                        Text(["M", "T", "W", "T", "F", "S", "S"][i - 100]).font(.caption2).foregroundStyle(palette.muted)
                    }
                    ForEach(Array(repeating: 0, count: lead).indices.map { -1 - $0 }, id: \.self) { _ in
                        Color.clear.frame(height: 40)
                    }
                    ForEach(1...count, id: \.self) { d in
                        let read = reads.contains(Dates.ymd(year, month, d))
                        let isToday = month == t.month && d == t.day
                        NavigationLink(value: ReaderRoute(month: month, day: d, isToday: isToday)) {
                            Text("\(d)").font(.subheadline.weight(isToday ? .bold : .regular))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(read ? .white : palette.ink)
                                .background(read ? palette.accent : palette.card, in: .rect(cornerRadius: 10))
                                .overlay { if isToday { RoundedRectangle(cornerRadius: 10).stroke(palette.accent, lineWidth: 2) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(monthNames[month - 1]) \(d)\(read ? ", read" : "")")
                    }
                }
                Text("Filled days are ones you read this year. Any day of the book is open to read.")
                    .font(.caption).foregroundStyle(palette.muted)
                    .readableOnPhoto()
            }
            .padding(18)
        }
        .background { AppBackground() }
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
    }
}
