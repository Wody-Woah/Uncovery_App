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
    @State private var showPasswords = false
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
                    Group {
                        if showPasswords {
                            TextField("New password (8+ characters)", text: $newPassword)
                            TextField("Repeat new password", text: $confirmPassword)
                        } else {
                            SecureField("New password (8+ characters)", text: $newPassword)
                            SecureField("Repeat new password", text: $confirmPassword)
                        }
                    }
                    .textContentType(.newPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Toggle("Show passwords", isOn: $showPasswords)
                    Button("Update password") { Task { await changePassword() } }.disabled(newPassword.isEmpty)
                    if let m = passwordMsg { Text(m.text).font(.footnote).foregroundStyle(m.ok ? palette.accent : .red) }
                }
            }
                    }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear {
            // Leaving before the profile arrived would save the empty fields over the real ones.
            guard loaded else { return }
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
            // The file name never changes, so the saved address carries a version: every screen and
            // every phone then fetches the new photo instead of a cached old one.
            let url = try supabase.storage.from("avatars").getPublicURL(path: path).absoluteString
                + "?v=\(Int(Date.now.timeIntervalSince1970))"
            await patch(["avatar_url": .string(url)])
            avatarUrl = url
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
    @State private var choseMe: [MiniProfile] = []
    @State private var stepDownFailed = false
    @State private var phone = ""
    @State private var savedPhone = ""
    @State private var phoneStatus: String?
    @State private var loaded = false

    private var uid: String { session.user?.id.uuidString.lowercased() ?? "" }
    private var available: [(profile: MiniProfile, group: String)] {
        candidates.filter { c in !partners.contains { $0.id == c.profile.id } }
    }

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
            Section {
                HStack {
                    TextField("Your phone number", text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .foregroundStyle(palette.ink)
                    if Partners.cleanPhone(phone) != savedPhone {
                        Button("Save") { Task { await savePhone() } }
                            .fontWeight(.semibold)
                    }
                }
            } header: {
                Text("Let your partners call or text you")
            } footer: {
                Text(phoneStatus ?? "Optional. Only the partners you choose can see it, and only so they can call or text you when you ask for support. Clear it any time.")
            }
            if !choseMe.isEmpty {
                Section {
                    ForEach(choseMe, id: \.id) { p in
                        HStack(spacing: 12) {
                            Avatar(url: p.avatarUrl, name: p.displayName, size: 34)
                            Text(p.name).foregroundStyle(palette.ink)
                        }
                        .swipeActions { Button("Step down", role: .destructive) { Task { await stepDown(p) } } }
                    }
                } header: {
                    Text("People who count on you")
                } footer: {
                    Text("These people chose you as a partner. If they ask for support, you\u{2019}ll see it at the top of Today. Swipe to step down; they won\u{2019}t be notified.")
                }
            }
            if partners.count < 3 && (!available.isEmpty || (loaded && candidates.isEmpty)) {
                Section("From your groups") {
                    if loaded && candidates.isEmpty { Text("Join a group to pick partners from its members.").foregroundStyle(palette.muted) }
                    ForEach(available, id: \.profile.id) { c in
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
        .formScreen()
        .navigationTitle("Accountability partners")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert("Couldn\u{2019}t step down", isPresented: $stepDownFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again in a moment.")
        }
    }

    private func load() async {
        async let mine = Partners.mine(uid)
        async let them = Partners.choseMe(uid)
        async let myPhone = Partners.myPhone(uid)
        partners = await mine
        choseMe = await them
        savedPhone = await myPhone
        phone = savedPhone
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
                let ps: [MiniProfile] = (try? await supabase.from("public_profiles").select("id, display_name, avatar_url").in("id", values: uids).execute().value) ?? []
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

    private func savePhone() async {
        let clean = Partners.cleanPhone(phone)
        if !clean.isEmpty && clean.filter(\.isNumber).count < 7 {
            phoneStatus = "That number looks too short."
            return
        }
        if await Partners.savePhone(uid, phone) {
            savedPhone = clean
            phone = clean
            phoneStatus = clean.isEmpty ? "Removed. Your partners can still see your alerts in the app." : "Saved. Your partners can call or text you when you ask for support."
        } else {
            phoneStatus = "Couldn\u{2019}t save right now. Please try again."
        }
    }

    private func stepDown(_ p: MiniProfile) async {
        choseMe.removeAll { $0.id == p.id }
        if !(await Partners.stepDown(uid, from: p.id)) {
            choseMe = await Partners.choseMe(uid)
            stepDownFailed = true
        }
    }

    private func remove(_ p: MiniProfile) async {
        partners.removeAll { $0.id == p.id }
        _ = try? await supabase.from("profile_partners").delete().eq("user_id", value: uid).eq("partner_id", value: p.id).execute()
    }
}

/// More → Reading voice. Natural voices first (bundled previews, one shared download), speed,
/// then the phone's own voices as a fallback.
struct VoicePickerView: View {
    @Environment(\.palette) private var palette
    @State private var narrator = Narrator.shared
    @State private var systemSelected = UserDefaults.standard.string(forKey: SpeechReader.voiceKey)
    @State private var systemPreview = SpeechReader()
    @State private var showPhoneVoices = false
    @State private var confirmRemove = false
    private let systemVoices = SpeechReader.voices()

    var body: some View {
        List {
            Group {
                Section {
                    Text("Every devotion can be read aloud. Pick the voice that feels right to you. Tap the play button to hear one.")
                        .font(.subheadline).foregroundStyle(palette.ink)
                }
                Section {
                    ForEach(naturalVoices) { v in
                        HStack(spacing: 12) {
                            Button {
                                if narrator.previewing == v.id { narrator.stopPreview() } else { narrator.preview(v) }
                            } label: {
                                Image(systemName: narrator.previewing == v.id ? "speaker.wave.3.fill" : "play.circle.fill")
                                    .font(.title2).foregroundStyle(palette.accent)
                                    .symbolEffect(.variableColor.iterative, isActive: narrator.previewing == v.id)
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 30)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(narrator.previewing == v.id ? "Stop \(v.name)" : "Hear \(v.name)")
                            Button {
                                narrator.voiceId = v.id
                                narrator.useNatural = true
                                narrator.preview(v)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(v.name).foregroundStyle(palette.ink)
                                            if v.id == "af_heart" {
                                                Text("Recommended").font(.caption2.weight(.semibold)).foregroundStyle(palette.accent)
                                            }
                                        }
                                        Text(v.blurb).font(.caption).foregroundStyle(palette.muted)
                                    }
                                    Spacer()
                                    if narrator.useNatural && narrator.voiceId == v.id {
                                        Image(systemName: "checkmark").foregroundStyle(palette.accent)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(narrator.useNatural && narrator.voiceId == v.id ? .isSelected : [])
                        }
                    }
                } header: {
                    Text("Natural voices")
                } footer: {
                    Text(downloadFooter)
                }
                Section { downloadRow }
                Section {
                    Picker("Reading speed", selection: $narrator.speed) {
                        Text("Slower").tag(0.85)
                        Text("Normal").tag(1.0)
                        Text("Faster").tag(1.15)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Speed")
                }
                Section {
                    DisclosureGroup("Phone voices", isExpanded: $showPhoneVoices) {
                        ForEach(systemVoices, id: \.identifier) { v in
                            Button {
                                systemSelected = v.identifier
                                UserDefaults.standard.set(v.identifier, forKey: SpeechReader.voiceKey)
                                narrator.useNatural = false
                                systemPreview.speak(["Wait for the Lord; be strong and take heart."], voice: v)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.name).foregroundStyle(palette.ink)
                                        Text(SpeechReader.qualityLabel(v)).font(.caption).foregroundStyle(palette.muted)
                                    }
                                    Spacer()
                                    if !narrator.useNatural && systemSelected == v.identifier {
                                        Image(systemName: "checkmark").foregroundStyle(palette.accent)
                                    }
                                }
                            }
                        }
                    }
                    .tint(palette.ink)
                } footer: {
                    Text("Built into iPhone. No download, but they sound more robotic.")
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Reading voice")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { narrator.stopPreview(); systemPreview.stop() }
        .confirmationDialog("Remove the natural voices?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove download", role: .destructive) { narrator.removeDownload() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Frees \(Narrator.downloadSizeText). Listen uses the phone voice until you download them again.")
        }
    }

    private var downloadFooter: String {
        switch narrator.modelState {
        case .ready: "All natural voices are on this phone and work offline."
        case .failed: "The phone voice reads in the meantime. You can try the natural voices again any time."
        default: "The natural voices share one download (\(Narrator.downloadSizeText)). Until it finishes, the phone voice reads."
        }
    }

    @ViewBuilder
    private var downloadRow: some View {
        switch narrator.modelState {
        case .absent:
            Button { narrator.download() } label: {
                Label("Download natural voices · \(Narrator.downloadSizeText)", systemImage: "arrow.down.circle")
            }
        case .downloading(let f):
            HStack(spacing: 12) {
                ProgressView(value: f).tint(palette.accent)
                Text("\(Int(f * 100))%").font(.caption.monospacedDigit()).foregroundStyle(palette.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Downloading natural voices, \(Int(f * 100)) percent")
        case .ready:
            HStack {
                Label("Downloaded", systemImage: "checkmark.circle.fill").foregroundStyle(palette.ink)
                Spacer()
                Button("Remove", role: .destructive) { confirmRemove = true }
            }
        case .failed:
            Button { narrator.download() } label: {
                Label("Natural voices couldn\u{2019}t start on this device. Try again", systemImage: "arrow.clockwise")
            }
        }
    }
}
