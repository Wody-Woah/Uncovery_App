import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { AppBackground() }
            case .signedOut:
                LoginView()
            case .signedIn:
                SignedInView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.state)
    }
}

/// New accounts see onboarding once (user_flags.has_seen_onboarding), then the tabs.
struct SignedInView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.palette) private var palette
    @State private var needsOnboarding: Bool?

    var body: some View {
        Group {
            switch needsOnboarding {
            case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background { AppBackground() }
            case true?: OnboardingView { withAnimation { needsOnboarding = false } }
            case false?: MainTabView()
            }
        }
        .task(id: session.user?.id) {
            guard let uid = session.user?.id.uuidString.lowercased() else { return }
            #if DEBUG
            // Screenshots from the command line without finishing onboarding: -skipOnboarding.
            if ProcessInfo.processInfo.arguments.contains("-skipOnboarding") { needsOnboarding = false; return }
            // Showcase recordings: walk through onboarding again on an account that has seen it.
            if ProcessInfo.processInfo.arguments.contains("-showOnboarding") { needsOnboarding = true; return }
            #endif
            let flags = await UserFlags.get(uid)
            needsOnboarding = !(flags?.has_seen_onboarding ?? false)
        }
    }
}

enum AppTab: Hashable { case today, journey, groups, journal, more }

/// Five tabs: Today / Journey / Groups / Journal / More. The system tab bar is Liquid Glass on iOS 26.
struct MainTabView: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .today

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: theme.isDark ? "moon.stars.fill" : "sun.max.fill", value: .today) {
                TodayView()
            }
            Tab("Journey", systemImage: "chart.line.uptrend.xyaxis", value: .journey) {
                JourneyView()
            }
            Tab("Groups", systemImage: "person.2.fill", value: .groups) {
                GroupsView()
            }
            .badge(session.unreadTotal)
            Tab("Journal", systemImage: "book.closed.fill", value: .journal) {
                JournalView()
            }
            Tab("More", systemImage: "ellipsis.circle.fill", value: .more) {
                MoreView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .task {
            #if DEBUG
            // Screenshots from the command line: launch with -startTab groups|more|journey|journal.
            switch UserDefaults.standard.string(forKey: "startTab") {
            case "groups": tab = .groups
            case "more": tab = .more
            case "journey": tab = .journey
            case "journal": tab = .journal
            default: break
            }
            #endif
            await session.refreshUnread()
            await Push.shared.registerIfAllowed()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.refreshUnread() } }
        }
        // A tapped message notification opens Groups (GroupsView pushes the chat).
        .onChange(of: Push.shared.openGroupId, initial: true) { _, id in
            if id != nil { tab = .groups }
        }
    }
}

struct ComingSoonView: View {
    let title: String
    let icon: String
    let detail: String
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: icon, description: Text(detail))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AppBackground() }
                .navigationTitle(title)
        }
    }
}
