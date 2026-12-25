import SwiftUI
import Supabase

/// app/milestone/[days]: a clean-time milestone, with a share card and "tell my group".
struct MilestoneView: View {
    let days: Int
    let label: String // "90 days", "7 months", "1 year"

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [ChatGroup] = []
    @State private var told: String?
    @State private var pickGroup = false
    @State private var card: Image?

    private var number: String { String(label.split(separator: " ").first ?? "") }
    private var word: String { label.split(separator: " ").dropFirst().joined(separator: " ") + " clean" }
    private var verse: (text: String, reference: String) { CleanTime.verse(for: days) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Eyebrow(text: "Clean-time milestone", color: Palette.light.gold)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .foregroundStyle(Color(hex: 0xF2EEE8))
                    .accessibilityLabel("Close")
            }
            Spacer(minLength: 12)
            ShareCard(number: number, word: word, verse: verse)
                .shadow(color: .black.opacity(0.6), radius: 25, y: 20)
            Spacer(minLength: 12)
            VStack(spacing: 10) {
                if let card {
                    ShareLink(item: card, preview: SharePreview("\(number) \(word)", image: card)) {
                        Label("Share this card", systemImage: "square.and.arrow.up")
                            .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color(hex: 0x1E2A3A))
                            .background(Palette.light.gold, in: .rect(cornerRadius: 14))
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        if groups.count == 1 { Task { await tell(groups[0]) } } else { pickGroup = true }
                    } label: {
                        Text(told.map { "Told \($0)" } ?? "Tell my group")
                            .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(Color(hex: 0xF2EEE8))
                            .background(Color(hex: 0x182A44), in: .rect(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
                    }
                    .disabled(groups.isEmpty || told != nil)
                    Button("Keep going") { dismiss() }
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Color(hex: 0x8FA3BA))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Color(hex: 0x0C1626).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: card != nil)
        .confirmationDialog("Tell which group?", isPresented: $pickGroup, titleVisibility: .visible) {
            ForEach(groups) { g in Button(g.name) { Task { await tell(g) } } }
        }
        .task { await load() }
    }

    private func load() async {
        let renderer = ImageRenderer(content: ShareCard(number: number, word: word, verse: verse).frame(width: 300))
        renderer.scale = 3
        if let ui = renderer.uiImage { card = Image(uiImage: ui) }

        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let flags = await UserFlags.get(uid)
        let shown = flags?.shown_clean_milestones ?? []
        if !shown.contains(days) { await UserFlags.set(uid, ["shown_clean_milestones": .array((shown + [days]).map(AnyJSON.integer))]) }
        let ids: [String] = ((try? await supabase.from("group_members").select("group_id").eq("user_id", value: uid)
            .execute().value as [GroupIdRow]) ?? []).map(\.group_id)
        if !ids.isEmpty {
            groups = (try? await supabase.from("groups").select("id, name, description, is_public").in("id", values: ids).execute().value) ?? []
        }
    }

    private func tell(_ g: ChatGroup) async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let first = session.profile?.firstName ?? ""
        let t = Dates.bookToday()
        let content = "\(number) \(word) today. \(days.formatted()) days, one at a time. Thank you for walking with me.\(first.isEmpty ? "" : " \u{2014} \(first)")"
        do {
            try await supabase.from("group_messages").insert([
                "group_id": AnyJSON.string(g.id), "user_id": .string(uid), "content": .string(content),
                "month": .integer(t.month), "day": .integer(t.day),
            ]).execute()
            told = g.name
        } catch {}
    }
}

struct ShareCard: View {
    let number: String
    let word: String
    let verse: (text: String, reference: String)

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "sunrise.fill").font(.system(size: 26)).foregroundStyle(Palette.light.gold)
                .frame(width: 64, height: 64)
                .background(Palette.light.gold.opacity(0.2), in: .circle)
                .overlay(Circle().stroke(Palette.light.gold.opacity(0.7), lineWidth: 1.5))
            VStack(spacing: 4) {
                Text(number).font(.serif(56, .bold)).monospacedDigit()
                Text(word.uppercased()).font(.caption.weight(.semibold)).kerning(2.2).foregroundStyle(Palette.light.gold)
            }
            Text("\u{201C}\(verse.text)\u{201D}").font(.serif(14.5, .regular)).italic().foregroundStyle(.white.opacity(0.85))
            Text(verse.reference.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(1.1).foregroundStyle(.white.opacity(0.6))
            Divider().overlay(.white.opacity(0.15))
            Text("The Uncovery Devotional · uncoverydevotional.com").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color(hex: 0xF2EEE8))
        .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 22)
        .frame(width: 300)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Color(hex: 0x2A5280), Color(hex: 0x1E3A52), Color(hex: 0x121F33)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Palette.light.gold.opacity(0.16)).frame(width: 180).offset(x: 20, y: 60)
                Circle().fill(Palette.light.gold.opacity(0.22)).frame(width: 112).offset(x: -14, y: 94)
            }
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
