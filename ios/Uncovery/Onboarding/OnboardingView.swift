import SwiftUI
import Network
import Supabase

/// app/onboarding, plus theme and listening steps: intent, name, clean date (recovery only), look,
/// voice, quiet hour.
struct OnboardingView: View {
    let onFinish: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var theme
    @Environment(\.palette) private var palette
    @State private var step = 1
    @State private var intent = "recovery"
    @State private var name = ""
    @State private var hasCleanDate = false
    @State private var cleanDate = Date.now
    @State private var look: ThemeMode = .dark
    @State private var reminderHour = 7
    @State private var saving = false
    @State private var narrator = Narrator.shared
    /// Off on cellular so nobody spends 90 MB of data without choosing to.
    @State private var downloadVoices = true

    private let total = 6
    private let featured = ["af_heart", "am_michael", "af_nicole", "bf_emma"]
    private var uid: String { session.user?.id.uuidString.lowercased() ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    ForEach(1...total, id: \.self) { i in
                        Capsule().fill(i <= step ? palette.accent : palette.accent.opacity(0.25)).frame(width: 28, height: 4)
                    }
                }
                .accessibilityElement().accessibilityLabel("Step \(step) of \(total)")
                Spacer()
                Button("Skip") { Task { await finish() } }.font(.footnote.weight(.medium)).foregroundStyle(palette.muted)
                    .frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: step == 1 ? "Welcome\(name.isEmpty ? "" : ", \(name.split(separator: " ").first ?? "")")" : "Step \(step) of \(total)", color: palette.accent)
                    Text(title).font(.serif(30)).foregroundStyle(palette.ink)
                    Text(subtitle).font(.body).foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 32)
                content.padding(.top, 26)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 8) {
                Button { Task { await next() } } label: {
                    Text(saving ? "One moment…" : step == total ? "Start today\u{2019}s reading" : "Continue")
                        .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent).tint(palette.navy).controlSize(.large)
                .disabled(saving)
                if step > 1 && step < total {
                    Button("Skip for now") { advance() }.font(.subheadline.weight(.medium)).foregroundStyle(palette.muted).frame(minHeight: 40)
                }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background { AppBackground(forText: true) }
        .animation(.easeInOut(duration: 0.2), value: step)
        .task {
            name = session.profile?.displayName ?? ""
            if let i = session.profile?.intent { intent = i }
            // Most people prefer dark; preview it right away so nobody is blinded on first launch.
            theme.mode = .dark
            downloadVoices = await !Self.onCellular()
        }
    }

    private var title: String {
        switch step {
        case 1: "What brings you here?"
        case 2: "What should we call you?"
        case 3: "Do you have a clean date?"
        case 4: "How should it look?"
        case 5: "Would you rather listen?"
        default: "When do you usually have a quiet minute?"
        }
    }

    private var subtitle: String {
        switch step {
        case 1: "We\u{2019}ll shape your first week around it. Nothing here is shared."
        case 2: "This is how your name appears to others in groups. A first name or nickname is fine."
        case 3: "We\u{2019}ll count your days and mark the milestones. You can add or change this any time, and it is never shared."
        case 4: "Dark is easy on the eyes at night. You can change this any time in More."
        case 5: "Every devotion can be read aloud to you. Pick a voice that feels right. Tap one to hear it."
        default: "We\u{2019}ll offer a reminder at this time after your first reading. Nothing is sent until you say yes."
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case 1:
            VStack(spacing: 10) {
                ForEach(intents, id: \.value) { o in
                    selectable(selected: intent == o.value, action: { intent = o.value }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.title).font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                            Text(o.sub).font(.caption).foregroundStyle(palette.muted)
                        }
                    }
                }
            }
        case 2:
            TextField("Your first name or nickname", text: $name)
                .textContentType(.givenName)
                .padding(.horizontal, 16).frame(minHeight: 50)
                .background(palette.card, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.lineStrong))
                .onSubmit { Task { await next() } }
        case 3:
            VStack(alignment: .leading, spacing: 12) {
                Toggle("I have a clean date", isOn: $hasCleanDate).tint(palette.accent)
                if hasCleanDate {
                    DatePicker("Clean date", selection: $cleanDate, in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(palette.accent)
                }
                Text("Not sure, or not today? Skip this for now.").font(.caption).foregroundStyle(palette.muted)
            }
            .foregroundStyle(palette.ink)
        case 4:
            VStack(spacing: 10) {
                ForEach([(ThemeMode.dark, "Dark", "Calm navy, gold accents. Recommended.", "moon.stars.fill"),
                         (.light, "Light", "Warm paper and a soft sunrise.", "sun.max.fill"),
                         (.clock, "Follow the sun", "Light by day, dark after 7 PM or when your phone is dark.", "clock.fill")], id: \.1) { mode, label, sub, icon in
                    selectable(selected: look == mode, action: { look = mode; theme.mode = mode }) {
                        HStack(spacing: 12) {
                            Image(systemName: icon).foregroundStyle(palette.accent).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label).font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                                Text(sub).font(.caption).foregroundStyle(palette.muted)
                            }
                        }
                    }
                }
                Eyebrow(text: "Background", color: palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                BackdropChoice()
            }
        case 5:
            VStack(spacing: 10) {
                ForEach(naturalVoices.filter { featured.contains($0.id) }) { v in
                    selectable(selected: narrator.voiceId == v.id, action: {
                        narrator.voiceId = v.id
                        narrator.useNatural = true
                        narrator.preview(v)
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.name).font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                                Text(v.blurb).font(.caption).foregroundStyle(palette.muted)
                            }
                            Spacer()
                            Image(systemName: narrator.previewing == v.id ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                                .foregroundStyle(palette.accent)
                                .symbolEffect(.variableColor.iterative, isActive: narrator.previewing == v.id)
                                .accessibilityHidden(true)
                        }
                    }
                }
                Toggle(isOn: $downloadVoices) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Get the voices ready now").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                        Text("\(Narrator.downloadSizeText.prefix(1).uppercased() + Narrator.downloadSizeText.dropFirst()), best on Wi-Fi. Until then the phone\u{2019}s voice reads.")
                            .font(.caption).foregroundStyle(palette.muted)
                    }
                }
                .tint(palette.accent)
                .padding(.top, 6)
                Text("Five more voices, and reading speed, are in More \u{203A} Reading voice.")
                    .font(.caption).foregroundStyle(palette.muted).frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            Picker("Reminder time", selection: $reminderHour) {
                ForEach(5...22, id: \.self) { h in
                    Text(Calendar.current.date(from: DateComponents(hour: h))!.formatted(date: .omitted, time: .shortened)).tag(h)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
        }
    }

    private func selectable<L: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.title3).foregroundStyle(selected ? palette.accent : palette.lineStrong)
                label()
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(palette.card, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? palette.accent : palette.lineStrong, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func advance() {
        step = min(total, step + 1)
        if step == 3 && intent != "recovery" { step = 4 }
    }

    private func patch(_ fields: [String: AnyJSON]) async {
        var f = fields
        f["updated_at"] = .string(ISODate.now())
        _ = try? await supabase.from("profiles").update(f).eq("id", value: uid).execute()
    }

    private func next() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        switch step {
        case 1: await patch(["intent": .string(intent)])
        case 2:
            let n = name.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty { await patch(["display_name": .string(n)]) }
        case 3:
            if hasCleanDate { await patch(["clean_date": .string(Dates.localDateString(cleanDate)), "show_clean_date_card": .bool(true)]) }
        case 4: theme.choose(look)
        case 5:
            narrator.stopPreview()
            if downloadVoices { narrator.download() }
            UserDefaults.standard.set(true, forKey: "uncovery_listen_intro_seen")
        default:
            await patch(["reminder_hour": .integer(reminderHour), "timezone": .string(TimeZone.current.identifier)])
            await finish()
            return
        }
        advance()
    }

    private static func onCellular() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "onboarding.path")
            nonisolated(unsafe) var done = false
            monitor.pathUpdateHandler = { path in
                // Runs on `queue` only, so the flag needs no lock; it keeps a second update from resuming twice.
                guard !done else { return }
                done = true
                monitor.cancel()
                cont.resume(returning: path.isExpensive)
            }
            monitor.start(queue: queue)
        }
    }

    private func finish() async {
        if step < 4 { theme.choose(look) }
        await UserFlags.set(uid, ["has_seen_onboarding": .bool(true)])
        await session.loadProfile()
        onFinish()
    }
}
