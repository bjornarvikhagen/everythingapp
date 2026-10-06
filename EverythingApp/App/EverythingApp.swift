import SwiftUI

@main
struct EverythingApp: App {
    @State private var layout = DashboardLayout()
    @State private var store = EntryStore.persistent()
    @State private var health = HealthStore()
    @State private var portfolio = PortfolioStore()
    @State private var luna = LunaStore()
    @State private var profile = ProfileStore()
    @State private var market = MarketStore()
    @State private var reviews = WeeklyReviewStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(layout)
                .environment(store)
                .environment(health)
                .environment(portfolio)
                .environment(luna)
                .environment(profile)
                .environment(market)
                .environment(reviews)
                .environment(\.structuringService, OpenAIStructuringService.fromBundle() ?? MockStructuringService())
                .preferredColorScheme(.dark)
                .tint(Theme.glow)
        }
    }
}

struct RootView: View {
    @Environment(HealthStore.self) private var health
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(EntryStore.self) private var store
    @Environment(LunaStore.self) private var luna
    @Environment(ProfileStore.self) private var profile
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true

    var body: some View {
        #if DEBUG
        if TurntableExporter.isRequested {
            TurntableExporter().frame(width: 280, height: 112)
        } else {
            app
        }
        #else
        app
        #endif
    }

    private var app: some View {
        ZStack {
            DashboardView()
            if showSplash {
                SplashView {
                    withAnimation(.easeOut(duration: 0.35)) { showSplash = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                store.reload()  // picks up entries saved by Siri / Shortcuts or iCloud
                Task {
                    async let healthRefresh: Void = health.refresh()
                    async let portfolioRefresh: Void = portfolio.refresh()
                    _ = await (healthRefresh, portfolioRefresh)
                    // Luna writes from fresh data, so she goes after the refreshes.
                    await luna.refresh(entries: store, portfolio: portfolio, health: health, profile: profile)
                }
            }
        }
    }
}
