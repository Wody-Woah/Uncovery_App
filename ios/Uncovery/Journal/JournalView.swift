import SwiftUI
import LocalAuthentication
import Supabase

/// Face ID (or passcode) lock for the journal and check-ins: the iOS stand-in for the web PIN.
/// Unlocking lasts until the app goes to the background.
@Observable
final class AppLock {
    static let key = "uncovery_lock_enabled"
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: Self.key) } }
    private(set) var unlocked = false

    init() { enabled = UserDefaults.standard.bool(forKey: Self.key) }

    var isOpen: Bool { !enabled || unlocked }

    func lock() { unlocked = false }

    /// The phone has Face ID, Touch ID or a passcode. Without one the lock can't protect anything.
    static var deviceCanLock: Bool {
        var err: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
    }

    @discardableResult
    func authenticate(reason: String = "Unlock your journal and check-ins") async -> Bool {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { unlocked = true; return true }
        let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        unlocked = ok
        return ok
    }
}

struct LockGate<Content: View>: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.palette) private var palette
    @ViewBuilder let content: Content

    var body: some View {
        if lock.isOpen {
            content
        } else {
            VStack(spacing: 16) {
                Image(systemName: "lock.fill").font(.title2).foregroundStyle(palette.accent)
                    .frame(width: 56, height: 56).background(palette.card, in: .circle)
                Text("Locked").font(.serif(22)).foregroundStyle(palette.ink)
                Text("Your journal and check-ins are private to this phone.").font(.subheadline).foregroundStyle(palette.muted)
                Button("Unlock") { Task { await lock.authenticate() } }
                    .buttonStyle(.glassProminent).tint(palette.steel).controlSize(.large)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { AppBackground() }
            .task { await lock.authenticate() }
        }
    }
}

/// app/journal: private notes, highlights and answers to the day's question.
struct JournalView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var path = NavigationPath()
    @State private var ready = false
    @State private var notes: [JournalNote] = []
    @State private var question = genericQuestion
    @State private var checkinCount: Int?
    @State private var composing = false
    @State private var editing: JournalNote?
    @State private var deleting: JournalNote?

    var body: some View {
        NavigationStack(path: $path) {
            LockGate {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Private. Only you can see this.").font(.subheadline).foregroundStyle(palette.muted).readableOnPhoto()
                        shortcuts
                        if !ready {
                            ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 16).fill(palette.card).frame(height: 110) }
                        } else if notes.isEmpty {
                            VStack(spacing: 10) {
                                Text("A place for what stirs").font(.serif(20)).foregroundStyle(palette.ink)
                                Text("Answer the day\u{2019}s question after reading, or tap + to write anything. Nothing here is visible to anyone else.")
                                    .font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 24).padding(.vertical, 40)
                            .frame(maxWidth: .infinity)
                            .cardSurface(radius: 16)
                        } else {
                            ForEach(notes) { n in entry(n) }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .background { AppBackground() }
                .refreshable { await load() }
                .task { await load() }
            }
            .navigationTitle("Journal")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { composing = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New entry")
                }
            }
            .navigationDestination(for: ReaderRoute.self) { r in ReaderView(route: r) }
            .sheet(isPresented: $composing) {
                NoteComposer(title: "New entry", prompt: question, initial: "") { text in await add(text) }
            }
            .sheet(item: $editing) { n in
                NoteComposer(title: "Edit entry", prompt: n.selectedText, initial: n.note ?? "") { text in await save(n, text) }
            }
            .confirmationDialog("Delete this entry?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let n = deleting { Task { await remove(n) } } }
            } message: { Text("This can\u{2019}t be undone.") }
        }
    }

    private var shortcuts: some View {
        HStack(spacing: 10) {
            NavigationLink { CheckInHistoryView() } label: {
                shortcut("heart.fill", palette.gold, "Check-ins", checkinCount.map { "\($0) so far" } ?? "Evening history")
            }
            NavigationLink { BookmarksView() } label: {
                shortcut("bookmark.fill", palette.accent, "Bookmarks", "Saved devotions")
            }
        }
        .buttonStyle(.plain)
    }

    private func shortcut(_ icon: String, _ tint: Color, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.footnote).foregroundStyle(tint)
                .frame(width: 32, height: 32).background(tint.opacity(0.15), in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(palette.ink)
                Text(sub).font(.caption2).foregroundStyle(palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .cardSurface(radius: 16)
    }

    private func entry(_ n: JournalNote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NavigationLink(value: ReaderRoute(month: n.month, day: n.day, isToday: false)) {
                    HStack(spacing: 3) {
                        Eyebrow(text: "\(monthNames[n.month - 1]) \(n.day)", color: palette.accent)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.accent)
                    }
                }
                Spacer()
                if let d = ISODate.parse(n.createdAt) {
                    Text(d.formatted(.dateTime.month(.abbreviated).day().year())).font(.caption2).foregroundStyle(palette.muted)
                }
            }
            if let sel = n.selectedText, !sel.isEmpty {
                Text(sel)
                    .font(n.note == nil ? .serif(15, .regular) : .footnote.italic())
                    .foregroundStyle(n.note == nil ? palette.ink : palette.muted)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(palette.lineStrong).frame(width: 2) }
            }
            if let note = n.note, !note.isEmpty {
                Text(note).font(.system(size: 15)).foregroundStyle(palette.ink).textSelection(.enabled)
            }
            HStack(spacing: 16) {
                if n.note != nil { Button("Edit") { editing = n }.foregroundStyle(palette.link) }
                Spacer()
                Button("Delete") { deleting = n }.foregroundStyle(palette.muted)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(16)
        .cardSurface(radius: 16)
    }

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let t = Dates.bookToday()
        async let ns: [JournalNote]? = try? supabase.from("devotion_notes").select("id, month, day, note, selected_text, created_at")
            .eq("user_id", value: uid).order("created_at", ascending: false).execute().value
        async let q: QuestionRow? = try? supabase.from("devotions").select("title, reflection_question")
            .eq("month", value: t.month).eq("day", value: t.day).limit(1).single().execute().value
        async let c = try? supabase.from("check_ins").select("id", head: true, count: .exact).eq("user_id", value: uid).execute().count
        notes = await ns ?? notes
        if let rq = (await q)?.reflection_question { question = rq }
        checkinCount = await c ?? nil
        ready = true
    }

    private func add(_ text: String) async -> Bool {
        guard let uid = session.user?.id.uuidString.lowercased() else { return false }
        let t = Dates.bookToday()
        if let n: JournalNote = try? await supabase.from("devotion_notes")
            .insert(["user_id": AnyJSON.string(uid), "month": .integer(t.month), "day": .integer(t.day),
                     "note": .string(text), "selected_text": .string(question)])
            .select("id, month, day, note, selected_text, created_at").single().execute().value {
            notes.insert(n, at: 0)
            return true
        }
        return false
    }

    private func save(_ n: JournalNote, _ text: String) async -> Bool {
        guard (try? await supabase.from("devotion_notes").update(["note": text]).eq("id", value: n.id).execute()) != nil else { return false }
        if let i = notes.firstIndex(where: { $0.id == n.id }) { notes[i].note = text }
        return true
    }

    private func remove(_ n: JournalNote) async {
        _ = try? await supabase.from("devotion_notes").delete().eq("id", value: n.id).execute()
        notes.removeAll { $0.id == n.id }
    }
}

/// Writing sheet used by the journal and the reflect screen. Shows the safety card when needed.
struct NoteComposer: View {
    let title: String
    let prompt: String?
    let initial: String
    /// Returns whether it saved; the sheet stays open with the text if not.
    let onSave: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var text = ""
    @State private var saving = false
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let prompt, !prompt.isEmpty {
                        Eyebrow(text: "Today\u{2019}s question", color: palette.accent)
                        Text(prompt).font(.serif(17, .regular)).foregroundStyle(palette.ink)
                    }
                    TextField("Write a few honest lines…", text: $text, axis: .vertical)
                        .lineLimit(6...20)
                        .focused($focused)
                        .padding(14)
                        .background(palette.card, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.lineStrong))
                    if failed {
                        Text("Couldn\u{2019}t save. Check your connection and tap Save again; your words are still here.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    if let kind = Safety.match(text) { SafetyCardView(kind: kind) }
                }
                .padding(20)
            }
            .background { AppBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        saving = true
                        failed = false
                        Task {
                            if await onSave(text.trimmingCharacters(in: .whitespacesAndNewlines)) { dismiss() } else { failed = true; saving = false }
                        }
                    }
                    .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { text = initial; focused = true }
        }
    }
}

/// app/bookmarks: saved devotions.
struct BookmarksView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var rows: [(month: Int, day: Int, title: String)] = []
    @State private var loaded = false

    var body: some View {
        List {
            Group {
            if loaded && rows.isEmpty {
                Text("Tap the bookmark while reading to save a devotion here.").foregroundStyle(palette.muted)
            }
            ForEach(rows, id: \.title) { r in
                NavigationLink(value: ReaderRoute(month: r.month, day: r.day, isToday: false)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.serif(16, .regular)).foregroundStyle(palette.ink)
                        Text("\(monthNames[r.month - 1]) \(r.day)").font(.caption).foregroundStyle(palette.muted)
                    }
                }
            }
                    }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Bookmarks")
        .task { await load() }
    }

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        struct B: Decodable { let month: Int; let day: Int }
        struct T: Decodable { let month: Int; let day: Int; let title: String }
        let bs: [B] = (try? await supabase.from("bookmarks").select("month, day").eq("user_id", value: uid)
            .order("created_at", ascending: false).execute().value) ?? []
        var out: [(Int, Int, String)] = []
        if !bs.isEmpty {
            let months = Array(Set(bs.map(\.month)))
            let ts: [T] = (try? await supabase.from("devotions").select("month, day, title").in("month", values: months).execute().value) ?? []
            let titles = Dictionary(ts.map { ("\($0.month)-\($0.day)", $0.title) }, uniquingKeysWith: { a, _ in a })
            out = bs.map { ($0.month, $0.day, titles["\($0.month)-\($0.day)"] ?? "\(monthNames[$0.month - 1]) \($0.day)") }
        }
        rows = out.map { (month: $0.0, day: $0.1, title: $0.2) }
        loaded = true
    }
}
