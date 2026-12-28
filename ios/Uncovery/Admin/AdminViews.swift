import SwiftUI
import Charts
import Supabase

/// More → Admin, shown only to site admins (rows in `admins`). Mirrors the web's /admin pages:
/// devotions, author updates ("From George"), reports, users and analytics. RLS enforces access;
/// hiding the entry point is only for the interface.
struct AdminView: View {
    @Environment(\.palette) private var palette
    @State private var pending = 0
    @State private var bugs = 0

    var body: some View {
        List {
            Group {
                Section("Content") {
                    NavigationLink { DevotionsAdminView() } label: { Label("Devotions", systemImage: "book") }
                    NavigationLink { UpdatesAdminView() } label: { Label("Author updates", systemImage: "envelope.open") }
                }
                Section("Community") {
                    NavigationLink { ReportsAdminView() } label: {
                        HStack {
                            Label("Reports", systemImage: "exclamationmark.bubble")
                            Spacer()
                            if pending > 0 {
                                Text("\(pending)").font(.caption.weight(.bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 2).background(palette.sunrise, in: .capsule)
                            }
                        }
                    }
                    NavigationLink { BugReportsAdminView() } label: {
                        HStack {
                            Label("Bug reports", systemImage: "ladybug")
                            Spacer()
                            if bugs > 0 {
                                Text("\(bugs)").font(.caption.weight(.bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 2).background(palette.sunrise, in: .capsule)
                            }
                        }
                    }
                    NavigationLink { UsersAdminView() } label: { Label("Users", systemImage: "person.3") }
                }
                Section("Insights") {
                    NavigationLink { AnalyticsAdminView() } label: { Label("Analytics", systemImage: "chart.xyaxis.line") }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Admin")
        .task {
            pending = (try? await supabase.from("group_reports").select("id", head: true, count: .exact)
                .eq("status", value: "pending").execute().count) ?? 0
            bugs = await BugReportsAdminView.openCount()
        }
    }
}

private let monthNamesFull = ["January", "February", "March", "April", "May", "June", "July",
                              "August", "September", "October", "November", "December"]

private func daysIn(_ month: Int) -> Int {
    // The book has a Feb 29 entry, so February always offers 29 days.
    [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
}

// MARK: - Devotions

nonisolated struct AdminDevotionRow: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let month: Int
    let day: Int
    let title: String
    let published: Bool
}

nonisolated struct AdminDevotion: Decodable, Sendable {
    let id: String
    let month: Int
    let day: Int
    let title: String
    let verse_reference: String
    let verse_text: String?
    let body: String
    let prayer: String?
    let published: Bool
}

struct DevotionsAdminView: View {
    @Environment(\.palette) private var palette
    @State private var month = Dates.bookToday().month
    @State private var rows: [AdminDevotionRow] = []
    @State private var loading = true

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Month", selection: $month) {
                        ForEach(1...12, id: \.self) { Text(monthNamesFull[$0 - 1]).tag($0) }
                    }
                } footer: {
                    Text("\(rows.count) of \(daysIn(month)) days written · \(rows.filter { !$0.published }.count) drafts")
                }
                Section {
                    if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(1...daysIn(month), id: \.self) { d in
                        if let r = rows.first(where: { $0.day == d }) {
                            NavigationLink { DevotionEditView(id: r.id, month: month, day: d) } label: {
                                HStack(spacing: 12) {
                                    Text("\(d)").font(.subheadline.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(palette.muted).frame(width: 26, alignment: .trailing)
                                    Text(r.title).foregroundStyle(palette.ink).lineLimit(1)
                                    Spacer()
                                    if !r.published {
                                        Text("Draft").font(.caption2.weight(.semibold)).foregroundStyle(palette.sunrise)
                                    }
                                }
                            }
                        } else if !loading {
                            NavigationLink { DevotionEditView(id: nil, month: month, day: d) } label: {
                                HStack(spacing: 12) {
                                    Text("\(d)").font(.subheadline.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(palette.muted).frame(width: 26, alignment: .trailing)
                                    Text("Not written yet").foregroundStyle(palette.muted).italic()
                                }
                            }
                        }
                    }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Devotions")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: month) { await load() }
        .onAppear { Task { await load() } }
    }

    private func load() async {
        loading = true
        rows = (try? await supabase.from("devotions").select("id, month, day, title, published")
            .eq("month", value: month).order("day").execute().value) ?? []
        loading = false
    }
}

struct DevotionEditView: View {
    let id: String?
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var month: Int
    @State private var day: Int
    @State private var title = ""
    @State private var verseReference = ""
    @State private var verseText = ""
    @State private var bodyText = ""
    @State private var prayer = ""
    @State private var published = true
    @State private var loaded = false
    @State private var saving = false
    @State private var confirm = false
    @State private var error: String?
    @State private var saved = false

    init(id: String?, month: Int, day: Int) {
        self.id = id
        _month = State(initialValue: month)
        _day = State(initialValue: day)
        _loaded = State(initialValue: id == nil)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && !verseReference.trimmingCharacters(in: .whitespaces).isEmpty
            && !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving
    }

    var body: some View {
        Form {
            Group {
                Section("Date") {
                    Picker("Month", selection: $month) {
                        ForEach(1...12, id: \.self) { Text(monthNamesFull[$0 - 1]).tag($0) }
                    }
                    .onChange(of: month) { _, m in if day > daysIn(m) { day = daysIn(m) } }
                    Picker("Day", selection: $day) {
                        ForEach(1...daysIn(month), id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Published", isOn: $published).tint(palette.accent)
                }
                Section("Title and verse") {
                    TextField("Title", text: $title)
                    TextField("Verse reference (e.g. Luke 5:26)", text: $verseReference)
                    TextField("Verse text (optional)", text: $verseText, axis: .vertical).lineLimit(2...6)
                }
                Section {
                    TextEditor(text: $bodyText).frame(minHeight: 260).font(.serif(16, .regular))
                } header: {
                    Text("Devotion")
                } footer: {
                    Text("Leave a blank line between paragraphs. \(bodyText.split(whereSeparator: \.isWhitespace).count) words.")
                }
                Section("Prayer (optional)") {
                    TextEditor(text: $prayer).frame(minHeight: 110)
                }
                if let error {
                    Section { Text(error).foregroundStyle(palette.sunrise).font(.footnote) }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(id == nil ? "New devotion" : "Edit devotion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "Saving…" : saved ? "Saved" : "Save") {
                    if id == nil { Task { await save() } } else { confirm = true }
                }
                .disabled(!canSave || !loaded)
            }
        }
        .confirmationDialog("Save changes for everyone?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Save changes") { Task { await save() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Readers see the new text the next time they open \(monthNamesFull[month - 1]) \(day).")
        }
        .overlay { if !loaded { ProgressView() } }
        .task { await load() }
        .onChange(of: [title, verseReference, verseText, bodyText, prayer]) { saved = false }
    }

    private func load() async {
        guard let id, !loaded else { return }
        if let d: AdminDevotion = try? await supabase.from("devotions").select().eq("id", value: id).single().execute().value {
            month = d.month; day = d.day; title = d.title; verseReference = d.verse_reference
            verseText = d.verse_text ?? ""; bodyText = d.body; prayer = d.prayer ?? ""; published = d.published
        } else {
            error = "Couldn\u{2019}t load this devotion."
        }
        loaded = true
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        let verse = verseText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pray = prayer.trimmingCharacters(in: .whitespacesAndNewlines)
        let row: [String: AnyJSON] = [
            "month": .integer(month), "day": .integer(day),
            "title": .string(title.trimmingCharacters(in: .whitespaces)),
            "verse_reference": .string(verseReference.trimmingCharacters(in: .whitespaces)),
            "verse_text": verse.isEmpty ? .null : .string(verse),
            "body": .string(bodyText.trimmingCharacters(in: .whitespacesAndNewlines)),
            "prayer": pray.isEmpty ? .null : .string(pray),
            "published": .bool(published),
        ]
        do {
            if let id {
                try await supabase.from("devotions").update(row).eq("id", value: id).execute()
                saved = true
            } else {
                try await supabase.from("devotions").insert(row).execute()
                dismiss()
            }
        } catch {
            let text = "\(error)"
            self.error = text.contains("23505") || text.lowercased().contains("unique")
                ? "Another devotion already exists for \(monthNamesFull[month - 1]) \(day). Choose a different date."
                : "Couldn\u{2019}t save. Check your connection and try again."
        }
    }
}

// MARK: - Author updates

nonisolated struct AdminUpdateRow: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let title: String
    let body: String?
    let published: Bool
    let pinned: Bool?
    let published_at: String?
    let created_at: String
}

struct UpdatesAdminView: View {
    @Environment(\.palette) private var palette
    @State private var rows: [AdminUpdateRow] = []
    @State private var loading = true

    var body: some View {
        List {
            Group {
                if rows.isEmpty && !loading {
                    Text("No updates yet. Tap + to write the first one.").foregroundStyle(palette.muted)
                }
                ForEach(rows) { u in
                    NavigationLink { UpdateEditView(existing: u) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if u.pinned == true { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(palette.accent) }
                                Text(u.title).foregroundStyle(palette.ink).lineLimit(2)
                            }
                            HStack(spacing: 6) {
                                Text(u.published ? "Published" : "Draft").font(.caption.weight(.semibold))
                                    .foregroundStyle(u.published ? palette.accent : palette.sunrise)
                                Text(ISODate.short(u.published_at ?? u.created_at)).font(.caption).foregroundStyle(palette.muted)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Author updates")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { UpdateEditView(existing: nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New update")
            }
        }
        .onAppear { Task { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        rows = (try? await supabase.from("author_updates").select("id, title, body, published, pinned, published_at, created_at")
            .order("created_at", ascending: false).execute().value) ?? []
        loading = false
    }
}

struct UpdateEditView: View {
    let existing: AdminUpdateRow?
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var bodyText: String
    @State private var published: Bool
    @State private var pinned: Bool
    @State private var saving = false
    @State private var confirmPublish = false
    @State private var error: String?

    init(existing: AdminUpdateRow?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _bodyText = State(initialValue: existing?.body ?? "")
        _published = State(initialValue: existing?.published ?? false)
        _pinned = State(initialValue: existing?.pinned ?? false)
    }

    /// Publishing something that wasn't live before puts it in front of every reader.
    private var goesLive: Bool { published && !(existing?.published ?? false) }

    var body: some View {
        Form {
            Group {
                Section {
                    TextField("Title", text: $title, axis: .vertical).font(.serif(18))
                    TextEditor(text: $bodyText).frame(minHeight: 240)
                } footer: {
                    Text("Shown on Today as \u{201C}From George\u{201D} and in Updates.")
                }
                Section {
                    Toggle("Published", isOn: $published).tint(palette.accent)
                    Toggle("Pinned to the top", isOn: $pinned).tint(palette.accent)
                } footer: {
                    Text(published ? "Everyone can read it." : "Only admins can see drafts.")
                }
                if let error { Section { Text(error).foregroundStyle(palette.sunrise).font(.footnote) } }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(existing == nil ? "New update" : "Edit update")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "Saving…" : "Save") { if goesLive { confirmPublish = true } else { Task { await save() } } }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            }
        }
        .confirmationDialog("Publish to everyone?", isPresented: $confirmPublish, titleVisibility: .visible) {
            Button("Publish") { Task { await save() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every reader will see this on Today.")
        }
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        let publishedAt: AnyJSON = published ? .string(existing?.published_at ?? ISODate.now()) : .null
        let row: [String: AnyJSON] = [
            "title": .string(title.trimmingCharacters(in: .whitespaces)),
            "body": .string(bodyText.trimmingCharacters(in: .whitespacesAndNewlines)),
            "published": .bool(published), "pinned": .bool(pinned), "published_at": publishedAt,
        ]
        do {
            if let existing {
                try await supabase.from("author_updates").update(row).eq("id", value: existing.id).execute()
            } else {
                try await supabase.from("author_updates").insert(row).execute()
            }
            dismiss()
        } catch {
            self.error = "Couldn\u{2019}t save. Check your connection and try again."
        }
    }
}

// MARK: - Reports

nonisolated struct AdminReport: Decodable, Sendable, Identifiable {
    let id: String
    let group_id: String
    let reporter_user_id: String?
    let reported_user_id: String?
    let message_content: String?
    let reason: String?
    let reason_note: String?
    let status: String
    let created_at: String
}

nonisolated struct NameRow: Decodable, Sendable { let id: String; let name: String? }
nonisolated struct DisplayNameRow: Decodable, Sendable { let id: String; let display_name: String? }
nonisolated struct BanRow: Decodable, Sendable { let group_id: String; let user_id: String }

struct ReportsAdminView: View {
    @Environment(\.palette) private var palette
    @State private var status = "pending"
    @State private var reports: [AdminReport] = []
    @State private var groups: [String: String] = [:]
    @State private var names: [String: String] = [:]
    @State private var bans: Set<String> = []
    @State private var loading = true
    @State private var banTarget: AdminReport?
    @State private var busy: String?
    @State private var banFailed = false

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Status", selection: $status) {
                        Text("Pending").tag("pending")
                        Text("Resolved").tag("resolved")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if reports.isEmpty && !loading {
                    Text(status == "pending" ? "Nothing to review. The community is quiet." : "No resolved reports yet.")
                        .foregroundStyle(palette.muted)
                }
                ForEach(reports) { r in
                    Section { card(r) }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: status) { await load() }
        .alert("The ban didn\u{2019}t go through", isPresented: $banFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was changed. Check your connection and try again.")
        }
        .refreshable { await load() }
        .confirmationDialog("Ban \(banTarget.flatMap { name($0.reported_user_id) } ?? "this person") from \(banTarget.map { groups[$0.group_id] ?? "the group" } ?? "the group")?",
                            isPresented: Binding(get: { banTarget != nil }, set: { if !$0 { banTarget = nil } }), titleVisibility: .visible) {
            Button("Ban and remove their messages", role: .destructive) { if let r = banTarget { Task { await ban(r) } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They\u{2019}re removed from the group, can\u{2019}t rejoin, and their messages in it are deleted. You can unban them here later.")
        }
    }

    private func name(_ id: String?) -> String {
        guard let id else { return "Deleted account" }
        return names[id].flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown"
    }

    @ViewBuilder
    private func card(_ r: AdminReport) -> some View {
        let banned = r.reported_user_id.map { bans.contains("\(r.group_id)|\($0)") } ?? false
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(groups[r.group_id] ?? "Group").font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                Spacer()
                Text(ISODate.short(r.created_at)).font(.caption).foregroundStyle(palette.muted)
            }
            VStack(alignment: .leading, spacing: 6) {
                // Replies are stored with a "> Name: quote" first line; show it as a quote.
                let raw = r.message_content ?? ""
                let first = raw.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                if let q = first.first, q.hasPrefix("> ") {
                    Text(q.dropFirst(2)).font(.caption).foregroundStyle(palette.muted)
                        .padding(.leading, 8).overlay(alignment: .leading) { Rectangle().fill(palette.lineStrong).frame(width: 2) }
                    Text(first.count > 1 ? first[1].trimmingCharacters(in: .whitespacesAndNewlines) : "").font(.body).foregroundStyle(palette.ink)
                } else {
                    Text(raw.isEmpty ? "(message removed)" : raw).font(.body).foregroundStyle(palette.ink)
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.ground, in: .rect(cornerRadius: 10))
            Text("\(name(r.reported_user_id)) · reported by \(name(r.reporter_user_id))").font(.footnote).foregroundStyle(palette.ink)
            if let reason = r.reason {
                Text(reason + (r.reason_note.map { ": \($0)" } ?? "")).font(.footnote).foregroundStyle(palette.muted)
            }
            HStack(spacing: 10) {
                if r.status == "pending" {
                    Button("Dismiss") { Task { await dismissReport(r) } }.buttonStyle(.glass)
                }
                if banned {
                    Button("Unban") { Task { await unban(r) } }.buttonStyle(.glass)
                    Text("Banned").font(.caption.weight(.semibold)).foregroundStyle(palette.sunrise)
                } else if r.reported_user_id != nil {
                    Button("Ban", role: .destructive) { banTarget = r }.buttonStyle(.glassProminent).tint(palette.sunrise)
                }
                Spacer()
                if busy == r.id { ProgressView() }
            }
            .disabled(busy != nil)
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        reports = (try? await supabase.from("group_reports")
            .select("id, group_id, reporter_user_id, reported_user_id, message_content, reason, reason_note, status, created_at")
            .eq("status", value: status).order("created_at", ascending: false).limit(100).execute().value) ?? []
        let gids = Array(Set(reports.map(\.group_id)))
        let uids = Array(Set(reports.flatMap { [$0.reporter_user_id, $0.reported_user_id].compactMap { $0 } }))
        guard !gids.isEmpty else { return }
        async let g: [NameRow]? = try? supabase.from("groups").select("id, name").in("id", values: gids).execute().value
        async let p: [DisplayNameRow]? = try? supabase.from("public_profiles").select("id, display_name").in("id", values: uids).execute().value
        async let b: [BanRow]? = try? supabase.from("group_bans").select("group_id, user_id").in("group_id", values: gids).execute().value
        groups = Dictionary(((await g) ?? []).map { ($0.id, $0.name ?? "Group") }, uniquingKeysWith: { a, _ in a })
        names = Dictionary(((await p) ?? []).map { ($0.id, $0.display_name ?? "") }, uniquingKeysWith: { a, _ in a })
        bans = Set(((await b) ?? []).map { "\($0.group_id)|\($0.user_id)" })
    }

    private func dismissReport(_ r: AdminReport) async {
        busy = r.id
        defer { busy = nil }
        do {
            try await supabase.from("group_reports").update(["status": "resolved"]).eq("id", value: r.id).execute()
            reports.removeAll { $0.id == r.id }
        } catch {}
    }

    private func ban(_ r: AdminReport) async {
        guard let uid = r.reported_user_id else { return }
        busy = r.id
        defer { busy = nil }
        // Ban first; only resolve the report once the ban and the removal both went through.
        do {
            try await supabase.from("group_bans").upsert(
                ["group_id": AnyJSON.string(r.group_id), "user_id": .string(uid), "reason": .string("Banned via report")],
                onConflict: "group_id,user_id").execute()
            try await supabase.from("group_members").delete().eq("group_id", value: r.group_id).eq("user_id", value: uid).execute()
        } catch {
            banFailed = true
            return
        }
        bans.insert("\(r.group_id)|\(uid)")
        _ = try? await supabase.from("group_messages").delete().eq("group_id", value: r.group_id).eq("user_id", value: uid).execute()
        guard (try? await supabase.from("group_reports").update(["status": "resolved"]).eq("id", value: r.id).execute()) != nil else {
            banFailed = true
            return
        }
        if status == "pending" { reports.removeAll { $0.id == r.id } }
    }

    private func unban(_ r: AdminReport) async {
        guard let uid = r.reported_user_id else { return }
        busy = r.id
        defer { busy = nil }
        do {
            try await supabase.from("group_bans").delete().eq("group_id", value: r.group_id).eq("user_id", value: uid).execute()
            bans.remove("\(r.group_id)|\(uid)")
        } catch {}
    }
}

// MARK: - Users

// MARK: - Bug reports

nonisolated struct AdminBugReport: Decodable, Sendable, Identifiable {
    let id: String
    let user_id: String?
    let body: String
    let app_version: String?
    let device: String?
    let platform: String
    let status: String
    let created_at: String
}

struct BugReportsAdminView: View {
    @Environment(\.palette) private var palette
    @State private var status = "open"
    @State private var rows: [AdminBugReport] = []
    @State private var names: [String: String] = [:]
    @State private var loading = true
    @State private var failed = false

    static func openCount() async -> Int {
        (try? await supabase.from("bug_reports").select("id", head: true, count: .exact)
            .eq("status", value: "open").execute().count) ?? 0
    }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Status", selection: $status) {
                        Text("Open").tag("open")
                        Text("Resolved").tag("resolved")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if rows.isEmpty && !loading {
                    Text(status == "open" ? "No open bug reports." : "No resolved bug reports yet.")
                        .foregroundStyle(palette.muted)
                }
                ForEach(rows) { r in
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(r.user_id.flatMap { names[$0] } ?? (r.user_id == nil ? "Deleted account" : "Unknown"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                                Spacer()
                                Text(ISODate.short(r.created_at)).font(.caption).foregroundStyle(palette.muted)
                            }
                            Text(r.body).font(.body).foregroundStyle(palette.ink).textSelection(.enabled)
                            Text([r.platform == "ios" ? "iPhone app" : "Website", r.app_version.map { "v\($0)" }, r.device]
                                .compactMap { $0 }.joined(separator: " \u{00B7} "))
                                .font(.caption2).foregroundStyle(palette.muted)
                        }
                        .padding(.vertical, 4)
                        .swipeActions {
                            if r.status == "open" {
                                Button("Resolve") { Task { await setStatus(r, "resolved") } }.tint(.green)
                            } else {
                                Button("Reopen") { Task { await setStatus(r, "open") } }.tint(palette.steel)
                            }
                        }
                    }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Bug reports")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: status) { await load() }
        .refreshable { await load() }
        .alert("That didn\u{2019}t save", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again.")
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        rows = (try? await supabase.from("bug_reports")
            .select("id, user_id, body, app_version, device, platform, status, created_at")
            .eq("status", value: status).order("created_at", ascending: false).limit(200).execute().value) ?? []
        let uids = Array(Set(rows.compactMap(\.user_id)))
        guard !uids.isEmpty else { return }
        let p: [DisplayNameRow] = (try? await supabase.from("public_profiles").select("id, display_name")
            .in("id", values: uids).execute().value) ?? []
        names = Dictionary(p.compactMap { r in r.display_name.flatMap { $0.isEmpty ? nil : (r.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    private func setStatus(_ r: AdminBugReport, _ next: String) async {
        let before = rows
        withAnimation { rows.removeAll { $0.id == r.id } }
        struct Change: Encodable { let status: String; let resolved_at: String? }
        let change = Change(status: next, resolved_at: next == "resolved" ? ISO8601DateFormatter().string(from: .now) : nil)
        do {
            try await supabase.from("bug_reports").update(change).eq("id", value: r.id).execute()
        } catch {
            rows = before
            failed = true
        }
    }
}

nonisolated struct AdminUser: Decodable, Sendable, Identifiable {
    let id: String
    let email: String?
    let created_at: String?
    let last_sign_in_at: String?
    let display_name: String?
    let total_reads: Int?
    let last_read: String?
    let is_admin: Bool?
}

struct UsersAdminView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var users: [AdminUser] = []
    @State private var query = ""
    @State private var sort = "newest"
    @State private var loading = true
    @State private var adminTarget: AdminUser?
    @State private var deleteTarget: AdminUser?
    @State private var error: String?

    private var me: String { session.user?.id.uuidString.lowercased() ?? "" }

    private var shown: [AdminUser] {
        let q = query.lowercased()
        let filtered = q.isEmpty ? users : users.filter {
            ($0.display_name ?? "").lowercased().contains(q) || ($0.email ?? "").lowercased().contains(q)
        }
        switch sort {
        case "reads": return filtered.sorted { ($0.total_reads ?? 0) > ($1.total_reads ?? 0) }
        case "name": return filtered.sorted { label($0).localizedCaseInsensitiveCompare(label($1)) == .orderedAscending }
        default: return filtered.sorted { ($0.created_at ?? "") > ($1.created_at ?? "") }
        }
    }

    private func label(_ u: AdminUser) -> String {
        (u.display_name ?? "").isEmpty ? (u.email ?? "Unknown") : u.display_name!
    }

    var body: some View {
        List {
            Group {
                Section {
                    Picker("Sort", selection: $sort) {
                        Text("Newest").tag("newest")
                        Text("Most reads").tag("reads")
                        Text("Name").tag("name")
                    }
                } footer: {
                    Text("\(users.count) people · \(users.filter { $0.is_admin == true }.count) admins")
                }
                if let error { Section { Text(error).foregroundStyle(palette.sunrise).font(.footnote) } }
                Section {
                    if loading { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(shown) { u in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(label(u)).foregroundStyle(palette.ink)
                                    if u.is_admin == true {
                                        Text("Admin").font(.caption2.weight(.bold)).foregroundStyle(palette.accent)
                                    }
                                }
                                if !(u.display_name ?? "").isEmpty, let email = u.email {
                                    Text(email).font(.caption).foregroundStyle(palette.muted)
                                }
                                Text("\(u.total_reads ?? 0) reads · joined \(u.created_at.map(ISODate.short) ?? "—")\(u.last_read.map { " · last read \($0)" } ?? "")")
                                    .font(.caption).foregroundStyle(palette.muted)
                            }
                            Spacer()
                            if u.id != me {
                                Menu {
                                    Button(u.is_admin == true ? "Remove admin" : "Make admin", systemImage: "key") { adminTarget = u }
                                    Button("Delete account", systemImage: "trash", role: .destructive) { deleteTarget = u }
                                } label: {
                                    Image(systemName: "ellipsis").frame(width: 32, height: 32)
                                }
                                .accessibilityLabel("Actions for \(label(u))")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .searchable(text: $query, prompt: "Name or email")
        .navigationTitle("Users")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(adminTarget.map { $0.is_admin == true ? "Remove admin from \(label($0))?" : "Make \(label($0)) an admin?" } ?? "",
                            isPresented: Binding(get: { adminTarget != nil }, set: { if !$0 { adminTarget = nil } }), titleVisibility: .visible) {
            Button(adminTarget?.is_admin == true ? "Remove admin" : "Make admin") { if let u = adminTarget { Task { await toggleAdmin(u) } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(adminTarget?.is_admin == true ? "They lose access to these admin tools." : "Admins can edit devotions, post updates, ban people and delete accounts.")
        }
        .confirmationDialog(deleteTarget.map { "Delete \(label($0))\u{2019}s account?" } ?? "",
                            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
            Button("Delete permanently", role: .destructive) { if let u = deleteTarget { Task { await delete(u) } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes their account and everything they created. It can\u{2019}t be undone.")
        }
    }

    private func load() async {
        do {
            users = try await supabase.rpc("admin_get_users").execute().value
            error = nil
        } catch {
            self.error = "Couldn\u{2019}t load users."
        }
        loading = false
    }

    private func toggleAdmin(_ u: AdminUser) async {
        do {
            try await supabase.rpc("admin_toggle_admin", params: ["target_user_id": u.id]).execute()
            await load()
        } catch { self.error = "Couldn\u{2019}t change admin access." }
    }

    private func delete(_ u: AdminUser) async {
        do {
            try await supabase.rpc("admin_delete_user", params: ["target_user_id": u.id]).execute()
            users.removeAll { $0.id == u.id }
        } catch { self.error = "Couldn\u{2019}t delete that account." }
    }
}

// MARK: - Analytics

nonisolated struct DayCount: Decodable, Sendable, Identifiable {
    let date: String
    let count: Int
    var id: String { date }
}

nonisolated struct AnalyticsData: Decodable, Sendable {
    let dau: [DayCount]?
    let signups: [DayCount]?
    let reads: [DayCount]?
    let messages: [DayCount]?
}

struct AnalyticsAdminView: View {
    @Environment(\.palette) private var palette
    @State private var days = 14
    @State private var data: AnalyticsData?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Range", selection: $days) {
                    Text("7 days").tag(7)
                    Text("14 days").tag(14)
                    Text("30 days").tag(30)
                }
                .pickerStyle(.segmented)
                if let error { Text(error).font(.footnote).foregroundStyle(palette.sunrise) }
                chart("Daily active people", data?.dau, palette.accent, average: true)
                chart("New signups", data?.signups, Color(hex: 0x3E8E6E))
                chart("Devotion reads", data?.reads, palette.gold)
                chart("Messages sent", data?.messages, Color(hex: 0x7A5FB0))
            }
            .padding(18)
        }
        .background { AppBackground() }
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: days) { await load() }
    }

    /// Every day in the range, zero-filled, oldest first.
    private func filled(_ points: [DayCount]?) -> [DayCount] {
        let map = Dictionary((points ?? []).map { ($0.date, $0.count) }, uniquingKeysWith: +)
        let today = Dates.localDateString()
        return (0..<days).reversed().map { back in
            let d = Dates.addDays(today, -back)
            return DayCount(date: d, count: map[d] ?? 0)
        }
    }

    private func chart(_ title: String, _ points: [DayCount]?, _ color: Color, average: Bool = false) -> some View {
        let series = filled(points)
        let total = series.map(\.count).reduce(0, +)
        // Counting back from today keeps the newest day labelled and the first label off the edge.
        let step = max(1, days / 4)
        let ticks = series.indices.filter { (series.count - 1 - $0) % step == 0 && $0 > 0 }.map { series[$0].date }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                Spacer()
                Text(average ? "\((Double(total) / Double(max(1, days))).formatted(.number.precision(.fractionLength(1)))) a day" : "\(total.formatted()) total")
                    .font(.caption).foregroundStyle(palette.muted)
            }
            Chart(series) { p in
                AreaMark(x: .value("Day", p.date), y: .value("Count", p.count))
                    .foregroundStyle(color.opacity(0.18)).interpolationMethod(.monotone)
                LineMark(x: .value("Day", p.date), y: .value("Count", p.count))
                    .foregroundStyle(color).interpolationMethod(.monotone)
            }
            .chartXAxis {
                AxisMarks(values: ticks) { v in
                    AxisValueLabel {
                        if let s = v.as(String.self) {
                            let (_, m, d) = Dates.parts(s)
                            Text("\(monthNamesFull[m - 1].prefix(3)) \(d)")
                        }
                    }
                }
            }
            .frame(height: 140)
            .redacted(reason: data == nil ? .placeholder : [])
        }
        .padding(14)
        .cardSurface(radius: 16)
    }

    private func load() async {
        do {
            data = try await supabase.rpc("admin_get_analytics", params: ["days_back": days]).execute().value
            error = nil
        } catch {
            self.error = "Couldn\u{2019}t load analytics."
        }
    }
}
