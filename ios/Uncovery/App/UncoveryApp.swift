import SwiftUI
import Supabase

@main
struct UncoveryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session = AppSession()
    @State private var theme = ThemeStore()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(theme)
                .environment(lock)
                .environment(\.palette, theme.palette)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.palette.accent)
                .task {
                    session.onProfileLoaded = { [theme] profile in theme.adopt(profile: profile) }
                    await session.start()
                }
                .task { await TipJarView.listenForTransactions() }
                #if DEBUG
                .task { TouchIndicator.installIfRequested() }
                #endif
                .task {
                    // Clock mode flips at 5:00 and 19:00 without the app restarting.
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        theme.refresh()
                    }
                }
                .overlay {
                    // The app-switcher snapshot is taken as the app goes inactive: hide everything
                    // while the journal lock is on, so an unlocked entry never shows there.
                    if lock.enabled && scenePhase != .active {
                        ZStack {
                            AppBackground()
                            Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(theme.palette.muted)
                        }
                        .environment(\.palette, theme.palette)
                        .ignoresSafeArea()
                    }
                }
                .onOpenURL { url in supabase.auth.handle(url) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { theme.refresh(); Task { await Reminders.shared.refresh() } }
                    if phase == .background { lock.lock() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    theme.refresh()
                }
        }
    }
}
