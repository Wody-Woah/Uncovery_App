import SwiftUI
import Supabase

struct ChatRoute: Hashable { let groupId: String }

/// app/groups/page.tsx: your groups with last message, unread and who read today; the open
/// community to join; create or join with a code.
struct GroupsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var path = NavigationPath()
    @State private var loaded = false
    @State private var groups: [ChatGroup] = []
    @State private var publicGroups: [ChatGroup] = []
    @State private var publicCounts: [String: Int] = [:]
    @State private var lastMessages: [String: (name: String, text: String, at: String)] = [:]
    @State private var memberCounts: [String: Int] = [:]
    @State private var readers: [String: [MiniProfile]] = [:]
    @State private var question = genericQuestion
    @State private var rulesFor: ChatGroup?
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var channels: [RealtimeChannelV2] = []
    @State private var listeners: [Task<Void, Never>] = []
    @State private var agreed = false

    var body: some View {
        NavigationStack(path: $path) {
            if agreed { list } else {
                CommunityGate { agreed = true }
                    .navigationTitle("Groups")
            }
        }
        .onAppear { agreed = CommunityAgreement.agreed(uid) }
        .onChange(of: Push.shared.openGroupId, initial: true) { _, id in
            guard let id else { return }
            path = NavigationPath()
            path.append(ChatRoute(groupId: id))
            Push.shared.openGroupId = nil
        }
    }

    private var uid: String { session.user?.id.uuidString.lowercased() ?? "" }

    private var list: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !loaded {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 18).fill(palette.card).frame(height: 110)
                        }
                    } else {
                        if !groups.isEmpty { questionBanner }
                        if groups.isEmpty { emptyCard }
                        ForEach(groups) { g in
                            NavigationLink(value: ChatRoute(groupId: g.id)) { groupCard(g) }
                                .buttonStyle(.plain)
                        }
                        ForEach(publicGroups) { g in communityJoinCard(g) }
                        Text("Groups are for encouragement, not crisis care. If you or someone in your group is in danger, call or text 988.")
                            .font(.caption)
                            .foregroundStyle(palette.muted)
                            .readableOnPhoto()
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background { AppBackground() }
            .navigationTitle("Groups")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Create a group", systemImage: "plus.bubble") { showCreate = true }
                        Button("Join with a code", systemImage: "number") { showJoin = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New group or join with code")
                }
            }
            .refreshable { await load() }
            // Reload on every return (from a chat or another tab) so previews and live updates resume.
            .task { await load() }
            .onDisappear { Task { await unsubscribe() } }
            .navigationDestination(for: ChatRoute.self) { route in
                GroupChatView(groupId: route.groupId, onLeave: { path = NavigationPath(); Task { await load() } })
            }
            .sheet(isPresented: $showCreate) {
                CreateGroupView { id in Task { await load(); path.append(ChatRoute(groupId: id)) } }
            }
            .sheet(isPresented: $showJoin) {
                JoinGroupView { id in Task { await load(); path.append(ChatRoute(groupId: id)) } }
            }
            .sheet(item: $rulesFor) { g in
                CommunityRulesSheet(group: g) { await join(g) }
            }
    }

    // MARK: - Pieces

    private var questionBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Posted to every group each morning", color: .white.opacity(0.7))
            Text("Today\u{2019}s question: \(question.prefix(1).lowercased() + question.dropFirst())")
                .font(.serif(15.5, .regular))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.navy, in: .rect(cornerRadius: 18))
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You weren\u{2019}t meant to do this alone.")
                .font(.serif(19))
                .foregroundStyle(palette.ink)
            Text("Start a private group for friends, family or a recovery circle, or join the open community below. Every morning the day\u{2019}s question lands in the chat.")
                .font(.subheadline)
                .foregroundStyle(palette.muted)
            HStack {
                Button("Create a group") { showCreate = true }.buttonStyle(.glassProminent).tint(palette.steel)
                Button("Join with a code") { showJoin = true }.buttonStyle(.glass)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private func groupCard(_ g: ChatGroup) -> some View {
        let last = lastMessages[g.id]
        let read = readers[g.id] ?? []
        let total = memberCounts[g.id] ?? 0
        let unread = session.unreadByGroup[g.id] ?? 0
        let onDark = g.community
        let primary: Color = onDark ? .white : palette.ink
        let secondary: Color = onDark ? .white.opacity(0.75) : palette.muted

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Group {
                    if g.community {
                        Image(systemName: "globe.americas.fill").foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.15), in: .rect(cornerRadius: 14))
                    } else {
                        Text(groupInitials(g.name)).font(.subheadline.bold()).foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color(hex: groupColor(g.name)), in: .rect(cornerRadius: 14))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.name).font(.body.weight(.semibold)).foregroundStyle(primary)
                    Group {
                        if let last {
                            Text("\(Text(last.name + ":").fontWeight(.semibold).foregroundStyle(primary)) \(last.text.replacingOccurrences(of: "\n", with: " "))")
                        } else {
                            Text(g.description ?? "No messages yet.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    if let last { Text(ISODate.short(last.at)).font(.caption2).foregroundStyle(secondary) }
                    if unread > 0 {
                        Text(unread > 99 ? "99+" : "\(unread)")
                            .font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                            .background(palette.sunrise, in: .capsule)
                    }
                }
            }
            Divider().overlay(onDark ? Color.white.opacity(0.15) : palette.line)
            HStack(spacing: 8) {
                if read.isEmpty {
                    Text("Nobody has read yet today. Be the first.").font(.caption).foregroundStyle(secondary)
                } else {
                    AvatarStack(people: read, ring: onDark ? palette.navy : palette.card)
                    Text("\(read.count) of \(total) read today\u{2019}s devotion")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(onDark ? .white.opacity(0.85) : palette.link)
                }
            }
        }
        .padding(16)
        .background {
            if onDark {
                LinearGradient(colors: [Color(hex: 0x2A5280), palette.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(.rect(cornerRadius: 18))
            }
        }
        .modifier(ConditionalCard(enabled: !onDark))
    }

    private func communityJoinCard(_ g: ChatGroup) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "globe.americas.fill").foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.15), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(g.name).font(.body.weight(.semibold)).foregroundStyle(.white)
                Text((publicCounts[g.id] ?? 0) > 1 ? "\(publicCounts[g.id]!) members · open to everyone" : "Open to everyone in recovery")
                    .font(.footnote).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Button { rulesFor = g } label: {
                Text("Join").font(.subheadline.weight(.semibold)).foregroundStyle(palette.navy)
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .background(.white, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(hex: 0x2A5280), palette.navy], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 18))
    }

    // MARK: - Data

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let t = Dates.bookToday()
        async let memberRows: [GroupIdRow]? = try? supabase.from("group_members").select("group_id").eq("user_id", value: uid).execute().value
        async let publicRes: [ChatGroup]? = try? supabase.from("groups").select("id, name, description, is_public").eq("is_public", value: true).execute().value
        async let q: QuestionRow? = try? supabase.from("devotions").select("title, reflection_question")
            .eq("month", value: t.month).eq("day", value: t.day).limit(1).single().execute().value

        let ids = (await memberRows ?? []).map(\.group_id)
        let joined = Set(ids)
        question = (await q)?.reflection_question ?? genericQuestion

        let unjoined = (await publicRes ?? []).filter { !joined.contains($0.id) }
        if !unjoined.isEmpty {
            let pubIds = unjoined.map(\.id)
            let bans: [GroupIdRow] = (try? await supabase.from("group_bans").select("group_id").eq("user_id", value: uid).in("group_id", values: pubIds).execute().value) ?? []
            let counts: [GroupIdRow] = (try? await supabase.from("group_members").select("group_id").in("group_id", values: pubIds).execute().value) ?? []
            let banned = Set(bans.map(\.group_id))
            publicGroups = unjoined.filter { !banned.contains($0.id) }
            publicCounts = Dictionary(counts.map { ($0.group_id, 1) }, uniquingKeysWith: +)
        } else {
            publicGroups = []
        }

        if ids.isEmpty {
            groups = []
            loaded = true
            return
        }
        let gs: [ChatGroup] = (try? await supabase.from("groups").select("id, name, description, is_public")
            .in("id", values: ids).order("created_at", ascending: false).execute().value) ?? []
        groups = gs.sorted { ($0.community ? 0 : 1) < ($1.community ? 0 : 1) }
        loaded = true

        async let a: Void = loadLastMessages(uid: uid, ids: ids)
        async let b: Void = loadReaders(ids: ids)
        async let c: Void = session.refreshUnread()
        _ = await (a, b, c)
        await subscribe(uid: uid, ids: ids)
    }

    private func loadLastMessages(uid: String, ids: [String]) async {
        var latest: [GroupMessage] = []
        let blockedFilter = AppSession.notBlocked(await session.blockedIds())
        let client = supabase
        await withTaskGroup(of: GroupMessage?.self) { tasks in
            for gid in ids {
                tasks.addTask {
                    var q = client.from("group_messages").select().eq("group_id", value: gid)
                    if let blockedFilter { q = q.or(blockedFilter) }
                    return try? await q.order("created_at", ascending: false).limit(1).single().execute().value
                }
            }
            for await m in tasks { if let m { latest.append(m) } }
        }
        let senderIds = Array(Set(latest.compactMap(\.userId)))
        let profiles: [MiniProfile] = senderIds.isEmpty ? [] :
            ((try? await supabase.from("public_profiles").select("id, display_name, avatar_url").in("id", values: senderIds).execute().value) ?? [])
        let names = Dictionary(profiles.map { ($0.id, $0.firstName) }, uniquingKeysWith: { a, _ in a })
        var next: [String: (String, String, String)] = [:]
        for m in latest {
            let who = m.isSystem ? "Today\u{2019}s question" : m.userId == uid ? "You" : (names[m.userId ?? ""] ?? "Someone")
            next[m.groupId] = (who, m.body, m.createdAt)
        }
        lastMessages = next.mapValues { (name: $0.0, text: $0.1, at: $0.2) }
    }

    private func loadReaders(ids: [String]) async {
        let members: [GroupMemberPair] = (try? await supabase.from("group_members").select("group_id, user_id").in("group_id", values: ids).execute().value) ?? []
        memberCounts = Dictionary(members.map { ($0.group_id, 1) }, uniquingKeysWith: +)
        // RPC arrives with migration 0001; the row stays at "Nobody has read yet" until then.
        let raw: [GroupMemberPair] = (try? await supabase.rpc("get_groups_read_today", params: ["group_ids": ids]).execute().value) ?? []
        // One per person per group: the function returns a row per devotion read today.
        var seen = Set<String>()
        let rows = raw.filter { seen.insert("\($0.group_id)|\($0.user_id)").inserted }
        let uids = Array(Set(rows.map(\.user_id)))
        let profiles: [MiniProfile] = uids.isEmpty ? [] :
            ((try? await supabase.from("public_profiles").select("id, display_name, avatar_url").in("id", values: uids).execute().value) ?? [])
        let pmap = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var byGroup: [String: [MiniProfile]] = [:]
        for r in rows { if let p = pmap[r.user_id] { byGroup[r.group_id, default: []].append(p) } }
        readers = byGroup
    }

    /// Keeps last messages and unread badges live while the list is open.
    private func subscribe(uid: String, ids: [String]) async {
        await unsubscribe()
        for gid in ids {
            let channel = supabase.channel("groups_list_\(gid)")
            let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "group_messages", filter: .eq("group_id", value: gid))
            try? await channel.subscribeWithError()
            channels.append(channel)
            listeners.append(Task {
                for await _ in inserts {
                    await loadLastMessages(uid: uid, ids: ids)
                    await session.refreshUnread()
                }
            })
        }
    }

    private func unsubscribe() async {
        listeners.forEach { $0.cancel() }
        listeners = []
        for c in channels { await supabase.removeChannel(c) }
        channels = []
    }

    private func join(_ g: ChatGroup) async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let ban: [GroupIdRow] = (try? await supabase.from("group_bans").select("group_id").eq("group_id", value: g.id).eq("user_id", value: uid).execute().value) ?? []
        guard ban.isEmpty else { return }
        do {
            try await supabase.from("group_members").insert(["group_id": g.id, "user_id": uid, "role": "member"]).execute()
        } catch {
            return
        }
        await session.markRead(g.id)
        await load()
        path.append(ChatRoute(groupId: g.id))
    }
}

private struct ConditionalCard: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.cardSurface() } else { content }
    }
}

struct AvatarStack: View {
    let people: [MiniProfile]
    var ring: Color
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: -size * 0.32) {
            ForEach(people.prefix(3), id: \.id) { p in
                Avatar(url: p.avatarUrl, name: p.displayName, size: size)
                    .overlay(Circle().stroke(ring, lineWidth: 2))
            }
        }
    }
}

/// Shown in place of groups until the person agrees to the community guidelines.
struct CommunityGate: View {
    let onAgree: () -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Before you join the conversation")
                    .font(.serif(22))
                    .foregroundStyle(palette.ink)
                Text(communityRules)
                    .font(.body)
                    .foregroundStyle(palette.ink)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .padding(18)
        }
        .background { AppBackground() }
        .safeAreaInset(edge: .bottom) {
            Button {
                CommunityAgreement.agree(session.user?.id.uuidString.lowercased() ?? "")
                onAgree()
            } label: {
                Text("I agree").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.glassProminent)
            .tint(palette.steel)
            .controlSize(.large)
            .padding(20)
        }
    }
}

struct CommunityRulesSheet: View {
    let group: ChatGroup
    let onAgree: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(communityRules)
                    .font(.body)
                    .foregroundStyle(palette.ink)
                    .padding(20)
            }
            .background { AppBackground() }
            .navigationTitle("Community guidelines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    busy = true
                    Task { await onAgree(); dismiss() }
                } label: {
                    Text(busy ? "Joining…" : "I agree, join \(group.name)").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent)
                .tint(palette.steel)
                .controlSize(.large)
                .disabled(busy)
                .padding(20)
            }
        }
    }
}

struct CreateGroupView: View {
    let onCreated: (String) -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    TextField("Group name", text: $name)
                    TextField("What is this group for? (optional)", text: $about, axis: .vertical).lineLimit(2...4)
                } footer: {
                    Text("You\u{2019}ll get an invite code to share after creating. Only people with the code can join.")
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                            }
                .listRowBackground(palette.card)
            }
            .formScreen()
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Creating…" : "Create") { Task { await create() } }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func create() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        busy = true
        defer { busy = false }
        // Client-side id avoids a 403 on select-after-insert (CLAUDE.md).
        let id = UUID().uuidString.lowercased()
        let code = String((0..<6).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".randomElement()! })
        let trimmed = about.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await supabase.from("groups").insert([
                "id": AnyJSON.string(id), "name": .string(name.trimmingCharacters(in: .whitespaces)),
                "description": trimmed.isEmpty ? .null : .string(trimmed),
                "created_by": .string(uid), "invite_code": .string(code),
            ]).execute()
            try await supabase.from("group_members").insert(["group_id": id, "user_id": uid, "role": "admin"]).execute()
            await session.markRead(id)
            dismiss()
            onCreated(id)
        } catch {
            self.error = "Could not create the group. Please try again."
        }
    }
}

struct JoinGroupView: View {
    let onJoined: (String) -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    TextField("Invite code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.title3.monospaced())
                } footer: {
                    Text("Ask someone in the group for its 6-character code.")
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                            }
                .listRowBackground(palette.card)
            }
            .formScreen()
            .navigationTitle("Join a group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Joining…" : "Join") { Task { await join() } }
                        .disabled(busy || code.trimmingCharacters(in: .whitespaces).count < 4)
                }
            }
        }
    }

    private func join() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        busy = true
        defer { busy = false }
        error = nil
        let clean = code.trimmingCharacters(in: .whitespaces).uppercased()
        guard let gid: String = try? await supabase.rpc("get_group_id_by_invite_code", params: ["code": clean]).execute().value else {
            error = "No group found with that code."
            return
        }
        let ban: [GroupIdRow] = (try? await supabase.from("group_bans").select("group_id").eq("group_id", value: gid).eq("user_id", value: uid).execute().value) ?? []
        guard ban.isEmpty else { error = "You can\u{2019}t join this group."; return }
        let existing: [GroupIdRow] = (try? await supabase.from("group_members").select("group_id").eq("group_id", value: gid).eq("user_id", value: uid).execute().value) ?? []
        if existing.isEmpty {
            do {
                try await supabase.from("group_members").insert(["group_id": gid, "user_id": uid, "role": "member"]).execute()
            } catch {
                self.error = "Could not join. Please try again."
                return
            }
        }
        await session.markRead(gid)
        dismiss()
        onJoined(gid)
    }
}
