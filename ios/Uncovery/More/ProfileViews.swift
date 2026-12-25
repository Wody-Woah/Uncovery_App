import SwiftUI
import PhotosUI
import AVFoundation
import Supabase

let intents: [(value: String, title: String, sub: String)] = [
    ("recovery", "I\u{2019}m in recovery", "Newly sober or years in. We\u{2019}ll add a Days Clean counter."),
    ("supporting", "I\u{2019}m walking with someone who is", "A spouse, parent, sponsor, or friend."),
    ("faith", "I\u{2019}m rebuilding my faith", "Questioning, returning, or starting over."),
    ("reading", "I just want a daily reading", "Keep it simple. One devotion a day."),
]

/// app/profile: photo, name, bio, intent, clean date, daily spend, password.
struct ProfileEditView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var name = ""
    @State private var bio = ""
    @State private var intent = ""
    @State private var hasCleanDate = false
    @State private var cleanDate = Date.now
    @State private var spend = ""
    @State private var photo: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var avatarBusy = false
    @State private var avatarUrl: String?
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var passwordMsg: (ok: Bool, text: String)?
    @State private var loaded = false

    private var uid: String { session.user?.id.uuidString.lowercased() ?? "" }

    var body: some View {
        Form {
            Group {
            Section {
                HStack(spacing: 16) {
                    Button { pickingPhoto = true } label: {
                        Avatar(url: avatarUrl, name: name, size: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill").font(.caption2).foregroundStyle(.white)
                                    .frame(width: 26, height: 26).background(palette.steel, in: .circle)
                                    .overlay(Circle().stroke(palette.card, lineWidth: 2))
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change photo")
                    .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(avatarBusy ? "Working…" : "Tap the photo to change it.").font(.caption).foregroundStyle(palette.muted)
                        if avatarUrl != nil && !avatarBusy {
                            Button("Remove photo", role: .destructive) { Task { await removePhoto() } }.font(.caption)
                        }
                    }
                }
                TextField("Display name", text: $name)
                    .onSubmit { Task { await patch(["display_name": .string(name.trimmingCharacters(in: .whitespaces))]) } }
                TextField("A little about you…", text: $bio, axis: .vertical).lineLimit(2...4)
                LabeledContent("Email", value: session.user?.email ?? "")
            } footer: {
                Text("Your name is how you appear to others in groups.")
            }

            Section("What brings you here") {
                Picker("Intent", selection: $intent) {
                    ForEach(intents, id: \.value) { Text($0.title).tag($0.value) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .onChange(of: intent) { old, new in if loaded && old != new { Task { await patch(["intent": .string(new)]) } } }
            }

            Section {
                Toggle("I have a clean date", isOn: $hasCleanDate)
                if hasCleanDate {
                    DatePicker("Clean date", selection: $cleanDate, in: ...Date.now, displayedComponents: .date)
                }
                HStack {
                    Text("$").foregroundStyle(palette.muted)
                    TextField("Money you used to spend per day (optional)", text: $spend)
                        .keyboardType(.decimalPad)
                }
            } header: {
                Text("Clean time")
            } footer: {
                Text("Counted on your local calendar and never shared. Changing the date resets which milestones you have seen. The daily amount shows a \u{201C}Saved\u{201D} figure on Journey.")
            }
            .onChange(of: hasCleanDate) { if loaded { Task { await saveClean() } } }
            .onChange(of: cleanDate) { if loaded { Task { await saveClean() } } }

            if session.user?.appMetadata["provider"]?.stringValue == "email" {
                Section("Change password") {
                    SecureField("New password (8+ characters)", text: $newPassword).textContentType(.newPassword)
                    SecureField("Repeat new password", text: $confirmPassword).textContentType(.newPassword)
                    Button("Update password") { Task { await changePassword() } }.disabled(newPassword.isEmpty)
                    if let m = passwordMsg { Text(m.text).font(.footnote).foregroundStyle(m.ok ? palette.accent : .red) }
                }
            }
                    }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear {
            Task {
                var fields: [String: AnyJSON] = ["bio": bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .null : .string(bio.trimmingCharacters(in: .whitespacesAndNewlines))]
                let n = name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { fields["display_name"] = .string(n) }
                fields["daily_spend"] = Double(spend).map(AnyJSON.double) ?? .null
                await patch(fields)
            }
        }
        .onChange(of: photo) { Task { await upload() } }
    }

    private func load() async {
        await session.loadProfile()
        let p = session.profile
        name = p?.displayName ?? ""
        bio = p?.bio ?? ""
        intent = p?.intent ?? "recovery"
        avatarUrl = p?.avatarUrl
        if let c = p?.cleanDate {
            let (y, m, d) = Dates.parts(c)
            cleanDate = Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) ?? .now
            hasCleanDate = true
        }
        spend = p?.dailySpend.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? String(Int($0)) : String($0) } ?? ""
        try? await Task.sleep(for: .milliseconds(50))
        loaded = true
    }

    private func patch(_ fields: [String: AnyJSON]) async {
        var f = fields
        f["updated_at"] = .string(ISODate.now())
        _ = try? await supabase.from("profiles").update(f).eq("id", value: uid).execute()
        await session.loadProfile()
    }

    private func saveClean() async {
        let value = hasCleanDate ? Dates.localDateString(cleanDate) : nil
        guard value != session.profile?.cleanDate else { return }
        await patch(["clean_date": value.map(AnyJSON.string) ?? .null, "show_clean_date_card": .bool(value != nil)])
        await UserFlags.set(uid, ["shown_clean_milestones": .array([])])
    }

    private func upload() async {
        guard let photo, let data = try? await photo.loadTransferable(type: Data.self), let img = UIImage(data: data) else { return }
        avatarBusy = true
        defer { avatarBusy = false }
        // Center square crop, 512px JPEG.
        let side = min(img.size.width, img.size.height)
        let crop = CGRect(x: (img.size.width - side) / 2, y: (img.size.height - side) / 2, width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { _ in
            img.draw(in: CGRect(x: -crop.minX * 512 / side, y: -crop.minY * 512 / side, width: img.size.width * 512 / side, height: img.size.height * 512 / side))
        }
        guard let jpeg = out.jpegData(compressionQuality: 0.88) else { return }
        let path = "\(uid)/avatar.jpg"
        do {
            try await supabase.storage.from("avatars").upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))
            let url = try supabase.storage.from("avatars").getPublicURL(path: path).absoluteString
            await patch(["avatar_url": .string(url)])
            avatarUrl = "\(url)?t=\(Int(Date.now.timeIntervalSince1970))"
        } catch {}
    }

    private func removePhoto() async {
        avatarBusy = true
        defer { avatarBusy = false }
        _ = try? await supabase.storage.from("avatars").remove(paths: ["\(uid)/avatar.jpg"])
        await patch(["avatar_url": .null])
        avatarUrl = nil
    }

    private func changePassword() async {
        guard newPassword.count >= 8 else { passwordMsg = (false, "Use at least 8 characters."); return }
        guard newPassword == confirmPassword else { passwordMsg = (false, "The passwords do not match."); return }
        do {
            _ = try await supabase.auth.update(user: UserAttributes(password: newPassword))
            passwordMsg = (true, "Password updated.")
            newPassword = ""
            confirmPassword = ""
        } catch {
            passwordMsg = (false, friendlyAuthError(error))
        }
    }
}

/// Accountability partners: up to three people from your groups. They are told when you ask
/// for support.
struct PartnersView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var partners: [MiniProfile] = []
    @State private var candidates: [(profile: MiniProfile, group: String)] = []
    @State private var loaded = false

    private var uid: String { session.user?.id.uuidString.lowercased() ?? "" }

    var body: some View {
        List {
            Group {
            Section {
                if partners.isEmpty { Text("No partners yet.").foregroundStyle(palette.muted) }
                ForEach(partners, id: \.id) { p in
                    HStack(spacing: 12) {
                        Avatar(url: p.avatarUrl, name: p.displayName, size: 34)
                        Text(p.name).foregroundStyle(palette.ink)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { Task { await remove(p) } } }
                }
            } header: {
                Text("Your partners · \(partners.count) of 3")
            } footer: {
                Text("When you tap \u{201C}Tell my accountability partners\u{201D} on the support screen, these people are told you\u{2019}re having a hard moment. Nothing else is shared.")
            }
            if partners.count < 3 {
                Section("From your groups") {
                    if loaded && candidates.isEmpty { Text("Join a group to pick partners from its members.").foregroundStyle(palette.muted) }
                    ForEach(candidates.filter { c in !partners.contains { $0.id == c.profile.id } }, id: \.profile.id) { c in
                        Button { Task { await add(c.profile) } } label: {
                            HStack(spacing: 12) {
                                Avatar(url: c.profile.avatarUrl, name: c.profile.displayName, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.profile.name).foregroundStyle(palette.ink)
                                    Text(c.group).font(.caption).foregroundStyle(palette.muted)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(palette.accent)
                            }
                        }
                        .accessibilityLabel("Add \(c.profile.name) as a partner")
                    }
                }
            }
                    }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .navigationTitle("Accountability partners")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        struct P: Decodable { let partner_id: String }
        let ids = ((try? await supabase.from("profile_partners").select("partner_id").eq("user_id", value: uid).execute().value as [P]) ?? []).map(\.partner_id)
        if !ids.isEmpty {
            partners = (try? await supabase.from("profiles").select("id, display_name, avatar_url").in("id", values: ids).execute().value) ?? []
        }
        let gids = ((try? await supabase.from("group_members").select("group_id").eq("user_id", value: uid).execute().value as [GroupIdRow]) ?? []).map(\.group_id)
        if !gids.isEmpty {
            let gs: [ChatGroup] = (try? await supabase.from("groups").select("id, name, description, is_public").in("id", values: gids).execute().value) ?? []
            let ms: [GroupMemberPair] = (try? await supabase.from("group_members").select("group_id, user_id").in("group_id", values: gids)
                .neq("user_id", value: uid).execute().value) ?? []
            let gname = Dictionary(gs.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            var firstGroup: [String: String] = [:]
            for m in ms where firstGroup[m.user_id] == nil { firstGroup[m.user_id] = gname[m.group_id] ?? "" }
            let uids = Array(firstGroup.keys)
            if !uids.isEmpty {
                let ps: [MiniProfile] = (try? await supabase.from("profiles").select("id, display_name, avatar_url").in("id", values: uids).execute().value) ?? []
                candidates = ps.map { ($0, firstGroup[$0.id] ?? "") }.sorted { $0.0.name < $1.0.name }
            }
        }
        loaded = true
    }

    private func add(_ p: MiniProfile) async {
        guard partners.count < 3, !partners.contains(where: { $0.id == p.id }) else { return }
        partners.append(p)
        do { try await supabase.from("profile_partners").insert(["user_id": uid, "partner_id": p.id]).execute() }
        catch { partners.removeAll { $0.id == p.id } }
    }

    private func remove(_ p: MiniProfile) async {
        partners.removeAll { $0.id == p.id }
        _ = try? await supabase.from("profile_partners").delete().eq("user_id", value: uid).eq("partner_id", value: p.id).execute()
    }
}

/// More → Reading voice: pick from the voices on this phone, preview them, and learn how to add
/// the free Premium ones (apps can't download voices themselves).
struct VoicePickerView: View {
    @Environment(\.palette) private var palette
    @State private var selected = UserDefaults.standard.string(forKey: SpeechReader.voiceKey)
    @State private var preview = SpeechReader()
    private let voices = SpeechReader.voices()

    var body: some View {
        List {
            Group {
                if !voices.contains(where: { $0.quality != .default }) {
                    Section {
                        Label("Only basic voices are on this phone. A free Premium voice sounds far more natural.", systemImage: "waveform")
                            .font(.subheadline).foregroundStyle(palette.ink)
                    }
                }
                Section {
                    Button { choose(nil) } label: {
                        row(title: "Best available", sub: voices.first.map { "Currently \($0.name) · \(SpeechReader.qualityLabel($0))" } ?? "", on: selected == nil)
                    }
                    ForEach(voices, id: \.identifier) { v in
                        Button { choose(v.identifier) } label: {
                            row(title: v.name, sub: "\(SpeechReader.qualityLabel(v)) · \(Locale.current.localizedString(forIdentifier: v.language) ?? v.language)",
                                on: selected == v.identifier)
                        }
                    }
                } footer: {
                    Text("Tap a voice to hear it.")
                }
                Section("Add a better voice") {
                    Text("Open Settings › Accessibility › Read & Speak › Voices › English, pick a voice marked Premium or Enhanced (Ava, Zoe, Evan and Nathan are good), and download it. It shows up here right away.")
                        .font(.footnote).foregroundStyle(palette.muted)
                    Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }
            }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .navigationTitle("Reading voice")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { preview.stop() }
    }

    private func row(title: String, sub: String, on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(palette.ink)
                if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(palette.muted) }
            }
            Spacer()
            if on { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
        }
    }

    private func choose(_ id: String?) {
        selected = id
        UserDefaults.standard.set(id, forKey: SpeechReader.voiceKey)
        let v = id.flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? voices.first
        preview.speak(["Wait for the Lord; be strong and take heart."], voice: v)
    }
}
