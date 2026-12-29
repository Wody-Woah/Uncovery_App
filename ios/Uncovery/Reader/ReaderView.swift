import SwiftUI
import AVFoundation
import Supabase

/// components/DevotionReader.tsx on iOS: progress bar, Aa, bookmark, verse, body, prayer,
/// mark-as-read when the end scrolls into view, Listen, Share.
/// Phase 1 shows saved highlights; making new highlights and notes comes with the journal (phase 3).
struct ReaderView: View {
    let route: ReaderRoute
    var onRead: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var theme
    @Environment(\.palette) private var palette
    @State private var devotion: Devotion?
    @State private var themeTitle: String?
    @State private var highlights: [String] = []
    @State private var bookmarked = false
    @State private var marked = false
    @State private var marking = false
    @State private var loading = true
    @State private var progress: Double = 0
    @State private var narrator = Narrator.shared
    @State private var autoListened = false
    @State private var askReminder = false
    @State private var reminders = Reminders.shared

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let devotion {
                content(devotion)
            } else {
                ContentUnavailableView("No devotion found", systemImage: "book.closed",
                                       description: Text("Nothing for \(monthNames[route.month - 1]) \(route.day) yet."))
            }
        }
        .background(palette.paper)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("\(monthNames[route.month - 1]) \(route.day)".uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(palette.muted)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    theme.textSize = (theme.textSize + 1) % 3
                } label: {
                    Text("Aa").font(.serif(17, .regular))
                }
                .accessibilityLabel("Text size")
                Button {
                    Task { await toggleBookmark() }
                } label: {
                    Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(bookmarked ? palette.accent : palette.ink)
                }
                .accessibilityLabel(bookmarked ? "Remove bookmark" : "Save")
            }
        }
        .task {
            await load()
            // From Today's "Listen" button: start reading aloud as soon as the text is here.
            if route.listen, !autoListened, let d = devotion {
                autoListened = true
                narrator.start(title: d.title, sections: listenSections(d))
            }
        }
        .onDisappear { narrator.stop() }
        .alert("Want a daily reminder?", isPresented: $askReminder) {
            Button("Yes, at \(Reminders.label(reminderHour))") { Task { await reminders.turnOn(hour: reminderHour) } }
            Button("Not now", role: .cancel) { reminders.asked = true }
        } message: {
            Text("One gentle notification a day at \(Reminders.label(reminderHour)). Days you\u{2019}ve already read are skipped. You can change this in More.")
        }
        .onChange(of: narrator.finishedTitle) { _, title in
            if let d = devotion, title == d.title, !marked { Task { await markRead() } }
        }
    }

    private func content(_ d: Devotion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "\(themeTitle.map { "\($0) · " } ?? "")\(monthNames[d.month - 1])", color: palette.accent)
                    Text(d.title)
                        .font(.serif(28))
                        .foregroundStyle(palette.ink)
                }

                if let verse = d.verseText, !verse.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verse)
                            .font(.serif(16.5, .regular).italic())
                            .lineSpacing(5)
                            .foregroundStyle(palette.ink)
                        Eyebrow(text: d.verseReference, color: palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(palette.card, in: UnevenRoundedRectangle(bottomTrailingRadius: 12, topTrailingRadius: 12))
                    .overlay(alignment: .leading) { Rectangle().fill(palette.verseRule).frame(width: 3) }
                } else {
                    Eyebrow(text: d.verseReference, color: palette.muted)
                }

                VStack(alignment: .leading, spacing: theme.readingSize * 1.1) {
                    ForEach(Array(Reading.paragraphs(d.body).enumerated()), id: \.offset) { _, p in
                        Text(highlighted(p))
                            .font(.serif(theme.readingSize, .regular))
                            .lineSpacing(theme.readingSize * 0.5)
                            .foregroundStyle(palette.bodyText)
                            .textSelection(.enabled)
                    }
                }

                if let prayer = d.prayer, !prayer.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Prayer", color: palette.accent)
                        Text(prayer)
                            .font(.serif(16, .regular).italic())
                            .lineSpacing(6)
                            .foregroundStyle(palette.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 16)
                    .background(palette.card, in: .rect(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.line))
                    .padding(.top, 8)
                }

                // End of the reading: counts the day once it is half on screen.
                Group {
                    if marked {
                        VStack(spacing: 14) {
                            Label(route.isToday ? "Today counted toward your streak" : "Marked as read", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.accent)
                            NavigationLink { ReflectView(route: route) } label: {
                                Label("Reflect on today\u{2019}s question", systemImage: "text.bubble")
                                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.glassProminent).tint(palette.steel).controlSize(.large)
                        }
                    } else {
                        Text(route.isToday ? "Read to the end to count today toward your streak." : "Read to the end to mark this day.")
                            .font(.caption)
                            .foregroundStyle(palette.muted.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .onScrollVisibilityChange(threshold: 0.5) { visible in
                    if visible {
                        // Showcase recordings: today was hidden as unread; reaching the end reveals it.
                        if route.isToday && TodayView.showcaseHideRead { TodayView.showcaseHideRead = false; onRead() }
                        Task { await markRead() }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 40)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .onScrollGeometryChange(for: Double.self) { geo in
            let max = geo.contentSize.height - geo.containerSize.height + geo.contentInsets.top + geo.contentInsets.bottom
            return max <= 0 ? 1 : min(1, Swift.max(0, (geo.contentOffset.y + geo.contentInsets.top) / max))
        } action: { _, value in
            progress = value
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .safeAreaInset(edge: .top, spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.steel.opacity(0.15))
                    Capsule().fill(palette.progress).frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 3)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
            .background(palette.ground)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(d) }
    }

    private func bottomBar(_ d: Devotion) -> some View {
        let minutesLeft = max(0, Int((Double(Reading.minutes(d.body)) * (1 - progress)).rounded(.up)))
        return GlassEffectContainer(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
            if let note = narrator.fallbackNote {
                // Says plainly when the chosen natural voice isn't the one reading, and why.
                HStack(spacing: 8) {
                    if case .downloading(let f) = narrator.modelState {
                        ProgressView(value: f).frame(width: 60).tint(palette.accent)
                    } else {
                        Image(systemName: "info.circle").foregroundStyle(palette.muted)
                    }
                    Text(note).font(.caption2).foregroundStyle(palette.muted)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(palette.card, in: .rect(cornerRadius: 12))
            }
            HStack(spacing: 10) {
                Button {
                    narrator.toggle(title: d.title, sections: listenSections(d))
                } label: {
                    Label(listenLabel, systemImage: !narrator.speaking || narrator.paused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glass)
                .accessibilityHint("Reads the devotion aloud with \(narrator.speakingVoiceName)")
                if narrator.speaking {
                    Button { narrator.stop() } label: { Image(systemName: "stop.fill") }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Stop reading")
                }

                ShareLink(item: shareText(d)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Share")

                Spacer()

                Text(marked ? (route.isToday ? "Today counted" : "Read") : "\(minutesLeft) min left\(route.isToday ? " · counts toward your streak" : "")")
                    .font(.caption)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.trailing)
            }
            }
            .padding(.horizontal, 20)
            .padding(.top, 30)
            .padding(.bottom, 8)
        }
        .background {
            // Fades the reading out under the bar so its text never sits on top of the body.
            LinearGradient(stops: [.init(color: palette.paper.opacity(0), location: 0),
                                   .init(color: palette.paper, location: 0.3)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: - Text

    private func highlighted(_ paragraph: String) -> AttributedString {
        var s = AttributedString(paragraph)
        for h in highlights where !h.isEmpty {
            var searchStart = s.startIndex
            while let r = s[searchStart...].range(of: h) {
                s[r].backgroundColor = palette.highlight
                searchStart = r.upperBound
            }
        }
        return s
    }

    private var listenLabel: String {
        if narrator.preparing { return "Starting…" }
        if narrator.speaking { return narrator.paused ? "Resume" : "Pause" }
        // The voice name only when it's the one reading; otherwise the note above explains.
        return narrator.naturalReady || !narrator.useNatural ? "Listen · \(narrator.speakingVoiceName)" : "Listen"
    }

    /// Title, verse, each paragraph, then the prayer, each spoken with a short pause after it.
    private func listenSections(_ d: Devotion) -> [String] {
        var parts = [d.title]
        if let v = d.verseText, !v.isEmpty { parts.append("\(v) \(d.verseReference)") }
        parts += Reading.paragraphs(d.body)
        if let p = d.prayer, !p.isEmpty { parts.append("Let\u{2019}s pray. \(p)") }
        return parts
    }

    private func shareText(_ d: Devotion) -> String {
        let quote = d.verseText.map { "\u{201C}\($0)\u{201D} — \(d.verseReference)" } ?? d.title
        return "\(quote)\n\n\(d.title) — The Uncovery Devotional\n\(Backend.webBase.absoluteString)"
    }

    // MARK: - Data

    private func load() async {
        guard let userId = session.user?.id else { return }
        let m = route.month, day = route.day, year = Dates.bookToday().year
        async let dev: Devotion? = try? supabase.from("devotions").select()
            .eq("month", value: m).eq("day", value: day).eq("published", value: true)
            .limit(1).single().execute().value
        async let theme: ThemeTitleRow? = try? supabase.from("month_themes")
            .select("theme_title").eq("month", value: m).limit(1).single().execute().value
        async let bm: [ExistsRow]? = try? supabase.from("bookmarks").select("month")
            .eq("user_id", value: userId).eq("month", value: m).eq("day", value: day)
            .execute().value
        async let read: [ReadRow]? = try? supabase.from("devotion_reads").select("read_on")
            .eq("user_id", value: userId).eq("month", value: m).eq("day", value: day).eq("year", value: year)
            .execute().value
        async let hl: [HighlightRow]? = try? supabase.from("devotion_notes").select("id, selected_text")
            .eq("user_id", value: userId).eq("month", value: m).eq("day", value: day)
            .not("selected_text", operator: .is, value: "null")
            .execute().value

        // No signal: the copy kept on the phone (DevotionCache).
        devotion = await dev ?? DevotionCache.devotion(month: m, day: day)
        themeTitle = await theme?.theme_title ?? DevotionCache.themeTitle(month: m)
        bookmarked = !(await bm ?? []).isEmpty
        if let row = (await read ?? []).first {
            marked = !route.isToday || row.read_on == Dates.localDateString()
        }
        highlights = (await hl ?? []).compactMap(\.selected_text)
        loading = false
    }

    /// The time picked during onboarding, if any.
    private var reminderHour: Int { reminders.enabled ? reminders.hour : session.profile?.reminderHour ?? 7 }

    private func markRead() async {
        guard let userId = session.user?.id, !marked, !marking else { return }
        marking = true
        defer { marking = false }
        let t = Dates.bookToday()
        // Today's devotion is stamped with its own date, so one opened before midnight and
        // finished after still counts for the day it was (otherwise the streak would miss it).
        let year = route.isToday && route.month > t.month ? t.year - 1 : t.year
        let readOn = route.isToday ? Dates.ymd(year, route.month, route.day) : Dates.localDateString()
        let row: [String: AnyJSON] = [
            "user_id": .string(userId.uuidString.lowercased()), "month": .integer(route.month), "day": .integer(route.day),
            "year": .integer(year), "read_on": .string(readOn),
        ]
        do {
            if route.isToday {
                try await supabase.from("devotion_reads").upsert(row, onConflict: "user_id,month,day,year").execute()
            } else {
                try await supabase.from("devotion_reads").insert(row).execute()
            }
            marked = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onRead()
            if route.isToday { await reminders.readToday() }
            if !reminders.asked && !reminders.enabled {
                try? await Task.sleep(for: .seconds(1.2))
                askReminder = true
            }
        } catch {
            // Already read this day (unique violation) still counts as marked.
            if "\(error)".contains("23505") { marked = true }
            // No signal: keep the read on the phone and send it when the app is back online.
            else if PendingReads.isOffline(error) {
                PendingReads.add(.init(userId: userId.uuidString.lowercased(), month: route.month, day: route.day,
                                       year: year, readOn: readOn, isToday: route.isToday))
                marked = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onRead()
            }
        }
    }

    private func toggleBookmark() async {
        guard let userId = session.user?.id else { return }
        let was = bookmarked
        bookmarked.toggle()
        do {
            if was {
                try await supabase.from("bookmarks").delete()
                    .eq("user_id", value: userId).eq("month", value: route.month).eq("day", value: route.day)
                    .execute()
            } else {
                try await supabase.from("bookmarks")
                    .insert(["user_id": AnyJSON.string(userId.uuidString.lowercased()), "month": .integer(route.month), "day": .integer(route.day)])
                    .execute()
            }
        } catch {
            if !"\(error)".contains("23505") { bookmarked = was }
        }
    }
}

/// "Listen": reads the devotion section by section with the best voice on the phone.
/// Apps can't download voices, but iOS has free Enhanced and Premium voices people can add in
/// Settings, and this picks them up automatically (or the one chosen in More → Reading voice).
@Observable
final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {
    static let voiceKey = "uncovery_voice_id"
    private(set) var speaking = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var pending = 0
    /// Sections not yet finished, counting the one being read.
    var remaining: Int { pending }

    override init() {
        super.init()
        synth.delegate = self
    }

    /// English voices on this phone, best first.
    static func voices() -> [AVSpeechSynthesisVoice] {
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier ?? "US"
        let systemDefault = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())?.identifier
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(lang == "en" ? "en" : lang) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted {
                if $0.quality.rawValue != $1.quality.rawValue { return $0.quality.rawValue > $1.quality.rawValue }
                // Same quality: the phone's own default voice first (usually Samantha), then the local accent.
                if ($0.identifier == systemDefault) != ($1.identifier == systemDefault) { return $0.identifier == systemDefault }
                let a = $0.language.hasSuffix(region), b = $1.language.hasSuffix(region)
                if a != b { return a }
                return $0.name < $1.name
            }
    }

    static func preferredVoice() -> AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: voiceKey), let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return voices().first
    }

    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: "Basic"
        }
    }

    func toggle(sections: [String]) {
        if speaking { stop(); return }
        speak(sections)
    }

    func speak(_ sections: [String], voice: AVSpeechSynthesisVoice? = nil) {
        synth.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let v = voice ?? Self.preferredVoice()
        let parts = sections.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        pending = parts.count
        for (i, text) in parts.enumerated() {
            let u = AVSpeechUtterance(string: text)
            u.voice = v
            // Premium voices sound natural at the default rate; basic ones a touch slower.
            u.rate = AVSpeechUtteranceDefaultSpeechRate * (v?.quality == .default ? 0.92 : 0.98)
            u.postUtteranceDelay = i == 0 ? 0.6 : 0.45
            synth.speak(u)
        }
        speaking = !parts.isEmpty
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        pending = 0
        speaking = false
    }

    func pause() { synth.pauseSpeaking(at: .word) }
    func resume() { synth.continueSpeaking() }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.pending -= 1
            if self.pending <= 0 { self.speaking = false }
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}
