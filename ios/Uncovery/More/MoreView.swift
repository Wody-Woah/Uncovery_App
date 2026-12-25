import SwiftUI

/// Settings: profile, partners, appearance, lock, account, links, sign out.
struct MoreView: View {
    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var theme
    @Environment(AppLock.self) private var lock
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var theme = theme
        @Bindable var lock = lock
        NavigationStack {
            List {
                Section {
                    NavigationLink { ProfileEditView() } label: {
                    HStack(spacing: 14) {
                        Avatar(url: session.profile?.avatarUrl, name: (session.profile?.displayName ?? "").isEmpty ? session.user?.email : session.profile?.displayName, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text((session.profile?.displayName ?? "").isEmpty ? "Add your name" : session.profile!.displayName!)
                                .font(.serif(19))
                                .foregroundStyle(palette.ink)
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

                Section("Appearance") {
                    Picker("Theme", selection: Binding(get: { theme.mode }, set: { theme.choose($0) })) {
                        ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    NavigationLink { VoicePickerView() } label: {
                        LabeledContent("Reading voice", value: SpeechReader.preferredVoice()?.name ?? "System")
                    }
                    Picker("Reading text size", selection: $theme.textSize) {
                        Text("Small").tag(0)
                        Text("Default").tag(1)
                        Text("Large").tag(2)
                    }
                }
                .listRowBackground(palette.card)

                Section {
                    Toggle(isOn: Binding(get: { lock.enabled }, set: { on in
                        if on { Task { if await lock.authenticate(reason: "Turn on the lock for your journal and check-ins") { lock.enabled = true } } }
                        else { lock.enabled = false }
                    })) { Label("Lock journal and check-ins", systemImage: "faceid") }
                } footer: {
                    Text("Asks for Face ID or your passcode before opening them.")
                }
                .listRowBackground(palette.card)

                Section("Privacy and account") {
                    NavigationLink("Blocked people") { BlockedPeopleView() }
                    NavigationLink("Delete my account") { DeleteAccountView() }
                        .foregroundStyle(palette.sunrise)
                }
                .listRowBackground(palette.card)

                Section("About") {
                    Link("Privacy policy", destination: Backend.webBase.appending(path: "privacy"))
                    Link("Terms of service", destination: Backend.webBase.appending(path: "terms"))
                    Link("Contact George", destination: URL(string: "mailto:george@rootawakeningfarm.org")!)
                }
                .listRowBackground(palette.card)

                Section {
                    Button("Sign out", role: .destructive) {
                        Task { await session.signOut() }
                    }
                }
                .listRowBackground(palette.card)
            }
            .scrollContentBackground(.hidden)
            .background(palette.ground)
            .navigationTitle("More")
        }
    }
}

struct Avatar: View {
    let url: String?
    let name: String?
    var size: CGFloat = 36
    @Environment(\.palette) private var palette

    private var initials: String {
        let parts = (name ?? "?").split(separator: " ").prefix(2).compactMap(\.first)
        return parts.isEmpty ? "?" : String(parts).uppercased()
    }

    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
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
    }
}
