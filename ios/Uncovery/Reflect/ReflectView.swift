import SwiftUI
import Supabase

/// app/reflect/[month]/[day]: after reading. The day's question, a private answer, and sharing
/// it with a group.
struct ReflectView: View {
    let route: ReaderRoute

    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var question = genericQuestion
    @State private var streak = 0
    @State private var text = ""
    @State private var saved = false
    @State private var saving = false
    @State private var groups: [ChatGroup] = []
    @State private var sharedTo: String?
    @State private var pickGroup = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if route.isToday {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(palette.accent, in: .circle)
                        Text(streak > 1 ? "Today counted. \(streak) days in a row." : "Today counted.")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Sit with this", color: palette.accent)
                    Text(question).font(.serif(24)).foregroundStyle(palette.ink)
                }
                if saved {
                    Label("Saved to your journal", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(palette.accent)
                } else {
                    TextField("Write a few honest lines. Only you will see this.", text: $text, axis: .vertical)
                        .lineLimit(5...14)
                        .padding(14)
                        .background(palette.card, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.lineStrong))
                    if let kind = Safety.match(text) { SafetyCardView(kind: kind) }
                    Button { Task { await save() } } label: {
                        Text(saving ? "Saving…" : "Save to my journal").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent).tint(palette.steel).controlSize(.large)
                    .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !groups.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Talk it over", color: palette.muted)
                        Button {
                            if groups.count == 1 { Task { await share(groups[0]) } } else { pickGroup = true }
                        } label: {
                            Label(sharedTo.map { "Shared with \($0)" } ?? (text.isEmpty ? "Ask your group this question" : "Share your answer with a group"),
                                  systemImage: sharedTo == nil ? "person.2.fill" : "checkmark")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.glass).controlSize(.large)
                        .disabled(sharedTo != nil)
                        Text("Your journal stays private. Only what you share here is posted.").font(.caption).foregroundStyle(palette.muted)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { AppBackground(forText: true) }
        .navigationTitle("Reflect")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .confirmationDialog("Share with which group?", isPresented: $pickGroup, titleVisibility: .visible) {
            ForEach(groups) { g in Button(g.name) { Task { await share(g) } } }
        }
        .task { await load() }
    }

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        async let q: QuestionRow? = try? supabase.from("devotions").select("title, reflection_question")
            .eq("month", value: route.month).eq("day", value: route.day).limit(1).single().execute().value
        async let reads: [ReadRow]? = try? supabase.from("devotion_reads").select("read_on, month, day").eq("user_id", value: uid)
            .order("read_on", ascending: false).limit(800).execute().value
        async let mem: [GroupIdRow]? = try? supabase.from("group_members").select("group_id").eq("user_id", value: uid).execute().value
        if let rq = (await q)?.reflection_question { question = rq }
        streak = Streaks.current(reads: (await reads ?? []).streakDates, graceDays: session.profile?.graceDaysUsed ?? [], today: Dates.localDateString())
        let ids = (await mem ?? []).map(\.group_id)
        if !ids.isEmpty {
            groups = (try? await supabase.from("groups").select("id, name, description, is_public").in("id", values: ids).execute().value) ?? []
        }
    }

    private func save() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        saving = true
        defer { saving = false }
        do {
            try await supabase.from("devotion_notes").insert([
                "user_id": AnyJSON.string(uid), "month": .integer(route.month), "day": .integer(route.day),
                "note": .string(text.trimmingCharacters(in: .whitespacesAndNewlines)), "selected_text": .string(question),
            ]).execute()
            saved = true
        } catch {}
    }

    private func share(_ g: ChatGroup) async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = "Today\u{2019}s question: \u{201C}\(question)\u{201D}\n\n\(answer.isEmpty ? "What do you think?" : answer)"
        do {
            try await supabase.from("group_messages").insert([
                "group_id": AnyJSON.string(g.id), "user_id": .string(uid), "content": .string(body),
                "month": .integer(route.month), "day": .integer(route.day),
            ]).execute()
            sharedTo = g.name
        } catch {}
    }
}
