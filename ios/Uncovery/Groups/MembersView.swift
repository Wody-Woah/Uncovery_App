import SwiftUI
import Supabase

/// app/groups/[id]/members: who is in the group, the invite code for private groups,
/// block / unblock, and leave.
struct MembersView: View {
    let model: ChatModel
    var onLeave: () -> Void = {}

    @Environment(\.palette) private var palette
    @State private var roles: [String: String] = [:]
    @State private var blocked: Set<String> = []
    @State private var confirmLeave = false
    @State private var blockTarget: String?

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
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 32, height: 32)
                            }
                            .accessibilityLabel("Options for \(model.name(id))")
                        }
                    }
                }
            }

            Section {
                Button("Leave group", role: .destructive) { confirmLeave = true }
            }
                    }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .navigationTitle(model.group?.name ?? "Members")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog("Leave \(model.group?.name ?? "this group")?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave group", role: .destructive) { Task { await leave() } }
        } message: {
            Text("You can rejoin later with the invite code.")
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
