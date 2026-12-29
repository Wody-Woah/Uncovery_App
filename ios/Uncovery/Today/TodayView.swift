import SwiftUI
import Supabase
import StoreKit

struct ReaderRoute: Hashable {
    let month: Int
    let day: Int
    /// Today's devotion: reading it counts toward the streak.
    let isToday: Bool
    /// Start reading aloud on arrival (Today's Listen button).
    var listen = false
}

struct MilestoneItem: Identifiable {
    let m: CleanTime.Milestone
    var id: Int { m.days }
}

struct GroupActivity {
    let id: String
    let name: String
    let memberCount: Int
    let readers: [MiniProfile]
    let last: String?
}

nonisolated struct DevotionPreview: Decodable, Sendable {
    let title: String
    let verse_reference: String
    let body: String
}

/// Home (`/today`) phase 1 slice: greeting, today's devotion, streak and clean-time tiles.
/// Group activity, the support strip, the evening check-in and From George join in later phases.
struct TodayView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var path = NavigationPath()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @State private var loaded = false
    /// The local day the page was last loaded for; coming back on a new day reloads it.
    @State private var loadedDay = ""
    @State private var devotion: DevotionPreview?
    @State private var themeTitle: String?
    @State private var reads: [String] = []
    /// Devotions read this year by their own date, so the calendar fills the days actually read.
    @State private var readDevotions: Set<String> = []
    @State private var activity: GroupActivity?
    @State private var update: AuthorUpdate?
    @State private var updateIsNew = false
    @State private var showCrisis = false
    @State private var showCheckIn = false
    @State private var checkedInToday = true
    @State private var milestone: CleanTime.Milestone?
    @State private var streakMilestone: StreakMilestone?
    @State private var streakStart: String?
    /// A clean-time milestone waiting for the streak celebration to close.
    @State private var pendingClean: CleanTime.Milestone?
    @State private var inbox = PartnerInbox()
    @Environment(\.openURL) private var openURL
    /// One-time introduction to listening for people who onboarded before voices existed.
    @AppStorage("uncovery_listen_intro_seen") private var listenIntroSeen = false

    private var et: (year: Int, month: Int, day: Int) { Dates.bookToday() }
    private var today: String { Dates.localDateString() }
    private var readToday: Bool { reads.contains(today) }
    private var streak: Int {
        Streaks.current(reads: reads, graceDays: session.profile?.graceDaysUsed ?? [], today: today)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if !loaded {
                        skeleton
                    } else {
                        ForEach(inbox.alerts) { partnerAlertCard($0) }
                        if !inbox.newPickers.isEmpty { chosenCard }
                        if let devotion {
                            if readToday { readCard(devotion) } else { heroCard(devotion) }
                        } else {
                            emptyCard
                        }
                        otherDayRow
                        if !listenIntroSeen { listenIntroCard }
                        if (isEvening && !checkedInToday) || Self.showcaseCheckIn { checkInCard }
                        tiles
                        supportStrip
                        groupRow
                        if let update { georgeCard(update) }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background { DawnBackdrop() }
            .refreshable { await load() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, loaded, loadedDay != Dates.localDateString() { Task { await load() } }
            }
            .task {
                if !loaded { await load() }
                #if DEBUG
                // Lets screenshots reach the reader from the command line: launch with -openReader.
                // Screenshots of the streak celebration: launch with -showStreakMilestone.
                if ProcessInfo.processInfo.arguments.contains("-showStreakMilestone") {
                    streakMilestone = StreakMilestone.all.first { $0.days == 7 }
                }
                if ProcessInfo.processInfo.arguments.contains("-openReader"), path.isEmpty {
                    path.append(ReaderRoute(month: et.month, day: et.day, isToday: true))
                }
                #endif
            }
            .fullScreenCover(isPresented: $showCrisis) { SupportView() }
            .fullScreenCover(isPresented: $showCheckIn, onDismiss: { Task { await load() } }) { CheckInView() }
            .fullScreenCover(item: Binding(get: { milestone.map { MilestoneItem(m: $0) } }, set: { if $0 == nil { milestone = nil; askForReviewOnce() } })) { item in
                MilestoneView(days: item.m.days, label: item.m.label)
            }
            .fullScreenCover(item: $streakMilestone) { m in
                StreakMilestoneView(milestone: m) { closeStreakMilestone(m) }
            }
            .navigationDestination(for: ChatRoute.self) { route in
                GroupChatView(groupId: route.groupId, onLeave: { path = NavigationPath(); Task { await load() } })
            }
            .navigationDestination(for: AuthorUpdate.self) { u in
                UpdateView(update: u).task { await markUpdateRead(u.id) }
            }
            .navigationDestination(for: ReaderRoute.self) { route in
                ReaderView(route: route, onRead: { Task { await load() } })
            }
            .navigationDestination(for: BrowseRoute.self) { _ in BrowseView(reads: readDevotions) }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Sections

    /// Date eyebrow over a large greeting, the pattern Apple uses on App Store Today and Fitness.
    /// The avatar sits where the other tabs keep their toolbar button, so every tab title lines up.
    private var header: some View {
        let hour = Calendar.current.component(.hour, from: .now)
        let name = session.profile?.firstName ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center) {
                Text(Dates.longDate().uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(palette.isDark ? palette.muted : (palette.photo ? palette.ink : palette.sunrise))
                    .readableOnPhoto()
                Spacer()
                NavigationLink { ProfileEditView() } label: {
                    Avatar(url: session.profile?.avatarUrl, name: name.isEmpty ? session.user?.email : session.profile?.displayName, size: 38)
                        .overlay(Circle().stroke(palette.lineStrong, lineWidth: 1))
                }
                .accessibilityLabel("Your profile")
            }
            Text("\(Dates.greeting(hour: hour))\(name.isEmpty ? "" : ", \(name)").")
                .font(.serif(32))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func heroCard(_ d: DevotionPreview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: ReaderRoute(month: et.month, day: et.day, isToday: true)) {
                VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .frame(height: 110)
                    .background {
                        ZStack {
                            LinearGradient(colors: [Color(hex: 0x2A5280), Palette.light.navy, Color(hex: 0x162845)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            AsyncImage(url: themeImageURL(et.month)) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                            LinearGradient(colors: [Palette.light.navy.opacity(0.3), Palette.light.navy.opacity(0.5), Palette.light.navy],
                                           startPoint: .top, endPoint: .bottom)
                        }
                        // The filled photo overflows this band; it must not catch taps meant for cards above.
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .top) {
                        HStack(alignment: .top) {
                            Eyebrow(text: "Today\(themeTitle.map { " · \($0)" } ?? "")",
                                    color: .white.opacity(0.8))
                            Spacer()
                            Text("\(Reading.minutes(d.body)) min")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .glassEffect(.clear, in: .capsule)
                        }
                        .padding(16)
                    }
                    .clipped()

                    VStack(alignment: .leading, spacing: 3) {
                        Text(d.title)
                            .font(.serif(21))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                        Text(d.verse_reference)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.top, 18)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Reading or listening, side by side: listening counts the same toward the streak.
            HStack(spacing: 10) {
                NavigationLink(value: ReaderRoute(month: et.month, day: et.day, isToday: true)) {
                    HStack(spacing: 8) {
                        Text("Read")
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.light.navy)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Read today\u{2019}s devotion")
                NavigationLink(value: ReaderRoute(month: et.month, day: et.day, isToday: true, listen: true)) {
                    HStack(spacing: 8) {
                        Image(systemName: "headphones")
                        Text("Listen")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.white.opacity(0.14), in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Listen to today\u{2019}s devotion, read by \(Narrator.shared.speakingVoiceName)")
            }
            .padding(18)
        }
        .background(palette.navy)
        .clipShape(.rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.22), radius: 15, y: 10)
    }

    private var listenIntroCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "headphones")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 36, height: 36)
                .background(palette.accent.opacity(0.14), in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Prefer to listen?").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                Text("Every devotion can be read aloud to you in a natural voice. Pick the one that feels right.")
                    .font(.caption).foregroundStyle(palette.muted)
                NavigationLink {
                    VoicePickerView().onAppear { listenIntroSeen = true }
                } label: {
                    Text("Choose a voice").font(.caption.weight(.semibold)).foregroundStyle(palette.link)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button { withAnimation { listenIntroSeen = true } } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(14)
        .cardSurface(radius: 16)
    }

    private func readCard(_ d: DevotionPreview) -> some View {
        NavigationLink(value: ReaderRoute(month: et.month, day: et.day, isToday: true)) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(Palette.light.navy.opacity(0.1), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read today · \(d.title)").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text("Read it again, or revisit your note").font(.caption).foregroundStyle(Palette.light.steel)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.light.steel)
            }
            .foregroundStyle(Palette.light.navy)
            .padding(14)
            .background(Color(hex: 0xF7F1E6), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var tiles: some View {
        HStack(spacing: 12) {
            streakTile
            if let clean = session.profile?.cleanDate {
                let local = Dates.localDateString()
                let days = CleanTime.daysClean(clean, today: local)
                let next = CleanTime.next(clean, today: local)
                tile(icon: "leaf.fill", tint: palette.isDark ? palette.gold : palette.steel, label: "Days clean",
                     value: days.formatted(), unit: nil) {
                    if let next {
                        let span = max(1, days + next.daysAway)
                        ProgressBar(value: Double(days) / Double(span), tint: palette.isDark ? palette.gold : palette.steel)
                        Text("\(next.daysAway) \(next.daysAway == 1 ? "day" : "days") to \(next.label)")
                            .font(.caption.weight(.medium)).foregroundStyle(palette.muted)
                    } else {
                        Text("since \(CleanTime.since(clean))").font(.caption.weight(.medium)).foregroundStyle(palette.muted)
                    }
                }
            } else if session.profile?.intent == nil || session.profile?.intent == "recovery" {
                NavigationLink { ProfileEditView() } label: {
                    tile(icon: "leaf.fill", tint: palette.isDark ? palette.gold : palette.steel, label: "Days clean", value: "—", unit: nil) {
                        Text("Add your clean date").font(.caption.weight(.medium)).foregroundStyle(palette.link)
                    }
                }
                .buttonStyle(.plain)
            } else {
                let year = reads.filter { $0.hasPrefix("\(et.year)-") }.count
                tile(icon: "book.fill", tint: palette.steel, label: "This year", value: "\(year)", unit: nil) {
                    Text("days read").font(.caption.weight(.medium)).foregroundStyle(palette.muted)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Streak number plus the last seven days as dots, today outlined.
    private var streakTile: some View {
        let readSet = Set(reads + (session.profile?.graceDaysUsed ?? []))
        let days = (0..<7).reversed().map { Dates.addDays(today, -$0) }
        return tile(icon: "flame.fill", tint: palette.sunrise, label: "Streak",
                    value: "\(streak)", unit: streak == 1 ? "day" : "days") {
            HStack(spacing: 5) {
                ForEach(days, id: \.self) { d in
                    Circle()
                        .fill(readSet.contains(d) ? palette.sunrise : palette.steel.opacity(palette.isDark ? 0.25 : 0.15))
                        .overlay(Circle().stroke(d == today && !readSet.contains(d) ? palette.sunrise : .clear, lineWidth: 1.5))
                        .frame(width: 9, height: 9)
                }
            }
            .padding(.vertical, 3)
            Text(readToday ? "Today counted" : "Read today to keep it")
                .font(.caption.weight(.medium))
                .foregroundStyle(readToday ? palette.sunrise : palette.muted)
        }
    }

    private func tile<Footer: View>(icon: String, tint: Color, label: String, value: String, unit: String?,
                                    @ViewBuilder footer: () -> Footer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(palette.isDark ? 0.18 : 0.13), in: .circle)
                Eyebrow(text: label, color: palette.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.serif(32)).monospacedDigit()
                if let unit { Text(unit).font(.subheadline.weight(.medium)).foregroundStyle(palette.muted) }
            }
            .foregroundStyle(palette.ink)
            Spacer(minLength: 0)
            footer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .cardSurface()
    }

    /// Showcase recordings: show today as unread until it is read in this session, so the
    /// recording shows the real morning card (display only; nothing is deleted).
    static var showcaseHideRead: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-showUnread")
        #else
        false
        #endif
    }()

    /// Showcase recordings: show the evening check-in card at any hour (debug builds only).
    private static var showcaseCheckIn: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-showCheckIn")
        #else
        false
        #endif
    }

    private var isEvening: Bool {
        let h = Calendar.current.component(.hour, from: .now)
        return h >= 19 || h < 5
    }

    private var checkInCard: some View {
        Button { showCheckIn = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "moon.stars.fill").font(.title3).foregroundStyle(Palette.light.gold)
                    .frame(width: 44, height: 44).background(.white.opacity(0.12), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Close the day").font(.headline).foregroundStyle(.white)
                    Text("A 30-second evening check-in. Private.").font(.caption).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7))
            }
            .padding(16)
            .background(LinearGradient(colors: [Color(hex: 0x2A5280), Color(hex: 0x1E3A52)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    // MARK: Accountability partners

    /// Someone who chose this person as a partner asked for support.
    private func partnerAlertCard(_ a: PartnerAlert) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Avatar(url: a.from.avatarUrl, name: a.from.displayName, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(a.from.firstName) is having a hard moment").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    Text(a.kind == "safety"
                         ? "They asked you to reach out right now. A call or a message could matter tonight."
                         : "They asked their accountability partners for support. A quick message is enough.")
                        .font(.caption).foregroundStyle(palette.muted)
                }
            }
            if let phone = a.phone {
                HStack(spacing: 10) {
                    Button {
                        dismissAlert(a)
                        if let u = Partners.callURL(phone) { openURL(u) }
                    } label: {
                        Label("Call \(a.from.firstName)", systemImage: "phone.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(palette.sunrise)
                    Button {
                        dismissAlert(a)
                        if let u = Partners.textURL(phone, body: "Hey \(a.from.firstName), I got your message. I\u{2019}m here.") { openURL(u) }
                    } label: {
                        Label("Text \(a.from.firstName)", systemImage: "message.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(palette.steel)
                }
            }
            HStack(spacing: 10) {
                if let gid = a.groupId, a.phone == nil {
                    Button {
                        dismissAlert(a)
                        path.append(ChatRoute(groupId: gid))
                    } label: {
                        Text("Send a message").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(palette.sunrise)
                }
                Button {
                    dismissAlert(a)
                } label: {
                    Text("I\u{2019}ve reached out").font(.subheadline).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(14)
        .cardSurface(radius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.sunrise.opacity(0.6), lineWidth: 1.5))
        .accessibilityElement(children: .contain)
    }

    private func dismissAlert(_ a: PartnerAlert) {
        Task { await PartnerInbox.markSeen(a) }
        afterTap { inbox.alerts.removeAll { $0.id == a.id } }
    }

    /// Removes a card once the tap has finished, so the card below doesn't slide under the
    /// finger and catch the same tap (the devotion card is a link).
    private func afterTap(_ change: @escaping () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 0.25)) { change() }
        }
    }

    /// People who recently chose this person as a partner, shown once.
    private var chosenCard: some View {
        let names = inbox.newPickers.map(\.firstName)
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(palette.accent)
                    .frame(width: 36, height: 36)
                    .background(palette.accent.opacity(0.15), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(list) chose you as \(names.count == 1 ? "an accountability partner" : "accountability partners")")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    Text("If \(names.count == 1 ? "they" : "any of them") ever ask for support, you\u{2019}ll see it here at the top of Today.")
                        .font(.caption).foregroundStyle(palette.muted)
                }
            }
            HStack(spacing: 10) {
                Button {
                    PartnerInbox.acknowledge(inbox.newPickers)
                    afterTap { inbox.newPickers = [] }
                } label: {
                    Text("Got it").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(palette.steel)
                NavigationLink {
                    PartnersView()
                        .onAppear { PartnerInbox.acknowledge(inbox.newPickers) }
                        .onDisappear { inbox.newPickers = [] }
                } label: {
                    Text("Manage").font(.subheadline).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(14)
        .cardSurface(radius: 16)
    }

    private func closeStreakMilestone(_ m: StreakMilestone) {
        if let start = streakStart, let uid = session.user?.id.uuidString.lowercased() {
            StreakMilestone.markShown(m, start: start, uid: uid)
        }
        streakMilestone = nil
        if pendingClean == nil { askForReviewOnce() }
        if let next = pendingClean {
            pendingClean = nil
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                milestone = next
            }
        }
    }

    /// Apple's rating prompt, once per app version, right after a milestone is celebrated.
    /// Apple also caps how often it appears; debug builds skip it so UI tests aren't interrupted.
    private func askForReviewOnce() {
        #if !DEBUG
        let key = "review_prompted_version"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard UserDefaults.standard.string(forKey: key) != version else { return }
        UserDefaults.standard.set(version, forKey: key)
        Task {
            try? await Task.sleep(for: .seconds(1))
            requestReview()
        }
        #endif
    }

    /// Opens the book as a calendar so any day's devotion can be read, not only today's.
    private var otherDayRow: some View {
        NavigationLink(value: BrowseRoute()) {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .foregroundStyle(palette.accent)
                    .frame(width: 36, height: 36)
                    .background(palette.accent.opacity(0.14), in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read another day").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    Text("Pick any day of the year from the calendar.")
                        .font(.caption).foregroundStyle(palette.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(palette.muted)
            }
            .padding(14)
            .cardSurface(radius: 16)
        }
        .buttonStyle(.plain)
    }

    private var supportStrip: some View {
        Button { showCrisis = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(palette.sunrise)
                    .frame(width: 36, height: 36)
                    .background(palette.sunrise.opacity(0.15), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Having a hard moment?").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    Text(Calendar.current.component(.hour, from: .now) >= 19 ? "Nights are the hard part. One tap, any time." : "Reach someone who is awake right now. One tap.")
                        .font(.caption).foregroundStyle(palette.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(palette.muted)
            }
            .padding(14)
            .cardSurface(radius: 16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.sunrise.opacity(0.35)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var groupRow: some View {
        if let a = activity {
            NavigationLink(value: ChatRoute(groupId: a.id)) {
                HStack(spacing: 12) {
                    if a.readers.isEmpty {
                        Circle().strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3]))
                            .frame(width: 28, height: 28)
                            .overlay(Text("0").font(.caption2).foregroundStyle(palette.muted))
                    } else {
                        AvatarStack(people: a.readers, ring: palette.card, size: 28)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(a.name) · \(a.readers.count) of \(a.memberCount) read today")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink).lineLimit(1)
                        Text(a.last ?? "Nobody has posted yet today. Say good morning.")
                            .font(.caption).foregroundStyle(palette.muted).lineLimit(1)
                    }
                    Spacer()
                    let unread = session.unreadByGroup[a.id] ?? 0
                    if unread > 0 {
                        Text("\(unread)").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                            .background(palette.sunrise, in: .capsule)
                    }
                }
                .padding(14)
                .cardSurface(radius: 16)
            }
            .buttonStyle(.plain)
        }
    }

    private func georgeCard(_ u: AuthorUpdate) -> some View {
        NavigationLink(value: u) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Eyebrow(text: "From George", color: palette.muted)
                    Spacer()
                    if updateIsNew {
                        Text("New").font(.caption2.weight(.semibold)).foregroundStyle(palette.accent)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(palette.accent.opacity(0.15), in: .capsule)
                    }
                }
                Text(u.title).font(.serif(16, .regular)).foregroundStyle(palette.ink).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .cardSurface(radius: 16)
        }
        .buttonStyle(.plain)
    }

    private var emptyCard: some View {
        Text("No devotion for today yet.")
            .font(.subheadline)
            .foregroundStyle(palette.muted)
            .frame(maxWidth: .infinity)
            .padding(24)
            .cardSurface()
    }

    private var skeleton: some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 20).fill(palette.card).frame(height: 230)
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 16).fill(palette.card).frame(height: 96)
                RoundedRectangle(cornerRadius: 16).fill(palette.card).frame(height: 96)
            }
        }
        .redacted(reason: .placeholder)
    }

    // MARK: - Data

    private func themeImageURL(_ month: Int) -> URL? {
        try? supabase.storage.from("themes").getPublicURL(path: String(format: "month-%02d.jpg", month))
    }

    private func load() async {
        guard let userId = session.user?.id else { return }
        // Grace days and milestones read the profile; on a cold start it may not have arrived yet.
        if session.profile == nil { await session.loadProfile() }
        // Reads finished offline go up first, so the history below includes them.
        await PendingReads.flush()
        let m = et.month, d = et.day
        async let dev: DevotionPreview? = try? supabase.from("devotions")
            .select("title, verse_reference, body")
            .eq("month", value: m).eq("day", value: d).eq("published", value: true)
            .limit(1).single().execute().value
        async let theme: ThemeTitleRow? = try? supabase.from("month_themes")
            .select("theme_title").eq("month", value: m)
            .limit(1).single().execute().value
        async let readRows: [ReadRow]? = try? supabase.from("devotion_reads")
            .select("read_on, month, day").eq("user_id", value: userId)
            .order("read_on", ascending: false).limit(800)
            .execute().value
        async let box = PartnerInbox.load(userId.uuidString.lowercased())
        // Same daily-active tracking the web home does.
        Task { _ = try? await supabase.rpc("record_user_activity").execute() }

        // No signal: the copy kept on the phone, refreshed in the background once a day.
        devotion = await dev ?? DevotionCache.devotion(month: m, day: d).map {
            DevotionPreview(title: $0.title, verse_reference: $0.verseReference, body: $0.body)
        }
        themeTitle = await theme?.theme_title ?? DevotionCache.themeTitle(month: m)
        Task { await DevotionCache.refreshIfNeeded() }
        let uid = userId.uuidString.lowercased()
        let fetched = await readRows
        // Offline: the last history fetched plus reads still waiting to be sent.
        if let fetched { PendingReads.saveHistory(fetched, uid: uid) }
        let rows = (fetched ?? PendingReads.history(uid)) + PendingReads.pending(uid).map(\.row)
        let allReads = Array(Set(rows.streakDates)).sorted(by: >)
        readDevotions = rows.devotionsRead(year: et.year)
        reads = Self.showcaseHideRead ? allReads.filter { $0 != today } : allReads
        // Partner cards sit at the top: have them before the first layout, so nothing jumps.
        inbox = await box
        loaded = true
        loadedDay = Dates.localDateString()

        // Grace days: spend one on a missed yesterday, earn one every 7 reads. Only with a fresh
        // history: an offline guess must never spend one.
        if fetched != nil, let before = session.profile {
            let g = await Grace.apply(userId: uid, reads: allReads, profile: before, today: today)
            if g.banked != (before.streakFreezes ?? 0) || g.spentOn != nil { await session.loadProfile() }
        }

        // check_ins arrives with migration 0003; without it the evening card stays hidden.
        if let c = try? await supabase.from("check_ins").select("checkin_date", head: true, count: .exact)
            .eq("user_id", value: uid).eq("checkin_date", value: Dates.checkInDay()).execute().count {
            checkedInToday = c > 0
        }

        // A reading-streak milestone this run hasn't celebrated (a new run celebrates again).
        let current = streak
        if current > 0 {
            let covered = Set(reads + (session.profile?.graceDaysUsed ?? []))
            let last = covered.contains(today) ? today : Dates.addDays(today, -1)
            streakStart = Dates.addDays(last, -(current - 1))
        } else {
            streakStart = nil
        }
        if fetched != nil, streakMilestone == nil, let m = StreakMilestone.due(streak: current, start: streakStart, uid: uid) {
            streakMilestone = m
        }

        // A clean-time milestone reached today, shown once (after any streak celebration).
        if let clean = session.profile?.cleanDate, let m = CleanTime.today(clean, today: today) {
            let shown = await UserFlags.get(uid)?.shown_clean_milestones ?? []
            if !shown.contains(m.days) {
                if streakMilestone != nil { pendingClean = m } else { milestone = m }
            }
        }

        async let a: GroupActivity? = loadActivity(uid: userId.uuidString.lowercased())
        async let u: Void = loadUpdate(uid: userId.uuidString.lowercased())
        activity = await a
        await u
    }

    /// The group with the most recent message (same choice as the web home).
    private func loadActivity(uid: String) async -> GroupActivity? {
        let rows: [GroupIdRow] = (try? await supabase.from("group_members").select("group_id").eq("user_id", value: uid).execute().value) ?? []
        let ids = rows.map(\.group_id)
        guard !ids.isEmpty else { return nil }
        var lastQuery = supabase.from("group_messages").select().in("group_id", values: ids)
        if let f = AppSession.notBlocked(await session.blockedIds()) { lastQuery = lastQuery.or(f) }
        let last: GroupMessage? = try? await lastQuery.order("created_at", ascending: false).limit(1).single().execute().value
        let gid = last?.groupId ?? ids[0]
        async let g: ChatGroup? = try? supabase.from("groups").select("id, name, description, is_public").eq("id", value: gid).limit(1).single().execute().value
        async let mem: [MemberRow]? = try? supabase.from("group_members").select("user_id, role").eq("group_id", value: gid).execute().value
        async let rd: [GroupMemberPair]? = try? supabase.rpc("get_groups_read_today", params: ["group_ids": [gid]]).execute().value
        guard let group = await g else { return nil }
        // One per person: the function returns a row per devotion read today.
        var seen = Set<String>()
        let readIds = (await rd ?? []).map(\.user_id).filter { seen.insert($0).inserted }
        let nameIds = Array(Set(readIds + [last?.userId].compactMap { $0 }))
        let profiles: [MiniProfile] = nameIds.isEmpty ? [] :
            ((try? await supabase.from("public_profiles").select("id, display_name, avatar_url").in("id", values: nameIds).execute().value) ?? [])
        let pmap = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var lastLine: String?
        if let m = last, m.groupId == gid {
            let who = m.isSystem ? "Today\u{2019}s question" : m.userId == uid ? "You" : (pmap[m.userId ?? ""]?.firstName ?? "Someone")
            lastLine = "\(who): \u{201C}\(m.body.replacingOccurrences(of: "\n", with: " "))\u{201D}"
        }
        return GroupActivity(id: group.id, name: group.name, memberCount: (await mem ?? []).count,
                             readers: readIds.compactMap { pmap[$0] }, last: lastLine)
    }

    private func loadUpdate(uid: String) async {
        update = try? await supabase.from("author_updates").select("id, title, body, published_at, created_at")
            .eq("published", value: true)
            .order("pinned", ascending: false)
            .order("published_at", ascending: false, nullsFirst: false)
            .order("created_at", ascending: false)
            .limit(1).single().execute().value
        guard let update else { return }
        // read_update_ids arrives with migration 0001; without it the card simply shows no badge.
        struct Flags: Decodable { let read_update_ids: [String]? }
        if let f: Flags = try? await supabase.from("user_flags").select("read_update_ids").eq("user_id", value: uid)
            .limit(1).single().execute().value {
            updateIsNew = !(f.read_update_ids ?? []).contains(update.id)
        }
    }

    private func markUpdateRead(_ id: String) async {
        guard updateIsNew, let uid = session.user?.id.uuidString.lowercased() else { return }
        updateIsNew = false
        struct Flags: Decodable { let read_update_ids: [String]? }
        let f: Flags? = try? await supabase.from("user_flags").select("read_update_ids").eq("user_id", value: uid).limit(1).single().execute().value
        var ids = f?.read_update_ids ?? []
        if !ids.contains(id) { ids.append(id) }
        _ = try? await supabase.from("user_flags").upsert(["user_id": AnyJSON.string(uid), "read_update_ids": .array(ids.map(AnyJSON.string))], onConflict: "user_id").execute()
    }
}

struct ProgressBar: View {
    let value: Double
    let tint: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.15))
                Capsule().fill(tint).frame(width: max(6, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 5)
        .padding(.vertical, 5)
    }
}
