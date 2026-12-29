import SwiftUI
import Supabase

/// app/groups/[id]/members: who is in the group, the invite code for private groups,
/// block / unblock, and leave.
struct MembersView: View {
    let model: ChatModel
    var onLeave: () -> Void = {}

    @Environment(\.palette) private var palette
    @Environment(AppSession.self) private var session
    @State private var removeTarget: (id: String, ban: Bool)?
    @State private var notice: String?
    @State private var roles: [String: String] = [:]
    @State private var blocked: Set<String> = []
    @State private var confirmLeave = false
    @State private var blockTarget: String?
    @State private var notify = true
    @State private var muteLoaded = false

    var body: some View {
        List {
            Group {
            if let g = model.group, !g.community, let code = g.inviteCode {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Eyebrow(text: "Invite code", color: palette.muted)
                            Text(code).font(.title2.monospaced().weight(.semibold)).foregroundStyle(palette.ink)
                        }
                        Spacer()
                        ShareLink(item: "Join my group \u{201C}\(g.name)\u{201D} on The Uncovery Devotional. Use code \(code) at \(Backend.webBase.absoluteString)/groups/join") {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.glass)
                    }
                } footer: {
                    Text("Anyone with this code can join. Share it only with people you trust.")
                }
            }

            if let g = model.group, !g.community, muteLoaded {
                Section {
                    Toggle("Message notifications", isOn: Binding(get: { notify }, set: { on in
                        notify = on
                        Task {
                            if on { await Push.shared.askIfNeeded() }
                            if !(await Push.setMuted(!on, groupId: g.id, uid: model.uid)) {
                                notify = !on
                                notice = "Could not change notifications. Check your connection."
                            }
                        }
                    }))
                } footer: {
                    Text("Get a notification when someone posts in \(g.name).")
                }
            }

            Section("\(model.members.count) \(model.members.count == 1 ? "member" : "members")") {
                ForEach(model.members, id: \.self) { id in
                    HStack(spacing: 12) {
                        Avatar(url: model.profiles[id]?.avatarUrl, name: model.name(id), size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(id == model.uid ? "\(model.name(id)) (you)" : model.name(id)).foregroundStyle(palette.ink)
                            if roles[id] == "admin" { Text("Group admin").font(.caption).foregroundStyle(palette.muted) }
                            if blocked.contains(id) { Text("Blocked").font(.caption).foregroundStyle(palette.sunrise) }
                        }
                        Spacer()
                        if id != model.uid {
                            Menu {
                                if blocked.contains(id) {
                                    Button("Unblock", systemImage: "hand.raised.slash") { Task { await unblock(id) } }
                                } else {
                                    Button("Block", systemImage: "hand.raised", role: .destructive) { blockTarget = id }
                                }
                                if canModerate {
                                    Divider()
                                    Button("Remove from group", systemImage: "person.badge.minus") { removeTarget = (id, false) }
                                    Button("Ban from group", systemImage: "nosign", role: .destructive) { removeTarget = (id, true) }
                                }
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 32, height: 32)
                            }
                            .accessibilityLabel("Options for \(model.name(id))")
                        }
                    }
                }
            }

            if let notice {
                Section { Text(notice).font(.footnote).foregroundStyle(palette.sunrise) }
            }
            Section {
                Button("Leave group", role: .destructive) { confirmLeave = true }
            }
                    }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle(model.group?.name ?? "Members")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
            if let g = model.group, !g.community {
                notify = !(await Push.isMuted(g.id, uid: model.uid))
                muteLoaded = true
            }
        }
        .confirmationDialog("Leave \(model.group?.name ?? "this group")?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave group", role: .destructive) { Task { await leave() } }
        } message: {
            Text("You can rejoin later with the invite code.")
        }
        .confirmationDialog(removeTarget.map { "\($0.ban ? "Ban" : "Remove") \(model.name($0.id))?" } ?? "",
                            isPresented: Binding(get: { removeTarget != nil }, set: { if !$0 { removeTarget = nil } }), titleVisibility: .visible) {
            Button(removeTarget?.ban == true ? "Ban and delete their messages" : "Remove from group", role: .destructive) {
                if let t = removeTarget {
                    Task {
                        let ok = await model.removeMember(t.id, ban: t.ban)
                        notice = ok ? nil : "That didn\u{2019}t go through. You may not have permission in this group."
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeTarget?.ban == true
                 ? "They\u{2019}re removed, can\u{2019}t rejoin, and their messages here are deleted. Unban from Admin → Reports or the web."
                 : "They can rejoin with the invite code, or anytime if the group is open.")
        }
        .alert("Block \(model.name(blockTarget))?", isPresented: Binding(get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } })) {
            Button("Block", role: .destructive) {
                if let id = blockTarget { Task { await model.block(id); blocked.insert(id) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won\u{2019}t see their messages anywhere in the app. They are not told.")
        }
    }

    private var canModerate: Bool { session.isAdmin || (model.group?.createdBy != nil && model.group?.createdBy == model.uid) }

    private func load() async {
        let rows: [MemberRow] = (try? await supabase.from("group_members").select("user_id, role")
            .eq("group_id", value: model.groupId).execute().value) ?? []
        roles = Dictionary(rows.map { ($0.user_id, $0.role ?? "member") }, uniquingKeysWith: { a, _ in a })
        let b: [BlockedRow] = (try? await supabase.from("blocked_users").select("blocked_id")
            .eq("user_id", value: model.uid).execute().value) ?? []
        blocked = Set(b.map(\.blocked_id))
    }

    private func unblock(_ id: String) async {
        _ = try? await supabase.from("blocked_users").delete().eq("user_id", value: model.uid).eq("blocked_id", value: id).execute()
        blocked.remove(id)
    }

    private func leave() async {
        _ = try? await supabase.from("group_members").delete()
            .eq("group_id", value: model.groupId).eq("user_id", value: model.uid).execute()
        onLeave()
    }
}
