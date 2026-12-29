import SwiftUI
import UserNotifications
import Supabase

/// Push notifications for new messages in private groups. The phone's token is saved with
/// register_device_token; the notify-group-message Edge Function sends the pushes.
@Observable
final class Push {
    static let shared = Push()

    /// Set when a notification is tapped; Groups opens that chat and clears it.
    var openGroupId: String?
    /// The chat on screen right now: its own pushes don't show as banners.
    @ObservationIgnored var activeChatId: String?
    @ObservationIgnored private var token: String?

    private static var env: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    /// Re-registers on every launch while notifications are allowed (tokens can change).
    func registerIfAllowed() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if status == .authorized || status == .provisional {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Asked the first time someone opens a private group. iOS shows its prompt only once.
    func askIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            guard (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true else { return }
        }
        await registerIfAllowed()
    }

    func didRegister(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        Task { _ = try? await supabase.rpc("register_device_token", params: ["p_token": hex, "p_env": Self.env]).execute() }
    }

    /// Signing out: this phone stops getting that account's messages.
    func unregister() async {
        guard let token else { return }
        _ = try? await supabase.rpc("unregister_device_token", params: ["p_token": token]).execute()
        self.token = nil
    }

    // MARK: Mutes

    static func isMuted(_ groupId: String, uid: String) async -> Bool {
        let rows: [[String: String]] = (try? await supabase.from("group_mutes").select("group_id")
            .eq("group_id", value: groupId).eq("user_id", value: uid).execute().value) ?? []
        return !rows.isEmpty
    }

    static func setMuted(_ muted: Bool, groupId: String, uid: String) async -> Bool {
        do {
            if muted {
                try await supabase.from("group_mutes").upsert(["user_id": uid, "group_id": groupId]).execute()
            } else {
                try await supabase.from("group_mutes").delete().eq("group_id", value: groupId).eq("user_id", value: uid).execute()
            }
            return true
        } catch {
            return false
        }
    }
}

/// Receives the push token and handles notifications while the app is open or tapped.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.shared.didRegister(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let groupId = notification.request.content.userInfo["groupId"] as? String
        let active = await MainActor.run { Push.shared.activeChatId }
        if let groupId, groupId == active { return [] }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let groupId = response.notification.request.content.userInfo["groupId"] as? String else { return }
        await MainActor.run { Push.shared.openGroupId = groupId }
    }
}
