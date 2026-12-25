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
                    .background(palette.ground)
            case .signedOut:
                LoginView()
            case .signedIn:
                MainTabView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.state)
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
                ComingSoonView(title: "Journey", icon: "chart.line.uptrend.xyaxis",
                               detail: "Clean time, streaks, badges and the calendar arrive in phase 3.")
            }
            Tab("Groups", systemImage: "person.2.fill", value: .groups) {
                GroupsView()
            }
            .badge(session.unreadTotal)
            Tab("Journal", systemImage: "book.closed.fill", value: .journal) {
                ComingSoonView(title: "Journal", icon: "book.closed.fill",
                               detail: "Your notes and reflections arrive in phase 3.")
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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.refreshUnread() } }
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
                .background(palette.ground)
                .navigationTitle(title)
        }
    }
}
