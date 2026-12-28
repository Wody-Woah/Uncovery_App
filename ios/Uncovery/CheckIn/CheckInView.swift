import SwiftUI
import Charts
import Supabase

/// app/checkin: the evening check-in. One per local day; saving again updates it.
struct CheckInView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var ready = false
    @State private var existing = false
    @State private var stayedClean: Bool?
    @State private var mood: Int?
    @State private var gratitude = ""
    @State private var note = ""
    @State private var past: [CheckIn] = []
    @State private var saving = false
    @State private var saved = false
    @State private var offerReset = false
    @State private var error: String?
    @State private var showSupport = false

    private let today = Dates.localDateString()
    private var inRecovery: Bool { session.profile?.inRecovery ?? true }
    private var canSave: Bool { mood != nil && (!inRecovery || stayedClean != nil) }
    private var safety: Safety.Kind? { Safety.match(note) ?? Safety.match(gratitude) }

    var body: some View {
        NavigationStack {
            LockGate {
                Group {
                    if saved { doneView } else { form }
                }
                .background(palette.ground)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Eyebrow(text: "Evening check-in", color: palette.muted) }
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
            .task { await load() }
            .sheet(isPresented: $showSupport) { SupportView() }
            .confirmationDialog("A slip is a day, not a verdict.", isPresented: $offerReset, titleVisibility: .visible) {
                Button("Reset my clean date to today") { Task { await save(resetClean: true) } }
                Button("Keep my date, just save tonight") { Task { await save(resetClean: false) } }
                Button("Go back", role: .cancel) {}
            } message: {
                Text("Some people restart their count after a slip; some keep the date and note the day. Both are honest. Nothing changes unless you choose it.")
            }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    let first = session.profile?.firstName ?? ""
                    Text("How did today go\(first.isEmpty ? "" : ", \(first)")?").font(.serif(28)).foregroundStyle(palette.ink)
                    Text(existing ? "You already closed today. Change anything below and save again." : "Three taps. Private. Over time you\u{2019}ll see your own patterns.")
                        .font(.subheadline).foregroundStyle(palette.muted)
                }
                if !ready {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    if inRecovery {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Did you stay clean today?").font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
                            HStack(spacing: 10) {
                                choice("Yes", selected: stayedClean == true) { stayedClean = true }
                                choice("I slipped", selected: stayedClean == false) { stayedClean = false }
                            }
                            Text("A slip resets the counter if you want it to. It never resets your worth.")
                                .font(.caption).foregroundStyle(palette.muted)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("How are you feeling tonight?").font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
                        HStack(spacing: 8) {
                            ForEach(moods, id: \.value) { m in
                                Button { mood = m.value } label: {
                                    VStack(spacing: 5) {
                                        Circle().fill(Color(hex: m.color)).frame(width: 14, height: 14)
                                        Text(m.label).font(.caption2.weight(mood == m.value ? .semibold : .medium))
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .foregroundStyle(mood == m.value ? palette.ink : palette.muted)
                                    .background(mood == m.value ? palette.gold.opacity(0.15) : palette.card, in: .rect(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(mood == m.value ? palette.gold : palette.lineStrong, lineWidth: mood == m.value ? 2 : 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(mood == m.value ? .isSelected : [])
                            }
                        }
                    }
                    field("One thing you\u{2019}re grateful for", text: $gratitude, placeholder: "Even something small", lines: 1...2)
                    field("Anything you want to say about today? (optional)", text: $note, placeholder: "", lines: 3...8)
                    if let safety {
                        SafetyCardView(kind: safety)
                        Button("Open support") { showSupport = true }.buttonStyle(.glass).frame(maxWidth: .infinity)
                    } else if past.filter({ $0.checkinDate != today }).count >= 3 {
                        trend
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(palette.ink).padding(10)
                            .background(palette.sunrise.opacity(0.15), in: .rect(cornerRadius: 12))
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .safeAreaInset(edge: .bottom) {
            Button { closeDay() } label: {
                Text(saving ? "Saving…" : "Close the day").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.glassProminent)
            .tint(palette.gold)
            .foregroundStyle(Color(hex: 0x1E2A3A))
            .controlSize(.large)
            .disabled(!canSave || saving)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
    }

    private var trend: some View {
        let last = Array(past.filter { $0.checkinDate != today }.suffix(7))
        return HStack(spacing: 12) {
            if last.count >= 2 {
                Chart(Array(last.enumerated()), id: \.offset) { i, c in
                    LineMark(x: .value("Day", i), y: .value("Mood", c.mood))
                        .foregroundStyle(palette.gold).interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 1...5)
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(width: 48, height: 26)
                .accessibilityHidden(true)
            }
            Text(hint(last)).font(.caption).foregroundStyle(palette.ink.opacity(0.8))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 14)
    }

    private func hint(_ last: [CheckIn]) -> String {
        guard last.count >= 3 else { return "Three taps. Private. Over time you\u{2019}ll see your own patterns." }
        func avg(_ xs: ArraySlice<CheckIn>) -> Double { Double(xs.map(\.mood).reduce(0, +)) / Double(max(1, xs.count)) }
        let half = last.count / 2
        let trend = avg(last[half...]) - avg(last[..<half])
        let dir = trend > 0.3 ? "trend upward" : trend < -0.3 ? "have been heavier" : "hold steady"
        var rough = ""
        let roughDays = last.filter { $0.mood <= 2 }.map { c -> String in
            let (y, m, d) = Dates.parts(c.checkinDate)
            return Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!.formatted(.dateTime.weekday(.wide))
        }
        if let top = Dictionary(grouping: roughDays, by: { $0 }).max(by: { $0.value.count < $1.value.count }), top.value.count >= 2 {
            rough = " Rough nights cluster on \(top.key)s."
        }
        return "Your last \(last.count) evenings \(dir).\(rough)"
    }

    private var doneView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark").font(.title.weight(.bold)).foregroundStyle(palette.gold)
                .frame(width: 64, height: 64).background(palette.gold.opacity(0.15), in: .circle)
            Text("The day is closed.").font(.serif(28)).foregroundStyle(palette.ink)
            Text(stayedClean == false
                 ? "A slip is a day, not a verdict. Tomorrow\u{2019}s reading is ready in the morning, and support is here any time tonight."
                 : "Thank you for being honest with yourself. Rest well. Tomorrow\u{2019}s reading is ready in the morning.")
                .font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center).frame(maxWidth: 300)
            Button("Back to Today") { dismiss() }
                .buttonStyle(.glassProminent).tint(palette.gold).foregroundStyle(Color(hex: 0x1E2A3A)).controlSize(.large)
                .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.success, trigger: saved)
    }

    private func choice(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(selected ? .semibold : .medium))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(palette.ink)
                .background(selected ? palette.gold.opacity(0.15) : palette.card, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? palette.gold : palette.lineStrong, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String, lines: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
            TextField(placeholder, text: text, axis: .vertical)
                .lineLimit(lines)
                .padding(.horizontal, 14).padding(.vertical, 13)
                .background(palette.card, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.lineStrong))
        }
    }

    /// Showcase recordings (-showCheckIn): open as a fresh check-in instead of today's saved one,
    /// once per launch. Saving still updates today's row.
    private static var showcaseFresh: Bool {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-showCheckIn"), !freshUsed else { return false }
        freshUsed = true
        return true
        #else
        false
        #endif
    }
    private static var freshUsed = false

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let rows: [CheckIn] = (try? await supabase.from("check_ins").select("checkin_date, stayed_clean, mood, gratitude, note")
            .eq("user_id", value: uid).gte("checkin_date", value: Dates.addDays(today, -14)).order("checkin_date").execute().value) ?? []
        past = rows
        if let t = rows.first(where: { $0.checkinDate == today }), !Self.showcaseFresh {
            existing = true
            stayedClean = t.stayedClean
            mood = t.mood
            gratitude = t.gratitude ?? ""
            note = t.note ?? ""
        }
        ready = true
    }

    private func closeDay() {
        guard canSave else { return }
        if inRecovery && stayedClean == false && session.profile?.cleanDate != nil { offerReset = true; return }
        Task { await save(resetClean: false) }
    }

    private func save(resetClean: Bool) async {
        guard let uid = session.user?.id.uuidString.lowercased(), let mood else { return }
        saving = true
        defer { saving = false }
        error = nil
        let g = gratitude.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await supabase.from("check_ins").upsert([
                "user_id": AnyJSON.string(uid), "checkin_date": .string(today),
                "stayed_clean": inRecovery ? (stayedClean.map(AnyJSON.bool) ?? .null) : .null,
                "mood": .integer(mood), "gratitude": g.isEmpty ? .null : .string(g), "note": n.isEmpty ? .null : .string(n),
            ], onConflict: "user_id,checkin_date").execute()
        } catch {
            self.error = "Could not save tonight\u{2019}s check-in. Check your connection and try again."
            return
        }
        if resetClean {
            _ = try? await supabase.from("profiles").update([
                "clean_date": AnyJSON.string(today), "show_clean_date_card": .bool(true), "updated_at": .string(ISODate.now()),
            ]).eq("id", value: uid).execute()
            await UserFlags.set(uid, ["shown_clean_milestones": .array([])])
            await session.loadProfile()
        }
        saved = true
    }
}

/// app/checkin/history: every evening, newest first.
struct CheckInHistoryView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var rows: [CheckIn] = []
    @State private var loaded = false

    var body: some View {
        List {
            Group {
            if loaded && rows.isEmpty {
                Text("Your evening check-ins will show here. Tap the check-in card on Today after 7 PM.").foregroundStyle(palette.muted)
            }
            if rows.count >= 2 {
                Section("Last 30 evenings") {
                    Chart(rows.prefix(30).reversed()) { c in
                        LineMark(x: .value("Date", c.checkinDate), y: .value("Mood", c.mood))
                            .foregroundStyle(palette.gold).interpolationMethod(.catmullRom)
                        PointMark(x: .value("Date", c.checkinDate), y: .value("Mood", c.mood))
                            .foregroundStyle(Color(hex: moods[c.mood - 1].color))
                    }
                    .chartYScale(domain: 1...5)
                    .chartXAxis(.hidden)
                    .chartYAxis { AxisMarks(values: [1, 3, 5]) { v in AxisValueLabel { Text(moods[(v.as(Int.self) ?? 1) - 1].label) } } }
                    .frame(height: 140)
                    .accessibilityLabel("Mood over your last evenings")
                }
            }
            ForEach(rows) { c in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        let (y, m, d) = Dates.parts(c.checkinDate)
                        Text(Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                        Spacer()
                        Label(moods[c.mood - 1].label, systemImage: "circle.fill")
                            .font(.caption).foregroundStyle(palette.muted)
                            .labelStyle(MoodLabelStyle(color: Color(hex: moods[c.mood - 1].color)))
                    }
                    if let s = c.stayedClean { Text(s ? "Stayed clean" : "Slipped").font(.caption).foregroundStyle(palette.muted) }
                    if let g = c.gratitude { Text("Grateful for: \(g)").font(.footnote).foregroundStyle(palette.ink) }
                    if let n = c.note { Text(n).font(.footnote).foregroundStyle(palette.muted) }
                }
                .padding(.vertical, 4)
            }
                    }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .navigationTitle("Check-ins")
        .task {
            guard let uid = session.user?.id.uuidString.lowercased() else { return }
            rows = (try? await supabase.from("check_ins").select("checkin_date, stayed_clean, mood, gratitude, note")
                .eq("user_id", value: uid).order("checkin_date", ascending: false).limit(400).execute().value) ?? []
            loaded = true
        }
    }
}

private struct MoodLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(color).font(.system(size: 8))
            configuration.title
        }
    }
}
