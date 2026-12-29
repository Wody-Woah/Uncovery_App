import SwiftUI

/// The reading-streak celebrations from the web dashboard (STREAK_MILESTONES), same words.
nonisolated struct StreakMilestone: Identifiable, Sendable {
    let days: Int
    let title: String
    let message: String
    let scripture: String
    let reference: String
    let congratulations: String
    var id: Int { days }

    var badge: String {
        switch days {
        case 180: "6-Month Streak"
        case 365: "1-Year Streak"
        default: "\(days)-Day Streak"
        }
    }

    static let all: [StreakMilestone] = [
        .init(days: 1, title: "Awakened", message: "Something has begun.",
              scripture: "\u{201C}Wake up, sleeper, rise from the dead, and Christ will shine on you.\u{201D}", reference: "Ephesians 5:14",
              congratulations: "I\u{2019}m proud of you for showing up\u{2014}this is where everything starts."),
        .init(days: 7, title: "Turning Toward the Light", message: "You\u{2019}re not who you were.",
              scripture: "\u{201C}The path of the righteous is like the morning sun, shining ever brighter till the full light of day.\u{201D}", reference: "Proverbs 4:18",
              congratulations: "You stayed with it this week\u{2014}and that\u{2019}s no small thing."),
        .init(days: 14, title: "Returning", message: "Every morning, you come back. That\u{2019}s how transformation happens.",
              scripture: "\u{201C}His mercies are new every morning; great is your faithfulness.\u{201D}", reference: "Lamentations 3:23",
              congratulations: "Two weeks in\u{2014}this is more than a streak. It\u{2019}s a practice."),
        .init(days: 30, title: "Planted", message: "Stay where growth can happen.",
              scripture: "\u{201C}Blessed is the one\u{2026} whose roots go down deep into the water.\u{201D}", reference: "Jeremiah 17:7\u{2013}8",
              congratulations: "A month in\u{2014}you\u{2019}re not just trying anymore, you\u{2019}re becoming."),
        .init(days: 60, title: "Being Formed", message: "God is doing more than you can see.",
              scripture: "\u{201C}We are the clay, you are the potter; we are all the work of your hand.\u{201D}", reference: "Isaiah 64:8",
              congratulations: "You\u{2019}ve stayed through the process\u{2014}even when it\u{2019}s not easy to see."),
        .init(days: 90, title: "Renewed Mind", message: "Truth is taking root.",
              scripture: "\u{201C}Be transformed by the renewing of your mind.\u{201D}", reference: "Romans 12:2",
              congratulations: "You\u{2019}re thinking differently now\u{2014}and that changes everything."),
        .init(days: 180, title: "Established", message: "You are not easily shaken anymore.",
              scripture: "\u{201C}Continue to live your lives in him, rooted and built up in him, strengthened in the faith.\u{201D}", reference: "Colossians 2:6\u{2013}7",
              congratulations: "Six months in\u{2014}you\u{2019}re stronger than you realize."),
        .init(days: 365, title: "Transformed", message: "Christ in you is being revealed.",
              scripture: "\u{201C}If anyone is in Christ, the new creation has come.\u{201D}", reference: "2 Corinthians 5:17",
              congratulations: "A year later\u{2014}this is real transformation, and you\u{2019}re living it."),
    ]

    // MARK: Shown, per streak run

    /// Shown milestones belong to one streak run, keyed by the day it started, so a lost and
    /// rebuilt streak celebrates again from day 1 (the web keeps the same record in localStorage).
    private struct Shown: Codable { let start: String; let days: [Int] }
    private static func key(_ uid: String) -> String { "shown_streak_milestones_\(uid)" }

    private static func shown(_ uid: String, start: String) -> [Int] {
        guard let data = UserDefaults.standard.data(forKey: key(uid)),
              let s = try? JSONDecoder().decode(Shown.self, from: data), s.start == start else { return [] }
        return s.days
    }

    /// The highest milestone this streak run has reached and not yet celebrated. Not an exact
    /// match: a grace day can carry the count past a milestone (6 → 8), and the app may not be
    /// opened on the day itself; either way the celebration still comes.
    static func due(streak: Int, start: String?, uid: String) -> StreakMilestone? {
        guard let start, let m = all.last(where: { $0.days <= streak }) else { return nil }
        return shown(uid, start: start).contains(m.days) ? nil : m
    }

    /// Marks this milestone and every smaller one, so passing 7 never queues up day 1 after it.
    static func markShown(_ m: StreakMilestone, start: String, uid: String) {
        let s = Shown(start: start, days: Array(Set(shown(uid, start: start) + all.map(\.days).filter { $0 <= m.days })).sorted())
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: key(uid)) }
    }
}

/// A reading-streak celebration, the companion of the clean-time MilestoneView: the same night
/// sky, gold and serif card, with a flame for the streak. Words are the web's, unchanged.
struct StreakMilestoneView: View {
    let milestone: StreakMilestone
    let onDismiss: () -> Void
    @State private var appeared = false
    @State private var shareImage: Image?

    private var number: String {
        switch milestone.days {
        case 180: "6"
        case 365: "1"
        default: "\(milestone.days)"
        }
    }

    private var unit: String {
        switch milestone.days {
        case 1: "day streak"
        case 180: "month streak"
        case 365: "year streak"
        default: "day streak"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Eyebrow(text: "Reading streak", color: Palette.light.gold)
                Spacer()
                Button(action: onDismiss) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .foregroundStyle(Color(hex: 0xF2EEE8))
                    .accessibilityLabel("Close")
            }
            Spacer(minLength: 12)
            card
                .shadow(color: .black.opacity(0.6), radius: 25, y: 20)
                .scaleEffect(appeared ? 1 : 0.94)
                .opacity(appeared ? 1 : 0)
            Spacer(minLength: 12)
            VStack(spacing: 10) {
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview(milestone.badge, image: shareImage)) {
                        Label("Share this card", systemImage: "square.and.arrow.up")
                            .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color(hex: 0x1E2A3A))
                            .background(Palette.light.gold, in: .rect(cornerRadius: 14))
                    }
                }
                Button(action: onDismiss) {
                    Text("Keep going")
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Color(hex: 0x8FA3BA))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Color(hex: 0x0C1626).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.25)) { appeared = true } }
        .task {
            // The same card as an image, for Messages, Instagram and the rest.
            let renderer = ImageRenderer(content: card.frame(width: 340))
            renderer.scale = 3
            if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        VStack(spacing: 16) {
            Image(systemName: "flame.fill").font(.system(size: 26)).foregroundStyle(Palette.light.gold)
                .frame(width: 64, height: 64)
                .background(Palette.light.gold.opacity(0.2), in: .circle)
                .overlay(Circle().stroke(Palette.light.gold.opacity(0.7), lineWidth: 1.5))
            VStack(spacing: 4) {
                Text(number).font(.serif(56, .bold)).monospacedDigit()
                Text(unit.uppercased()).font(.caption.weight(.semibold)).kerning(2.2).foregroundStyle(Palette.light.gold)
            }
            VStack(spacing: 4) {
                Text(milestone.title).font(.serif(24))
                Text(milestone.message).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }
            Text(milestone.scripture).font(.serif(15)).italic().foregroundStyle(.white.opacity(0.85))
            Text(milestone.reference.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(1.1).foregroundStyle(.white.opacity(0.6))
            Divider().overlay(.white.opacity(0.15))
            Text(milestone.congratulations).font(.subheadline).foregroundStyle(.white.opacity(0.85))
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .foregroundStyle(Color(hex: 0xF2EEE8))
        .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 24)
        .frame(maxWidth: 340)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Color(hex: 0x2A5280), Color(hex: 0x1E3A52), Color(hex: 0x121F33)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Palette.light.gold.opacity(0.16)).frame(width: 180).offset(x: 80, y: -80)
                Circle().fill(Palette.light.gold.opacity(0.22)).frame(width: 112).offset(x: 40, y: -36)
            }
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
