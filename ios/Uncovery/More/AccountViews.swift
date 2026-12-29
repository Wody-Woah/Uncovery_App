import SwiftUI
import Supabase
import AuthenticationServices

/// app/settings/blocked: everyone you blocked, with Unblock.
struct BlockedPeopleView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var people: [MiniProfile] = []
    @State private var loaded = false

    var body: some View {
        List {
            Group {
            if loaded && people.isEmpty {
                Text("You haven\u{2019}t blocked anyone.").foregroundStyle(palette.muted)
            }
            ForEach(people, id: \.id) { p in
                HStack(spacing: 12) {
                    Avatar(url: p.avatarUrl, name: p.displayName, size: 36)
                    Text(p.name).foregroundStyle(palette.ink)
                    Spacer()
                    Button("Unblock") { Task { await unblock(p.id) } }
                        .buttonStyle(.glass)
                }
            }
                    }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Blocked people")
        .task { await load() }
    }

    private func load() async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        let rows: [BlockedRow] = (try? await supabase.from("blocked_users").select("blocked_id").eq("user_id", value: uid).execute().value) ?? []
        let ids = rows.map(\.blocked_id)
        people = ids.isEmpty ? [] :
            ((try? await supabase.from("public_profiles").select("id, display_name, avatar_url").in("id", values: ids).execute().value) ?? [])
        loaded = true
    }

    private func unblock(_ id: String) async {
        guard let uid = session.user?.id.uuidString.lowercased() else { return }
        _ = try? await supabase.from("blocked_users").delete().eq("user_id", value: uid).eq("blocked_id", value: id).execute()
        people.removeAll { $0.id == id }
    }
}

/// app/delete-account: in-app deletion (App Review 5.1.1(v)), with the email fallback.
struct DeleteAccountView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?

    private var usesApple: Bool {
        guard let user = session.user else { return false }
        return user.identities?.contains { $0.provider == "apple" } == true
            || user.appMetadata["provider"]?.stringValue == "apple"
    }

    private var ready: Bool { confirm.trimmingCharacters(in: .whitespaces).uppercased() == "DELETE" }

    var body: some View {
        Form {
            Group {
            Section {
                Text("This permanently deletes your account and everything you created: your profile, reading history, bookmarks, notes, journal, check-ins and group messages. Groups you started pass to the longest-standing member. This cannot be undone.")
                    .foregroundStyle(palette.ink)
            }
            Section {
                TextField("Type DELETE to confirm", text: $confirm)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button(busy ? "Deleting…" : "Delete my account", role: .destructive) { Task { await delete() } }
                    .disabled(!ready || busy)
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
            Section {
                Text("Can\u{2019}t sign in? Email \(contactEmail) from the address on your account and we will delete it within 7 days and confirm by email.")
                    .font(.footnote)
                    .foregroundStyle(palette.muted)
            }
                    }
            .listRowBackground(palette.card)
        }
        .formScreen()
        .navigationTitle("Delete account")
    }

    private func delete() async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            let uid = session.user?.id.uuidString.lowercased()
            // Signed in with Apple: Apple confirms it's them, then the server revokes the app's
            // Sign in with Apple grant before the account goes (App Review 5.1.1(v)).
            if usesApple {
                guard let code = await AppleReauth.authorizationCode() else {
                    error = "Confirm with Apple to delete your account. Nothing was deleted."
                    return
                }
                // A revoke that fails (Apple down) doesn't keep someone from deleting their account.
                _ = try? await supabase.functions.invoke("revoke-apple", options: FunctionInvokeOptions(body: ["code": code]))
            }
            try await supabase.rpc("delete_my_account").execute()
            // The profile photo lives in storage, outside the tables delete_my_account clears.
            // Removed only once the account is gone (the session token is still valid here), so a
            // failed delete never leaves a profile pointing at a missing photo.
            if let uid { _ = try? await supabase.storage.from("avatars").remove(paths: ["\(uid)/avatar.jpg"]) }
            await session.signOut()
        } catch {
            self.error = "Something went wrong and nothing was deleted. Please try again, or email \(contactEmail)."
        }
    }
}

/// From George: one author update (app/updates/[id]).
struct UpdateView: View {
    let update: AuthorUpdate
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "From George", color: palette.accent)
                Text(update.title).font(.serif(26)).foregroundStyle(palette.ink)
                if let at = update.publishedAt ?? update.createdAt, let d = ISODate.parse(at) {
                    Text(d.formatted(date: .long, time: .omitted)).font(.footnote).foregroundStyle(palette.muted)
                }
                Text(update.body ?? "")
                    .font(.serif(17, .regular))
                    .lineSpacing(7)
                    .foregroundStyle(palette.bodyText)
                    .textSelection(.enabled)
            }
            .padding(24)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(palette.paper)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Asks Apple for a fresh authorization code (the Sign in with Apple sheet, usually one Face ID
/// tap). nil when the person cancels or Apple fails.
@MainActor
final class AppleReauth: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<String?, Never>?
    private static var current: AppleReauth?

    static func authorizationCode() async -> String? {
        let reauth = AppleReauth()
        current = reauth
        defer { current = nil }
        return await withCheckedContinuation { c in
            reauth.continuation = c
            let request = ASAuthorizationAppleIDProvider().createRequest()
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = reauth
            controller.presentationContextProvider = reauth
            controller.performRequests()
        }
    }

    private func finish(_ code: String?) {
        continuation?.resume(returning: code)
        continuation = nil
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let code = (authorization.credential as? ASAuthorizationAppleIDCredential)?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        MainActor.assumeIsolated { finish(code) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated { finish(nil) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}
