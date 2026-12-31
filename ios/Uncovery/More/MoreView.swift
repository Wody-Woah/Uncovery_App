import SwiftUI
import Supabase

/// Settings: profile, partners, appearance, lock, account, links, sign out.
/// Split into small section views: one deep body made the debug build overflow the stack.
struct MoreView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        NavigationStack {
            List {
                MoreAccountSection()
                if session.isAdmin { MoreAdminSection() }
                MoreAppearanceSection()
                MoreReminderSection()
                MoreLockSection()
                MoreLinksSections()
            }
            .formScreen()
            .navigationTitle("More")
        }
    }
}

private struct MoreAccountSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    var body: some View {
        Section {
            NavigationLink { ProfileEditView() } label: {
            HStack(spacing: 14) {
                Avatar(url: session.profile?.avatarUrl, name: (session.profile?.displayName ?? "").isEmpty ? session.user?.email : session.profile?.displayName, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text((session.profile?.displayName ?? "").isEmpty ? "Add your name" : session.profile!.displayName!)
                            .font(.serif(19))
                            .foregroundStyle(palette.ink)
                        if SupporterStatus.shared.isSupporter {
                            Image(systemName: "heart.circle.fill").foregroundStyle(palette.sunrise)
                                .accessibilityLabel("Monthly supporter")
                        }
                    }
                    Text(session.user?.email ?? "")
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                }
            }
            .padding(.vertical, 4)
            }
            NavigationLink { PartnersView() } label: { Label("Accountability partners", systemImage: "person.2") }
        }
        .listRowBackground(palette.card)
    }
}

private struct MoreAdminSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var adminInbox = 0
    var body: some View {
        Section {
            NavigationLink { AdminView() } label: {
                HStack {
                    Label("Admin", systemImage: "key")
                    Spacer()
                    if adminInbox > 0 {
                        Text("\(adminInbox) new").font(.caption.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(palette.sunrise, in: .capsule)
                            .accessibilityLabel("\(adminInbox) open reports")
                    }
                }
            }
        } footer: {
            Text("Devotions, updates from George, reports, bug reports, users and analytics.")
        }
        .task {
            async let bugs = BugReportsAdminView.openCount()
            let reports = (try? await supabase.from("group_reports").select("id", head: true, count: .exact)
                .eq("status", value: "pending").execute().count) ?? 0
            adminInbox = await bugs + reports
        }
        .listRowBackground(palette.card)
    }
}

private struct MoreAppearanceSection: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(\.palette) private var palette
    var body: some View {
        @Bindable var theme = theme
        Section("Appearance") {
            Picker("Theme", selection: Binding(get: { theme.mode }, set: { theme.choose($0) })) {
                ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            BackdropChoice()
                .padding(.vertical, 4)
            NavigationLink { VoicePickerView() } label: {
                LabeledContent("Reading voice", value: Narrator.shared.currentVoiceName)
            }
            Picker("Reading text size", selection: $theme.textSize) {
                Text("Small").tag(0)
                Text("Default").tag(1)
                Text("Large").tag(2)
            }
        }
        .listRowBackground(palette.card)
    }
}

private struct MoreReminderSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @State private var reminders = Reminders.shared
    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { reminders.enabled }, set: { on in
                if on { Task { await reminders.turnOn(hour: session.profile?.reminderHour ?? reminders.hour) } }
                else { reminders.turnOff() }
            })) { Label("Daily reading reminder", systemImage: "bell") }
            if reminders.enabled {
                Picker("Time", selection: Binding(get: { reminders.hour }, set: { h in
                    Task {
                        await reminders.setHour(h)
                        if let uid = session.user?.id.uuidString.lowercased() {
                            _ = try? await supabase.from("profiles").update(["reminder_hour": h]).eq("id", value: uid).execute()
                        }
                    }
                })) {
                    ForEach(5..<24, id: \.self) { Text(Reminders.label($0)).tag($0) }
                }
            }
        } footer: {
            if reminders.denied {
                Button("Notifications are off for The Uncovery. Turn them on in Settings.") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .font(.footnote)
            } else {
                Text("One gentle notification a day. Days you\u{2019}ve already read are skipped.")
            }
        }
        .listRowBackground(palette.card)
    }
}

private struct MoreLockSection: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.palette) private var palette
    @State private var needsPasscode = false
    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { lock.enabled }, set: { on in
                if on {
                    // Without a passcode the lock would open for anyone: ask for one instead.
                    guard AppLock.deviceCanLock else { needsPasscode = true; return }
                    Task { if await lock.authenticate(reason: "Turn on the lock for your journal and check-ins") { lock.enabled = true } }
                }
                else { lock.enabled = false }
            })) { Label("Lock journal and check-ins", systemImage: "faceid") }
        } footer: {
            Text("Asks for Face ID or your passcode before opening them.")
        }
        .listRowBackground(palette.card)
        .alert("Set a passcode first", isPresented: $needsPasscode) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The lock uses your iPhone\u{2019}s Face ID or passcode. Turn on a passcode in Settings \u{203A} Face ID & Passcode, then try again.")
        }
    }
}

private struct MoreLinksSections: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    var body: some View {
        Group {
            Section("Privacy and account") {
                NavigationLink("Blocked people") { BlockedPeopleView() }
                NavigationLink("Delete my account") { DeleteAccountView() }
                    .foregroundStyle(palette.sunrise)
            }
            .listRowBackground(palette.card)
    
            Section {
                NavigationLink { TipJarView() } label: { Label("Support the developer", systemImage: "heart") }
            } footer: {
                Text("The app is free. Tips are optional and help keep it running.")
            }
            .listRowBackground(palette.card)
    
            Section("About") {
                Link("Privacy policy", destination: Backend.webBase.appending(path: "privacy"))
                Link("Terms of service", destination: Backend.webBase.appending(path: "terms"))
                NavigationLink { BugReportView() } label: { Label("Report a bug", systemImage: "ladybug") }
                Link(destination: URL(string: "mailto:\(contactEmail)")!) { Label("Contact us", systemImage: "envelope") }
            }
            .listRowBackground(palette.card)
    
            Section {
                Button("Sign out", role: .destructive) {
                    Task { await session.signOut() }
                }
            }
            .listRowBackground(palette.card)
        }
    }
}

struct Avatar: View {
    let url: String?
    let name: String?
    var size: CGFloat = 36
    @Environment(\.palette) private var palette

    /// Photos load only from our own storage or Google sign-in pictures: a profile can't point the
    /// app at a tracking server to log other members' IP addresses.
    static func safeURL(_ raw: String?) -> URL? {
        guard let raw, let u = URL(string: raw), u.scheme == "https", let host = u.host?.lowercased() else { return nil }
        let own = (Bundle.main.infoDictionary?["SUPABASE_URL"] as? String).flatMap { URL(string: $0)?.host?.lowercased() }
        return host == own || host.hasSuffix(".googleusercontent.com") ? u : nil
    }

    private var initials: String {
        let parts = (name ?? "?").split(separator: " ").prefix(2).compactMap(\.first)
        return parts.isEmpty ? "?" : String(parts).uppercased()
    }

    /// The photo and the address it came from. A photo shows only while its address is the current one,
    /// so a changed or removed picture never lingers (Apple's AsyncImage kept old photos on Today when the
    /// picture changed while the profile screen covered it).
    @State private var loaded: (url: URL, image: UIImage)?
    private static let cache = NSCache<NSURL, UIImage>()

    var body: some View {
        let current = Self.safeURL(url)
        Group {
            if let loaded, loaded.url == current {
                Image(uiImage: loaded.image).resizable().scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.steel)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .task(id: current) {
            guard let current else { loaded = nil; return }
            if let hit = Self.cache.object(forKey: current as NSURL) { loaded = (current, hit); return }
            guard let (data, _) = try? await URLSession.shared.data(from: current), let img = UIImage(data: data) else { return }
            Self.cache.setObject(img, forKey: current as NSURL)
            loaded = (current, img)
        }
    }
}
