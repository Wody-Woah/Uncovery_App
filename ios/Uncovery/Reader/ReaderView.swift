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
    @State private var speech = SpeechReader()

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
                Text("\(monthNames[route.month - 1]) \(route.day) · Day \(Dates.dayOfYear(month: route.month, day: route.day))".uppercased())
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
        .task { await load() }
        .onDisappear { speech.stop() }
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
                        Label(route.isToday ? "Today counted toward your streak" : "Marked as read", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.accent)
                    } else {
                        Text(route.isToday ? "Read to the end to count today toward your streak." : "Read to the end to mark this day.")
                            .font(.caption)
                            .foregroundStyle(palette.muted.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .onScrollVisibilityChange(threshold: 0.5) { visible in
                    if visible { Task { await markRead() } }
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
        .safeAreaInset(edge: .top, spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.steel.opacity(0.15))
                    Capsule().fill(palette.progress).frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 3)
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(d) }
    }

    private func bottomBar(_ d: Devotion) -> some View {
        let minutesLeft = max(0, Int((Double(Reading.minutes(d.body)) * (1 - progress)).rounded(.up)))
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    speech.toggle(text: listenText(d))
                } label: {
                    Label(speech.speaking ? "Stop" : "Listen", systemImage: speech.speaking ? "stop.fill" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)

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

    private func listenText(_ d: Devotion) -> String {
        [d.title, d.verseText ?? "", d.verseReference, d.body, d.prayer.map { "A prayer. \($0)" } ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: ".\n")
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

        devotion = await dev
        themeTitle = await theme?.theme_title
        bookmarked = !(await bm ?? []).isEmpty
        if let row = (await read ?? []).first {
            marked = !route.isToday || row.read_on == Dates.localDateString()
        }
        highlights = (await hl ?? []).compactMap(\.selected_text)
        loading = false
    }

    private func markRead() async {
        guard let userId = session.user?.id, !marked, !marking else { return }
        marking = true
        defer { marking = false }
        let t = Dates.bookToday()
        let row: [String: AnyJSON] = [
            "user_id": .string(userId.uuidString), "month": .integer(route.month), "day": .integer(route.day),
            "year": .integer(t.year), "read_on": .string(Dates.localDateString()),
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
        } catch {
            // Already read this day (unique violation) still counts as marked.
            if "\(error)".contains("23505") { marked = true }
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
                    .insert(["user_id": AnyJSON.string(userId.uuidString), "month": .integer(route.month), "day": .integer(route.day)])
                    .execute()
            }
        } catch {
            if !"\(error)".contains("23505") { bookmarked = was }
        }
    }
}

/// "Listen" with the system voice; plays even when the ringer is silent.
@Observable
final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var speaking = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(text: String) {
        if speaking { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synth.speak(u)
        speaking = true
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        speaking = false
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}
