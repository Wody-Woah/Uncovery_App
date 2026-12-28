import SwiftUI

/// Port of lib/safetyPhrases.ts. When a message mentions hurting oneself or someone else, the
/// author sees the safety card inline. Nothing is sent anywhere unless they tap a button.
nonisolated enum Safety {
    enum Kind { case selfHarm, others }

    static let selfPhrases = [
        "kill myself", "killing myself", "end my life", "ending my life", "end it all", "take my own life",
        "take my life", "want to die", "wanna die", "wish i was dead", "wish i were dead", "better off dead",
        "better off without me", "be better off without me", "dont want to be here anymore",
        "do not want to be here anymore", "dont want to be alive", "do not want to be alive", "dont want to live",
        "do not want to live", "no reason to live", "nothing to live for", "cant go on", "cannot go on",
        "cant keep doing this", "cannot keep doing this", "cant do this anymore", "cannot do this anymore",
        "hurt myself", "hurting myself", "cut myself", "cutting myself", "overdose", "od tonight", "suicide",
        "suicidal", "not wake up", "never wake up", "go to sleep and not wake up", "disappear forever",
        "everyone would be better off", "world would be better without me", "planning to die", "ready to die",
        "goodbye forever", "said my goodbyes",
    ]

    static let otherPhrases = [
        "kill him", "kill her", "kill them", "kill someone", "kill my", "hurt him", "hurt her", "hurt them",
        "hurt someone", "hurt my", "make them pay", "make him pay", "make her pay", "going to shoot", "gonna shoot",
        "want to shoot", "stab him", "stab her", "stab them", "beat him to death", "beat her to death",
        "want them dead", "want him dead", "want her dead", "wish they were dead", "wish he was dead",
        "wish she was dead", "burn it down", "blow it up",
    ]

    static func match(_ text: String) -> Kind? {
        guard text.count >= 4 else { return nil }
        var t = text.lowercased()
        t = t.replacingOccurrences(of: "[\u{2018}\u{2019}']", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
        t = " " + t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces) + " "
        if selfPhrases.contains(where: { t.contains(" \($0) ") }) { return .selfHarm }
        if otherPhrases.contains(where: { t.contains(" \($0) ") }) { return .others }
        return nil
    }
}

/// The safety card from components/SafetyCard.tsx: 988, the crisis text line, and "Tell my partners"
/// for people who have chosen partners. Nothing the person wrote is sent.
struct SafetyCardView: View {
    let kind: Safety.Kind
    var compact = false
    @Environment(\.openURL) private var openURL
    @Environment(AppSession.self) private var session
    @State private var partners: [MiniProfile] = []
    /// 0 idle, 1 sending, 2 told.
    @State private var told = 0

    private let ink = Color(hex: 0x1E2A3A)
    private let navy = Color(hex: 0x1E3A52)
    private let red = Color(hex: 0xB3382C)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Palette.light.gold)
                    .frame(width: 36, height: 36)
                    .background(navy, in: .rect(cornerRadius: 12))
                Text("You\u{2019}re still here. That counts.")
                    .font(.serif(19))
                    .foregroundStyle(ink)
            }
            if !compact {
                Text(kind == .others
                     ? "It sounds like something is burning hot right now. Before anything happens that cannot be undone, talk to someone who is awake and wants to help you through the next hour."
                     : "It sounds like tonight is heavy. You don\u{2019}t have to carry it alone, and you don\u{2019}t have to wait until morning. Someone is awake right now who wants to talk with you.")
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: 0x3C4A58))
            }
            Button { openURL(URL(string: "tel:988")!) } label: {
                Label("Call or text 988", systemImage: "phone.fill")
                    .font(.body.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
                    .background(red, in: .rect(cornerRadius: 14))
            }
            Button { openURL(URL(string: "sms:741741&body=HOME")!) } label: {
                Text("Text HOME to 741741")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.white)
                    .background(navy, in: .rect(cornerRadius: 12))
            }
            if !partners.isEmpty {
                Button {
                    guard told == 0, let uid = session.user?.id.uuidString.lowercased() else { return }
                    told = 1
                    Task { told = await Partners.tell(uid, kind: "safety", to: partners) == nil ? 0 : 2 }
                } label: {
                    Label(told == 2 ? "Your partners have been told" : told == 1 ? "Sending\u{2026}" : "Tell my accountability partners",
                          systemImage: told == 2 ? "checkmark" : "person.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(navy)
                        .background(RoundedRectangle(cornerRadius: 12).stroke(navy, lineWidth: 1.5))
                }
                .disabled(told != 0)
            }
            Text("If you are in immediate danger, call 911. The Uncovery is a devotional, not a crisis service, but these people are.")
                .font(.caption)
                .foregroundStyle(Color(hex: 0x6B7684))
        }
        .padding(18)
        .background(Color(hex: 0xF7F1E6), in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.light.gold, lineWidth: 2))
        .task {
            if let uid = session.user?.id.uuidString.lowercased() { partners = await Partners.mine(uid) }
        }
    }
}
