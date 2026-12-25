import Foundation
import Observation
import Supabase

/// Who is signed in and their profile (the iOS side of components/SessionProvider.tsx).
@Observable
final class AppSession {
    enum State { case loading, signedOut, signedIn }

    private(set) var state: State = .loading
    private(set) var user: User?
    private(set) var profile: Profile?

    /// Called by the theme store when a profile with a saved theme loads.
    var onProfileLoaded: ((Profile) -> Void)?

    func start() async {
        for await (event, session) in supabase.auth.authStateChanges {
            switch event {
            case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                if let session, !session.isExpired {
                    let changed = user?.id != session.user.id
                    user = session.user
                    state = .signedIn
                    if changed || profile == nil { await loadProfile() }
                } else if event == .initialSession {
                    // Expired local session: let the SDK refresh it, otherwise show sign-in.
                    if let fresh = try? await supabase.auth.session {
                        user = fresh.user
                        state = .signedIn
                        await loadProfile()
                    } else {
                        clear()
                    }
                }
            case .signedOut, .userDeleted:
                clear()
            default:
                break
            }
        }
    }

    func loadProfile() async {
        guard let id = user?.id else { return }
        do {
            let p: Profile = try await supabase.from("profiles")
                .select()
                .eq("id", value: id)
                .single()
                .execute()
                .value
            profile = p
            onProfileLoaded?(p)
        } catch {
            // Keep the app usable without a profile row.
        }
    }

    func signOut() async {
        try? await supabase.auth.signOut()
        clear()
    }

    private func clear() {
        user = nil
        profile = nil
        state = .signedOut
    }
}
