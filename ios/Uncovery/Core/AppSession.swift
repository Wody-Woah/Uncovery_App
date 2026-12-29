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
    /// Site admin (a row in `admins`): unlocks More → Admin and moderation in every group.
    private(set) var isAdmin = false
    /// Unread group messages per group, from group_read_receipts (the web's SessionProvider logic).
    private(set) var unreadByGroup: [String: Int] = [:]
    var unreadTotal: Int { unreadByGroup.values.reduce(0, +) }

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
                    do {
                        let fresh = try await supabase.auth.session
                        user = fresh.user
                        state = .signedIn
                        await loadProfile()
                    } catch {
                        // Offline: keep the saved sign-in so cached devotions still open. The SDK
                        // refreshes on the next request once online, and signs out if the account
                        // was really signed out or deleted.
                        if let session, Self.isOffline(error) {
                            user = session.user
                            state = .signedIn
                        } else {
                            clear()
                        }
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
        let rows: [[String: String]] = (try? await supabase.from("admins").select("user_id")
            .eq("user_id", value: id.uuidString.lowercased()).execute().value) ?? []
        isAdmin = !rows.isEmpty
    }

    /// People this user blocked. Their messages are hidden everywhere: chats, previews and badges.
    func blockedIds() async -> [String] {
        guard let uid = user?.id.uuidString.lowercased() else { return [] }
        let rows: [BlockedRow] = (try? await supabase.from("blocked_users").select("blocked_id").eq("user_id", value: uid).execute().value) ?? []
        return rows.map(\.blocked_id)
    }

    /// PostgREST `or` filter for "not from someone I blocked" that keeps system messages (no sender).
    nonisolated static func notBlocked(_ ids: [String]) -> String? {
        ids.isEmpty ? nil : "user_id.is.null,user_id.not.in.(\(ids.joined(separator: ",")))"
    }

    func refreshUnread() async {
        guard let uid = user?.id.uuidString.lowercased() else { return }
        let blockedFilter = Self.notBlocked(await blockedIds())
        let client = supabase
        guard let receipts: [ReceiptRow] = try? await supabase.from("group_read_receipts")
            .select("group_id, last_read_at").eq("user_id", value: uid).execute().value else { return }
        var next: [String: Int] = [:]
        await withTaskGroup(of: (String, Int).self) { tasks in
            for r in receipts {
                tasks.addTask {
                    var q = client.from("group_messages")
                        .select("id", head: true, count: .exact)
                        .eq("group_id", value: r.group_id)
                        .neq("user_id", value: uid)
                        .gt("created_at", value: r.last_read_at)
                    if let blockedFilter { q = q.or(blockedFilter) }
                    let res = try? await q.execute()
                    return (r.group_id, res?.count ?? 0)
                }
            }
            for await (gid, n) in tasks { next[gid] = n }
        }
        unreadByGroup = next
    }

    /// Opening a group clears its badge right away, then saves the receipt.
    func markRead(_ groupId: String) async {
        unreadByGroup[groupId] = 0
        guard let uid = user?.id.uuidString.lowercased() else { return }
        _ = try? await supabase.from("group_read_receipts")
            .upsert(["user_id": uid, "group_id": groupId, "last_read_at": ISODate.now()], onConflict: "user_id,group_id")
            .execute()
    }

    func signOut() async {
        // Daily reminders belong to the person signing out (or deleting their account).
        Reminders.shared.turnOff()
        await Push.shared.unregister()
        try? await supabase.auth.signOut()
        clear()
    }

    private static func isOffline(_ error: Error) -> Bool {
        (error as NSError).domain == NSURLErrorDomain
    }

    private func clear() {
        user = nil
        profile = nil
        isAdmin = false
        unreadByGroup = [:]
        state = .signedOut
    }
}
