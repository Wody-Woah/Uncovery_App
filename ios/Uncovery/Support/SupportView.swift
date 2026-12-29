import SwiftUI
import Supabase
import UserNotifications

/// app/support: for a hard moment. Breathe, read a verse, tell partners, or wait out a craving.
struct SupportView: View {
    enum Mode { case menu, breathe, verse, timer, timerDone }

    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var mode: Mode = .menu
    @State private var verses = fallbackVerses
    @State private var verseIndex = 0
    @State private var partners: [MiniProfile] = []
    @State private var told = 0 // 0 idle, 1 sending, 2 sent
    @State private var timerEnd = Date.now
    @State private var feel: String?
    @State private var pickPartners = false

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .menu: menu
                case .breathe: BreathingView { mode = .menu }
                case .verse: verseView
                case .timer: timerView
                case .timerDone: timerDone
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { AppBackground(forText: true) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if mode == .menu { dismiss() } else { mode = .menu } } label: {
                        Image(systemName: mode == .menu ? "xmark" : "chevron.left")
                    }
                    .accessibilityLabel(mode == .menu ? "Close" : "Back")
                }
                ToolbarItem(placement: .principal) {
                    Text("Nothing here is recorded unless you choose to.").font(.caption).foregroundStyle(palette.muted)
                }
            }
            .task { await load() }
            .navigationDestination(isPresented: $pickPartners) { PartnersView() }
            .onChange(of: pickPartners) { _, open in if !open { Task { await load() } } }
            // Stopping or leaving the timer, or reaching its end in the app, takes the reminder back.
            .onChange(of: mode) { _, m in
                if m != .timer { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.timerNoteID]) }
            }
        }
    }

    // MARK: Menu

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("You\u{2019}re still here. That counts.").font(.serif(30)).foregroundStyle(palette.ink)
                Text("Cravings crest and pass, usually in 15 to 20 minutes. Pick one thing to do while this one passes.")
                    .font(.body).foregroundStyle(palette.muted)
                    .padding(.bottom, 12)
                option("Breathe for 60 seconds", "Guided, no sound needed. A gentle tap on each breath.", icon: "wind", prominent: true) { mode = .breathe }
                option("Read a verse for this moment", "Hand-picked by George for hard hours.", icon: "book.fill") {
                    verseIndex = Int.random(in: 0..<verses.count); mode = .verse
                }
                option(told == 2 ? "Your partners have been told" : told == 1 ? "Sending…" : "Tell my accountability partners",
                       told == 2 ? "They\u{2019}ll see it the next time they open the app. Stay here with us while they reach out." : partnerLine,
                       icon: "person.2.fill") {
                    // With no partners yet, the same row opens the picker instead of a separate link.
                    if partners.isEmpty { pickPartners = true } else { Task { await tellPartners() } }
                }
                .disabled(told != 0)
                option("Start a 20-minute timer", "We\u{2019}ll check in when it ends.", icon: "timer") {
                    startTimer()
                }
                crisis.padding(.top, 10)
            }
            .padding(20)
        }
    }

    private var partnerLine: String {
        let names = partners.map(\.firstName)
        guard !names.isEmpty else { return "Choose up to 3 people from your groups." }
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return "Lets \(list) know you\u{2019}re having a hard moment."
    }

    private func option(_ title: String, _ sub: String, icon: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3)
                    .foregroundStyle(prominent ? .white : palette.accent)
                    .frame(width: 44, height: 44)
                    .background(prominent ? Color.white.opacity(0.15) : palette.accent.opacity(0.15), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(prominent ? .white : palette.ink)
                    Text(sub).font(.caption).foregroundStyle(prominent ? .white.opacity(0.7) : palette.muted)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .background(prominent ? palette.navy : palette.card, in: .rect(cornerRadius: 16))
            .overlay { if !prominent { RoundedRectangle(cornerRadius: 16).stroke(palette.lineStrong) } }
        }
        .buttonStyle(.plain)
    }

    private var crisis: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("If you\u{2019}re in danger or thinking about hurting yourself").font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
            HStack(spacing: 8) {
                Button { openURL(URL(string: "tel:988")!) } label: {
                    Text("Call or text 988").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white).background(palette.sunrise, in: .rect(cornerRadius: 12))
                }
                Button { openURL(URL(string: "tel:18006624357")!) } label: {
                    Text("SAMHSA\n1-800-662-4357").font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(palette.ink)
                        .background(palette.card, in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.sunrise.opacity(0.4)))
                }
            }
            .buttonStyle(.plain)
            Text("The Uncovery is a devotional, not medical care. Talk to a doctor or counselor about treatment.")
                .font(.caption2).foregroundStyle(palette.muted)
        }
        .padding(14)
        .background(palette.sunrise.opacity(0.1), in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.sunrise.opacity(0.35)))
    }

    // MARK: Verse

    private var verseView: some View {
        let v = verses[verseIndex % verses.count]
        return VStack(spacing: 24) {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Text(v.text).font(.serif(22, .regular)).italic().foregroundStyle(palette.ink)
                Eyebrow(text: v.reference, color: palette.muted)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: UnevenRoundedRectangle(bottomTrailingRadius: 16, topTrailingRadius: 16))
            .overlay(alignment: .leading) { Rectangle().fill(palette.verseRule).frame(width: 3) }
            Text("Read it twice. Slowly the second time.").font(.subheadline).foregroundStyle(palette.muted)
            Spacer()
            HStack(spacing: 10) {
                Button("Another verse") { verseIndex += 1 }.buttonStyle(.glass).frame(maxWidth: .infinity)
                Button("Back") { mode = .menu }.buttonStyle(.glassProminent).tint(palette.navy).frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
        .padding(20)
    }

    // MARK: Timer

    private var timerView: some View {
        VStack(spacing: 24) {
            Eyebrow(text: "While this one passes", color: palette.accent)
            Text(timerInterval: min(Date.now, timerEnd)...timerEnd, countsDown: true)
                .font(.serif(72)).monospacedDigit().foregroundStyle(palette.ink)
            Text("Put the phone down if you can. Drink some water, step outside, text someone about nothing. We\u{2019}ll check in when it ends.")
                .font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center).frame(maxWidth: 300)
            Button("Stop the timer") { mode = .menu }.buttonStyle(.glass)
        }
        .padding(20)
        .task(id: timerEnd) {
            try? await Task.sleep(for: .seconds(max(0, timerEnd.timeIntervalSinceNow)))
            if !Task.isCancelled && mode == .timer { feel = nil; mode = .timerDone }
        }
    }

    /// Starts the 20 minutes and schedules the check-in as a notification, so it reaches the
    /// person even with the phone locked (the screen asks them to put it down).
    private func startTimer() {
        timerEnd = .now.addingTimeInterval(20 * 60)
        mode = .timer
        let content = UNMutableNotificationContent()
        content.title = "Twenty minutes"
        content.body = "You made it through. How is it now?"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 20 * 60, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.timerNoteID, content: content, trigger: trigger))
    }

    nonisolated static let timerNoteID = "uncovery_craving_timer"

    private var timerDone: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow(text: "Twenty minutes later", color: palette.accent)
                Text("How is it now, \(session.profile?.firstName.isEmpty == false ? session.profile!.firstName : "friend")?")
                    .font(.serif(28)).foregroundStyle(palette.ink)
                HStack(spacing: 10) {
                    ForEach([("better", "Smaller"), ("same", "The same"), ("worse", "Worse")], id: \.0) { v, l in
                        Button { feel = v } label: {
                            Text(l).font(.subheadline.weight(feel == v ? .semibold : .medium))
                                .frame(maxWidth: .infinity, minHeight: 56).foregroundStyle(palette.ink)
                                .background(feel == v ? palette.accent.opacity(0.1) : palette.card, in: .rect(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(feel == v ? palette.accent : palette.lineStrong, lineWidth: feel == v ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let feel {
                    Text(feel == "better" ? "That is the wave passing. You just proved it does. Go eat something, and come back to the reading when you are ready."
                         : feel == "same" ? "Holding steady is still holding. Try the breathing, or tell your partners. Another twenty minutes is allowed."
                         : "Then it is time to reach a person, not an app. Call your partner, your sponsor, or 988. You do not have to explain anything first.")
                        .font(.subheadline).foregroundStyle(palette.ink)
                        .padding(14).cardSurface(radius: 16)
                }
                HStack(spacing: 10) {
                    Button("Another 20") { startTimer() }.buttonStyle(.glass).frame(maxWidth: .infinity)
                    Button("Back") { mode = .menu }.buttonStyle(.glassProminent).tint(palette.navy).frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                crisis
            }
            .padding(20)
        }
        .sensoryFeedback(.warning, trigger: mode)
    }

    // MARK: Data

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        // support_verses arrives with migration 0003; the built-in verses cover until then.
        if let rows: [Verse] = try? await supabase.from("support_verses").select("reference, text").eq("active", value: true)
            .order("sort_order").execute().value, !rows.isEmpty {
            verses = rows
        }
        partners = await Partners.mine(uid)
    }

    /// Records the alert; partners see it at the top of Today (push notifications come later).
    private func tellPartners() async {
        guard let uid = session.user?.id.uuidString.lowercased(), told == 0, !partners.isEmpty else { return }
        told = 1
        told = await Partners.tell(uid, kind: "support", to: partners) == nil ? 0 : 2
    }
}

/// Extended-exhale breathing: 4 in, 2 hold, 6 out, for one minute, with a haptic at each change.
/// The circle's size is computed from the clock every frame, so breathing in and out both animate smoothly.
struct BreathingView: View {
    let onBack: () -> Void
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil)) { ctx in
            let elapsed = ctx.date.timeIntervalSince(start)
            let left = max(0, 60 - Int(elapsed))
            let t = elapsed.truncatingRemainder(dividingBy: 12)
            let phase = t < 4 ? 0 : t < 6 ? 1 : 2
            VStack(spacing: 28) {
                ZStack {
                    Circle().fill(palette.accent.opacity(0.1)).frame(width: 256, height: 256)
                    Circle().fill(palette.navy).frame(width: 120, height: 120)
                        .scaleEffect(left == 0 ? 1 : Self.scale(at: t))
                    Text(left == 0 ? "Done" : ["Breathe in", "Hold", "Let it out"][phase])
                        .font(.serif(20)).foregroundStyle(.white)
                }
                .sensoryFeedback(.impact(weight: .light), trigger: left == 0 ? -1 : phase)
                .accessibilityElement(children: .combine)
                VStack(spacing: 4) {
                    Text(left > 0 ? "\(left)" : "One minute").font(.serif(40)).monospacedDigit().foregroundStyle(palette.ink)
                    Text(left > 0 ? "In for four, hold for two, out for six." : "The wave is already smaller than it was.")
                        .font(.subheadline).foregroundStyle(palette.muted)
                }
                if left == 0 {
                    HStack(spacing: 10) {
                        Button("Another minute") { start = .now }.buttonStyle(.glass).frame(maxWidth: .infinity)
                        Button("Back", action: onBack).buttonStyle(.glassProminent).tint(palette.navy).frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                }
                why
            }
            .padding(20)
        }
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Why this helps").font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
            Text("Breathing out longer than you breathe in tells your body it is safe. Your heart rate slows, your muscles loosen, and the rush of a craving or panic starts to settle. A minute is often enough to think clearly again.")
                .font(.footnote).foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: .rect(cornerRadius: 16))
    }

    /// 1.0 at rest, 1.9 full. Eased in over 4 s, held 2 s, eased out over 6 s.
    private static func scale(at t: Double) -> CGFloat {
        func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        let full = 1.9
        if t < 4 { return 1 + (full - 1) * ease(t / 4) }
        if t < 6 { return full }
        return full - (full - 1) * ease((t - 6) / 6)
    }
}
