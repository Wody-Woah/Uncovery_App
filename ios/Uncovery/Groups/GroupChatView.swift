import SwiftUI
import Supabase

/// Live chat state for one group (app/groups/[id]/page.tsx).
@Observable
final class ChatModel {
    struct Reaction: Hashable { var count: Int; var mine: Bool }

    let groupId: String
    var uid = ""
    private(set) var group: ChatGroup?
    private(set) var messages: [GroupMessage] = []
    private(set) var profiles: [String: MiniProfile] = [:]
    private(set) var members: [String] = []
    private(set) var readToday = 0
    private(set) var reactions: [String: [String: Reaction]] = [:]
    private(set) var blocked: Set<String> = []
    private(set) var question = genericQuestion
    private(set) var devotionTitle: String?
    private(set) var loading = true
    private(set) var notMember = false
    private(set) var loadFailed = false
    private(set) var hasMore = true
    private(set) var loadingMore = false
    @ObservationIgnored private var cursor: String?
    var sendError: String?
    /// Bumped when a new message should scroll the list to the bottom.
    private(set) var scrollTick = 0

    private let pageSize = 50
    @ObservationIgnored private var channel: RealtimeChannelV2?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []

    init(groupId: String) { self.groupId = groupId }

    func name(_ id: String?) -> String { id.flatMap { profiles[$0]?.name } ?? "Member" }
    func firstName(_ id: String?) -> String { id.flatMap { profiles[$0]?.firstName } ?? "Member" }

    var pinnedQuestion: String {
        let t = Dates.bookToday()
        return messages.last(where: { $0.isSystem && $0.month == t.month && $0.day == t.day })?.content ?? question
    }

    // MARK: Loading

    func load() async {
        let t = Dates.bookToday()
        notMember = false
        loadFailed = false
        let membership: [MemberRow]
        do {
            membership = try await supabase.from("group_members").select("user_id, role")
                .eq("group_id", value: groupId).eq("user_id", value: uid).execute().value
        } catch {
            // Offline or cancelled: say so, rather than claiming they left the group.
            if messages.isEmpty { loadFailed = true }
            loading = false
            return
        }
        guard !membership.isEmpty else { notMember = true; loading = false; return }

        // Posting today's question into the chat (rpc post_daily_question) waits until the live web
        // renders author-less system messages; it would show there as "Unknown". The pinned card
        // above the chat shows the question meanwhile.

        async let g: ChatGroup? = try? supabase.from("groups").select("id, name, description, is_public, created_by, invite_code")
            .eq("id", value: groupId).limit(1).single().execute().value
        async let mem: [MemberRow]? = try? supabase.from("group_members").select("user_id, role").eq("group_id", value: groupId).execute().value
        async let msgs: [GroupMessage]? = try? supabase.from("group_messages").select().eq("group_id", value: groupId)
            .order("created_at", ascending: false).limit(pageSize).execute().value
        async let dev: QuestionRow? = try? supabase.from("devotions").select("title, reflection_question")
            .eq("month", value: t.month).eq("day", value: t.day).limit(1).single().execute().value
        async let blk: [BlockedRow]? = try? supabase.from("blocked_users").select("blocked_id").eq("user_id", value: uid).execute().value
        async let rd: [GroupMemberPair]? = try? supabase.rpc("get_groups_read_today", params: ["group_ids": [groupId]]).execute().value

        group = await g
        members = (await mem ?? []).map(\.user_id)
        readToday = (await rd ?? []).count
        if let d = await dev {
            devotionTitle = d.title
            if let q = d.reflection_question { question = q }
        }
        blocked = Set((await blk ?? []).map(\.blocked_id))
        let raw = await msgs ?? []
        hasMore = raw.count == pageSize
        cursor = raw.last?.createdAt
        let page = raw.filter(visible).reversed()
        await ensureProfiles(members + page.compactMap(\.userId))
        messages = Array(page)
        await loadReactions(page.map(\.id))
        loading = false
        scrollTick += 1
        // A first page made only of blocked people's messages shows nothing to scroll from.
        if messages.isEmpty && hasMore { await loadOlder() }
    }

    /// Pages from the oldest message fetched, not the oldest shown: a page that is all from
    /// blocked people adds nothing, so it keeps going until something visible arrives.
    func loadOlder() async {
        guard hasMore, !loadingMore, var before = cursor else { return }
        loadingMore = true
        defer { loadingMore = false }
        while hasMore {
            let raw: [GroupMessage] = (try? await supabase.from("group_messages").select().eq("group_id", value: groupId)
                .lt("created_at", value: before).order("created_at", ascending: false).limit(pageSize)
                .execute().value) ?? []
            hasMore = raw.count == pageSize
            if let last = raw.last?.createdAt { before = last; cursor = last }
            let page = Array(raw.filter(visible).reversed())
            guard !page.isEmpty else { continue }
            await ensureProfiles(page.compactMap(\.userId))
            messages.insert(contentsOf: page, at: 0)
            await loadReactions(page.map(\.id))
            return
        }
    }

    private func visible(_ m: GroupMessage) -> Bool { m.userId.map { !blocked.contains($0) } ?? true }

    private func ensureProfiles(_ ids: [String]) async {
        let missing = Array(Set(ids.filter { !$0.isEmpty && profiles[$0] == nil }))
        guard !missing.isEmpty else { return }
        let rows: [MiniProfile] = (try? await supabase.from("public_profiles").select("id, display_name, avatar_url")
            .in("id", values: missing).execute().value) ?? []
        for p in rows { profiles[p.id] = p }
    }

    private func loadReactions(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let rows: [ReactionRow] = (try? await supabase.from("group_message_reactions").select("message_id, user_id, emoji")
            .in("message_id", values: ids).execute().value) ?? []
        var fresh: [String: [String: Reaction]] = [:]
        for id in ids { fresh[id] = [:] }
        for r in rows {
            var e = fresh[r.message_id]?[r.emoji] ?? Reaction(count: 0, mine: false)
            e.count += 1
            if r.user_id == uid { e.mine = true }
            fresh[r.message_id, default: [:]][r.emoji] = e
        }
        reactions.merge(fresh) { _, new in new }
    }

    // MARK: Realtime

    func subscribe() async {
        guard channel == nil else { return }
        let ch = supabase.channel("chat_\(groupId)")
        let inserts = ch.postgresChange(InsertAction.self, schema: "public", table: "group_messages", filter: .eq("group_id", value: groupId))
        let updates = ch.postgresChange(UpdateAction.self, schema: "public", table: "group_messages", filter: .eq("group_id", value: groupId))
        let deletes = ch.postgresChange(DeleteAction.self, schema: "public", table: "group_messages")
        let reacts = ch.postgresChange(AnyAction.self, schema: "public", table: "group_message_reactions")
        try? await ch.subscribeWithError()
        channel = ch

        listeners = [
            Task { [weak self] in
                for await action in inserts {
                    guard let self, let m = try? action.decodeRecord(as: GroupMessage.self, decoder: JSONDecoder()) else { continue }
                    guard self.visible(m), !self.messages.contains(where: { $0.id == m.id }) else { continue }
                    await self.ensureProfiles([m.userId].compactMap { $0 })
                    guard !self.messages.contains(where: { $0.id == m.id }) else { continue }
                    self.messages.append(m)
                    self.scrollTick += 1
                }
            },
            Task { [weak self] in
                for await action in updates {
                    guard let self, let u = try? action.decodeRecord(as: GroupMessage.self, decoder: JSONDecoder()),
                          let i = self.messages.firstIndex(where: { $0.id == u.id }) else { continue }
                    self.messages[i].content = u.content
                    self.messages[i].updatedAt = u.updatedAt
                }
            },
            Task { [weak self] in
                for await action in deletes {
                    guard let self, case let .string(id)? = action.oldRecord["id"] else { continue }
                    self.messages.removeAll { $0.id == id }
                }
            },
            Task { [weak self] in
                for await action in reacts {
                    guard let self else { continue }
                    let rec: [String: AnyJSON]
                    switch action {
                    case .insert(let a): rec = a.record
                    case .update(let a): rec = a.record
                    case .delete(let a): rec = a.oldRecord
                    }
                    guard case let .string(mid)? = rec["message_id"], self.messages.contains(where: { $0.id == mid }) else { continue }
                    await self.loadReactions([mid])
                }
            },
        ]
    }

    func unsubscribe() async {
        listeners.forEach { $0.cancel() }
        listeners = []
        if let channel { await supabase.removeChannel(channel) }
        channel = nil
    }

    // MARK: Actions

    func send(_ text: String, replyTo: GroupMessage?) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        sendError = nil
        var quote = ""
        if let r = replyTo {
            let who = r.isSystem ? "Today\u{2019}s question" : firstName(r.userId)
            quote = "> \(who): \(String(r.body.replacingOccurrences(of: "\n", with: " ").prefix(140)))\n\n"
        }
        let t = Dates.bookToday()
        do {
            let m: GroupMessage = try await supabase.from("group_messages")
                .insert(["group_id": AnyJSON.string(groupId), "user_id": .string(uid), "content": .string(quote + body),
                         "month": .integer(t.month), "day": .integer(t.day)])
                .select().single().execute().value
            if !messages.contains(where: { $0.id == m.id }) { messages.append(m) }
            scrollTick += 1
            return true
        } catch {
            sendError = "\(error)".contains("UNCOVERY_BLOCKED_TERM")
                ? "That message includes language we don\u{2019}t allow here. Edit it and try again."
                : "Could not send. Check your connection and try again."
            return false
        }
    }

    func toggleReaction(_ messageId: String, _ emoji: String) async {
        let already = reactions[messageId]?[emoji]?.mine ?? false
        var r = reactions[messageId] ?? [:]
        let cur = r[emoji] ?? Reaction(count: 0, mine: false)
        if already {
            if cur.count <= 1 { r[emoji] = nil } else { r[emoji] = Reaction(count: cur.count - 1, mine: false) }
        } else {
            r[emoji] = Reaction(count: cur.count + 1, mine: true)
        }
        reactions[messageId] = r
        if already {
            _ = try? await supabase.from("group_message_reactions").delete()
                .eq("message_id", value: messageId).eq("user_id", value: uid).eq("emoji", value: emoji).execute()
        } else {
            _ = try? await supabase.from("group_message_reactions")
                .insert(["message_id": messageId, "user_id": uid, "emoji": emoji]).execute()
        }
    }

    /// Nil when saved, otherwise what to tell the person.
    func edit(_ m: GroupMessage, to text: String) async -> String? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, let i = messages.firstIndex(where: { $0.id == m.id }) else { return nil }
        // A reply keeps its quoted line; only the person's own words are edited.
        var prefix = ""
        if m.quoted != nil, let r = m.content.range(of: "\n\n") { prefix = String(m.content[..<r.upperBound]) }
        let body = prefix + typed
        let now = ISODate.now()
        do {
            try await supabase.from("group_messages").update(["content": body, "updated_at": now])
                .eq("id", value: m.id).eq("user_id", value: uid).execute()
            messages[i].content = body
            messages[i].updatedAt = now
            return nil
        } catch {
            return "\(error)".contains("UNCOVERY_BLOCKED_TERM")
                ? "That edit includes language we don\u{2019}t allow here."
                : "Could not save the edit. Check your connection and try again."
        }
    }

    /// Own messages, or anyone's when the person moderates this group. A delete that RLS blocks
    /// returns no rows rather than an error, so the message comes back if nothing was removed.
    @discardableResult
    func delete(_ m: GroupMessage) async -> Bool {
        let backup = messages
        messages.removeAll { $0.id == m.id }
        let removed: [IdOnly] = (try? await supabase.from("group_messages").delete().eq("id", value: m.id)
            .select("id").execute().value) ?? []
        if removed.isEmpty { messages = backup }
        return !removed.isEmpty
    }

    /// Site admins and the group's creator can remove members; a ban also stops them rejoining
    /// and deletes their messages here (the web's members-page behaviour).
    func removeMember(_ id: String, ban: Bool) async -> Bool {
        if ban {
            // Plain insert, as on the web: group admins may insert bans but not update them (RLS).
            do {
                try await supabase.from("group_bans").insert(
                    ["group_id": AnyJSON.string(groupId), "user_id": .string(id), "banned_by": .string(uid), "reason": .string("Removed by admin")]).execute()
            } catch {
                // Already banned (unique violation) is fine; anything else didn't go through.
                guard "\(error)".contains("23505") else { return false }
            }
            _ = try? await supabase.from("group_messages").delete().eq("group_id", value: groupId).eq("user_id", value: id).execute()
            messages.removeAll { $0.userId == id }
        }
        let gone: [IdOnly] = (try? await supabase.from("group_members").delete().eq("group_id", value: groupId)
            .eq("user_id", value: id).select("user_id").execute().value) ?? []
        // A ban that went through counts even if they had already left the group.
        if !gone.isEmpty || ban { members.removeAll { $0 == id } }
        return !gone.isEmpty || ban
    }

    func report(_ m: GroupMessage, reason: String, note: String) async -> Bool {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await supabase.from("group_reports").insert([
                "group_id": AnyJSON.string(groupId), "reporter_user_id": .string(uid),
                "reported_user_id": m.userId.map(AnyJSON.string) ?? .null, "message_id": .string(m.id),
                "message_content": .string(m.content), "reason": .string(reason),
                "reason_note": trimmed.isEmpty ? .null : .string(trimmed), "status": .string("pending"),
            ]).execute()
            return true
        } catch {
            return false
        }
    }

    func block(_ userId: String) async -> Bool {
        do {
            try await supabase.from("blocked_users").insert(["user_id": uid, "blocked_id": userId]).execute()
        } catch {
            // Already blocked counts as blocked.
            guard "\(error)".contains("23505") else { return false }
        }
        blocked.insert(userId)
        messages.removeAll { $0.userId == userId }
        return true
    }
}

struct GroupChatView: View {
    let groupId: String
    var onLeave: () -> Void = {}

    @Environment(AppSession.self) private var session
    /// Site admins and the person who made the group can remove anyone's message or member.
    private var canModerate: Bool { session.isAdmin || (model.group?.createdBy != nil && model.group?.createdBy == model.uid) }
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var model: ChatModel
    @State private var text = ""
    @State private var replyTo: GroupMessage?
    @State private var editing: GroupMessage?
    @State private var reporting: GroupMessage?
    @State private var reactingTo: GroupMessage?
    @State private var confirmDelete: GroupMessage?
    @State private var blockTarget: String?
    @State private var toast: String?
    @State private var sending = false
    @State private var agreed = true
    @FocusState private var composerFocused: Bool

    init(groupId: String, onLeave: @escaping () -> Void = {}) {
        self.groupId = groupId
        self.onLeave = onLeave
        _model = State(initialValue: ChatModel(groupId: groupId))
    }

    var body: some View {
        Group {
            if !agreed {
                CommunityGate { agreed = true }
            } else if model.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.loadFailed {
                ContentUnavailableView {
                    Label("Couldn\u{2019}t load the chat", systemImage: "wifi.slash")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button("Try again") { Task { await model.load(); await model.subscribe() } }
                        .buttonStyle(.glassProminent).tint(palette.steel)
                }
            } else if model.notMember {
                ContentUnavailableView("Not a member", systemImage: "person.2.slash", description: Text("You\u{2019}re not in this group anymore."))
            } else {
                chat
            }
        }
        .background { AppBackground(forText: true) }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavigationLink {
                    MembersView(model: model, onLeave: onLeave)
                } label: {
                    VStack(spacing: 1) {
                        Text(model.group?.name ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                        Text("\(model.readToday) of \(model.members.count) read today · \(model.members.count) \(model.members.count == 1 ? "member" : "members")")
                            .font(.caption2.weight(.medium)).foregroundStyle(palette.link)
                    }
                }
                .buttonStyle(.plain)
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    MembersView(model: model, onLeave: onLeave)
                } label: {
                    AvatarStack(people: model.members.prefix(3).compactMap { model.profiles[$0] }, ring: palette.nav, size: 26)
                }
                .accessibilityLabel("Members")
            }
        }
        .task {
            model.uid = session.user?.id.uuidString.lowercased() ?? ""
            agreed = CommunityAgreement.agreed(model.uid)
            Push.shared.activeChatId = groupId
            await model.load()
            await model.subscribe()
            await session.markRead(groupId)
            // Private groups notify on new messages: ask once, the first time one is opened.
            if agreed, let g = model.group, !g.community, !model.notMember { await Push.shared.askIfNeeded() }
        }
        .onChange(of: agreed) { _, now in
            if now, let g = model.group, !g.community { Task { await Push.shared.askIfNeeded() } }
        }
        .onDisappear {
            if Push.shared.activeChatId == groupId { Push.shared.activeChatId = nil }
            Task {
                await model.unsubscribe()
                await session.markRead(groupId)
            }
        }
        .sheet(item: $editing) { m in EditMessageSheet(original: m.body) { if let err = await model.edit(m, to: $0) { show(err) } } }
        .sheet(item: $reactingTo) { m in
            ReactionPicker(mine: Set((model.reactions[m.id] ?? [:]).filter(\.value.mine).keys)) { e in
                Task { await model.toggleReaction(m.id, e) }
            }
        }
        .sheet(item: $reporting) { m in ReportSheet(message: m) { reason, note in await model.report(m, reason: reason, note: note) } }
        .alert("Block \(model.name(blockTarget))?", isPresented: Binding(get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } })) {
            Button("Block", role: .destructive) {
                if let id = blockTarget {
                    Task {
                        show(await model.block(id) ? "Blocked. You won\u{2019}t see their messages." : "Could not block. Check your connection and try again.")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won\u{2019}t see their messages anywhere in the app. They are not told. You can unblock them in More → Blocked people.")
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color(hex: 0x2B2A28), in: .capsule)
                    .padding(.bottom, 110)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Chat

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if model.loadingMore { ProgressView().padding(.vertical, 6) }
                    if !model.hasMore && !model.messages.isEmpty {
                        Text("This is the beginning of the group.").font(.caption2).foregroundStyle(palette.muted)
                    }
                    if model.messages.filter({ !$0.isSystem }).isEmpty {
                        VStack(spacing: 6) {
                            Text("Be the first to share").font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                            Text("What did today\u{2019}s devotion stir in you? Your reflection might be exactly what someone else needs to hear.")
                                .font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                                .frame(maxWidth: 260)
                        }
                        .padding(.vertical, 40)
                    }
                    ForEach(model.messages) { m in
                        row(m).id(m.id)
                            .onAppear { if m.id == model.messages.first?.id { Task { await model.loadOlder() } } }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { pinned }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .onChange(of: model.scrollTick) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var pinned: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Today\u{2019}s question\(model.devotionTitle.map { " · \($0)" } ?? "")", color: .white.opacity(0.65))
            Text(model.pinnedQuestion).font(.serif(14.5, .regular)).foregroundStyle(.white).lineLimit(3)
            // Read today's devotion without leaving the group (the web's pinned devotion card).
            let t = Dates.bookToday()
            NavigationLink {
                ReaderView(route: ReaderRoute(month: t.month, day: t.day, isToday: true))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "book.fill").font(.caption)
                    Text("Read today\u{2019}s devotion").font(.footnote.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
                .foregroundStyle(palette.gold)
                .padding(.top, 8)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.15)).frame(height: 1) }
                .padding(.top, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(palette.navy, in: .rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func row(_ m: GroupMessage) -> some View {
        let t = Dates.bookToday()
        if m.isSystem {
            if !(m.month == t.month && m.day == t.day) {
                VStack(spacing: 3) {
                    Eyebrow(text: "Question · \(m.date.formatted(.dateTime.month(.abbreviated).day()))", color: palette.muted)
                    Text(m.content).font(.serif(13.5, .regular)).foregroundStyle(palette.ink).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: 320)
                .background(palette.card, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.line))
            }
        } else {
            let own = m.userId == model.uid
            HStack(alignment: .bottom, spacing: 8) {
                if own { Spacer(minLength: 48) } else {
                    Avatar(url: model.profiles[m.userId ?? ""]?.avatarUrl, name: model.name(m.userId), size: 28)
                        .padding(.bottom, 18)
                }
                VStack(alignment: own ? .trailing : .leading, spacing: 3) {
                    Text("\(own ? "You" : model.firstName(m.userId)) · \(ISODate.bubble(m.createdAt))\(m.updatedAt != nil ? " · edited" : "")")
                        .font(.caption2).foregroundStyle(palette.muted).padding(.horizontal, 4)
                    bubble(m, own: own)
                    reactionsRow(m)
                }
                if !own { Spacer(minLength: 48) }
            }
        }
    }

    private func bubble(_ m: GroupMessage, own: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let q = m.quoted {
                Text(q).font(.caption).lineLimit(2)
                    .foregroundStyle(own ? .white.opacity(0.8) : palette.muted)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) { Rectangle().fill(own ? .white.opacity(0.4) : palette.lineStrong).frame(width: 2) }
            }
            Text(m.body).font(.system(size: 15)).foregroundStyle(own ? .white : palette.ink)
        }
        .padding(.horizontal, 13).padding(.vertical, 10)
        .background(own ? palette.steel : palette.card,
                    in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: own ? 16 : 4,
                                               bottomTrailingRadius: own ? 4 : 16, topTrailingRadius: 16))
        .overlay {
            if !own {
                UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16)
                    .stroke(palette.line)
            }
        }
        .contentShape(.contextMenuPreview, UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: own ? 16 : 4,
                                                                bottomTrailingRadius: own ? 4 : 16, topTrailingRadius: 16))
        .contextMenu { menu(m, own: own) }
        // On the bubble, not the screen: iOS 26 shows this as a popover pointing at what it's
        // attached to, so the confirmation appears over the message being deleted.
        .confirmationDialog("Delete this message?",
                            isPresented: Binding(get: { confirmDelete?.id == m.id }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await model.delete(m) } }
        }
    }

    @ViewBuilder
    private func menu(_ m: GroupMessage, own: Bool) -> some View {
        ControlGroup {
            ForEach(quickReactions, id: \.self) { e in
                Button(e) { Task { await model.toggleReaction(m.id, e) } }
            }
        }
        .controlGroupStyle(.compactMenu)
        Button("More reactions", systemImage: "face.smiling") { reactingTo = m }
        Divider()
        Button("Reply", systemImage: "arrowshape.turn.up.left") { replyTo = m; composerFocused = true }
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.body; show("Copied") }
        if own {
            Button("Edit", systemImage: "pencil") { editing = m }
            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = m }
        } else {
            if canModerate {
                Button("Delete message", systemImage: "trash", role: .destructive) { confirmDelete = m }
            }
            Button("Report message", systemImage: "exclamationmark.bubble", role: .destructive) { reporting = m }
            if let uid = m.userId {
                Button("Block \(model.firstName(uid))", systemImage: "hand.raised", role: .destructive) { blockTarget = uid }
            }
        }
    }

    @ViewBuilder
    private func reactionsRow(_ m: GroupMessage) -> some View {
        let r = model.reactions[m.id] ?? [:]
        if !r.isEmpty {
            HStack(spacing: 4) {
                ForEach(r.keys.sorted(), id: \.self) { e in
                    let v = r[e]!
                    Button { Task { await model.toggleReaction(m.id, e) } } label: {
                        Text("\(e) \(v.count)").font(.caption.weight(v.mine ? .semibold : .regular))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(v.mine ? palette.accent.opacity(0.12) : palette.card, in: .capsule)
                            .overlay(Capsule().stroke(v.mine ? palette.accent.opacity(0.5) : palette.lineStrong))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 8) {
            if let kind = Safety.match(text) { SafetyCardView(kind: kind, compact: true) }
            if let r = replyTo {
                HStack(spacing: 8) {
                    Text("Replying to \(Text(r.isSystem ? "today\u{2019}s question" : model.firstName(r.userId)).fontWeight(.semibold).foregroundStyle(palette.ink)): \(r.content.replacingOccurrences(of: "\n", with: " "))")
                        .font(.caption).foregroundStyle(palette.muted).lineLimit(1)
                    Spacer()
                    Button { replyTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(palette.muted)
                        .accessibilityLabel("Cancel reply")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(palette.card, in: .rect(cornerRadius: 12))
            }
            if let err = model.sendError {
                Text(err).font(.caption).foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(palette.sunrise.opacity(0.15), in: .rect(cornerRadius: 12))
            }
            GlassEffectContainer(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Share your thoughts…", text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($composerFocused)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .glassEffect(.regular, in: .rect(cornerRadius: 22))
                        .onChange(of: text) { model.sendError = nil }
                    Button {
                        Task { await send() }
                    } label: {
                        Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(palette.steel)
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func send() async {
        sending = true
        defer { sending = false }
        if await model.send(text, replyTo: replyTo) {
            text = ""
            replyTo = nil
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation { toast = nil }
        }
    }
}

struct EditMessageSheet: View {
    let original: String
    let onSave: (String) async -> Void
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Group {
                TextField("Message", text: $text, axis: .vertical).lineLimit(3...10)
                            }
                .listRowBackground(palette.card)
            }
            .formScreen()
            .navigationTitle("Edit message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await onSave(text); dismiss() } }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { text = original }
        }
        .presentationDetents([.medium])
    }
}

struct ReportSheet: View {
    let message: GroupMessage
    let onSubmit: (String, String) async -> Bool
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var reason: String?
    @State private var note = ""
    @State private var state: Int = 0 // 0 idle, 1 sending, 2 done, 3 failed

    var body: some View {
        NavigationStack {
            Group {
                if state == 2 {
                    ContentUnavailableView("Report submitted", systemImage: "checkmark.shield",
                                           description: Text("Thank you. We review every report within 24 hours."))
                } else {
                    Form {
                        Group {
                        Section("Message") {
                            Text("\u{201C}\(message.body)\u{201D}").italic().lineLimit(3).foregroundStyle(.secondary)
                        }
                        Section("Why are you reporting it?") {
                            ForEach(reportReasons, id: \.self) { r in
                                Button {
                                    reason = r
                                } label: {
                                    HStack {
                                        Text(r).foregroundStyle(.primary)
                                        Spacer()
                                        if reason == r { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                    }
                                }
                            }
                        }
                        Section {
                            TextField("Anything else we should know (optional)", text: $note, axis: .vertical).lineLimit(2...4)
                        }
                        if state == 3 { Section { Text("Could not submit. Please try again.").foregroundStyle(.red) } }
                                            }
                        .listRowBackground(palette.card)
                    }
                    .formScreen()
                }
            }
            .navigationTitle("Report message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(state == 2 ? "Done" : "Cancel") { dismiss() } }
                if state != 2 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(state == 1 ? "Sending…" : "Submit") {
                            guard let reason else { return }
                            state = 1
                            Task {
                                state = await onSubmit(reason, note) ? 2 : 3
                                if state == 2 {
                                    try? await Task.sleep(for: .seconds(1.8))
                                    dismiss()
                                }
                            }
                        }
                        .disabled(reason == nil || state == 1)
                    }
                }
            }
        }
    }
}

/// Every reaction in a grid, one tap each (instead of a long menu list).
struct ReactionPicker: View {
    let mine: Set<String>
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            Text("React").font(.headline).foregroundStyle(palette.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                ForEach(reactionEmojis, id: \.self) { e in
                    Button {
                        onPick(e)
                        dismiss()
                    } label: {
                        Text(e).font(.system(size: 32))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(mine.contains(e) ? palette.accent.opacity(0.25) : palette.card, in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("React with \(e)")
                }
            }
        }
        .padding(20)
        .presentationDetents([.height(270)])
        .presentationDragIndicator(.visible)
    }
}
