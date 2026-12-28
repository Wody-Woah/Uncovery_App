import SwiftUI
import Supabase

/// What goes with a bug report so it can be reproduced: app build and phone, nothing else.
enum BugContext {
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    static var device: String {
        var sys = utsname()
        uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return "\(model), iOS \(UIDevice.current.systemVersion)"
    }
}

/// More → Report a bug: a short note to the admins, with the app version and phone attached.
struct BugReportView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            Group {
                if sent {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Thank you. It\u{2019}s been sent.", systemImage: "checkmark.circle.fill")
                                .font(.headline).foregroundStyle(palette.ink)
                            Text("The team reads every report. You won\u{2019}t get a reply for each one, but it helps make the app better for everyone.")
                                .font(.subheadline).foregroundStyle(palette.muted)
                        }
                        .padding(.vertical, 4)
                        Button("Done") { dismiss() }
                    }
                } else {
                    Section {
                        TextEditor(text: $text)
                            .frame(minHeight: 180)
                            .focused($focused)
                            .accessibilityLabel("What happened")
                            .overlay(alignment: .topLeading) {
                                if text.isEmpty {
                                    Text("What were you doing, and what went wrong?")
                                        .foregroundStyle(palette.muted)
                                        .padding(.top, 8).padding(.leading, 5)
                                        .allowsHitTesting(false)
                                }
                            }
                    } header: {
                        Text("What happened?")
                    } footer: {
                        Text("Sent with: Uncovery \(BugContext.appVersion), \(BugContext.device). Please don\u{2019}t include anything private about yourself or others.")
                    }
                    if let error {
                        Section { Text(error).font(.footnote).foregroundStyle(palette.sunrise) }
                    }
                    Section {
                        Button {
                            Task { await send() }
                        } label: {
                            HStack {
                                Text(sending ? "Sending\u{2026}" : "Send report")
                                if sending { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(trimmed.count < 5 || text.count > 4000 || sending)
                    } footer: {
                        Text("In danger or thinking about hurting yourself? This isn\u{2019}t watched around the clock. Call or text 988, or 911 in an emergency.")
                    }
                }
            }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Report a bug")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }

    private func send() async {
        sending = true
        error = nil
        defer { sending = false }
        do {
            // user_id defaults to auth.uid() on the server; RLS only accepts the signed-in person's own row.
            try await supabase.from("bug_reports").insert([
                "body": trimmed,
                "app_version": BugContext.appVersion,
                "device": BugContext.device,
                "platform": "ios"
            ]).execute()
            withAnimation { sent = true }
        } catch {
            let message = "\(error)"
            self.error = message.contains("Too many reports")
                ? "You\u{2019}ve sent a lot of reports today. Thank you! Please try again tomorrow."
                : "Couldn\u{2019}t send. Check your connection and try again."
        }
    }
}
