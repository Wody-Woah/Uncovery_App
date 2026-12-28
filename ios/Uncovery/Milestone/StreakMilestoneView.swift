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

    /// The milestone this streak has just reached and hasn't celebrated yet.
    static func due(streak: Int, start: String?, uid: String) -> StreakMilestone? {
        guard let start, let m = all.first(where: { $0.days == streak }) else { return nil }
        return shown(uid, start: start).contains(m.days) ? nil : m
    }

    static func markShown(_ m: StreakMilestone, start: String, uid: String) {
        let s = Shown(start: start, days: shown(uid, start: start) + [m.days])
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: key(uid)) }
    }
}

/// The web's streak overlay: navy header band, scripture, a word of encouragement, Keep Going.
struct StreakMilestoneView: View {
    let milestone: StreakMilestone
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text(milestone.badge.uppercased())
                        .font(.caption.weight(.semibold)).tracking(1.4)
                        .foregroundStyle(Color(hex: 0xFEF08A))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Color(hex: 0xFACC15).opacity(0.2), in: .capsule)
                        .overlay(Capsule().stroke(Color(hex: 0xFDE047).opacity(0.4)))
                        .padding(.bottom, 8)
                    Text(milestone.title)
                        .font(.serif(26)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(milestone.message)
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 24)
                .background(LinearGradient(colors: [Color(hex: 0x1E3A52), Color(hex: 0x2A5280)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))

                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Text(milestone.scripture)
                            .font(.serif(16)).italic()
                            .foregroundStyle(Color(hex: 0x2B2B2B))
                        Text(milestone.reference.uppercased())
                            .font(.caption.weight(.semibold)).tracking(1.4)
                            .foregroundStyle(Palette.light.steel)
                    }
                    .multilineTextAlignment(.center)

                    Text(milestone.congratulations)
                        .font(.subheadline).foregroundStyle(Color(hex: 0x2B2B2B))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(Palette.light.paper, in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.light.steel.opacity(0.15)))

                    Button(action: onDismiss) {
                        Text("Keep Going \u{2192}")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Palette.light.steel, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(24)
                .background(.white)
            }
            .clipShape(.rect(cornerRadius: 24))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
            .frame(maxWidth: 380)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}
