import SwiftUI

@main
struct EverythingApp: App {
    /// Unit tests run inside the app. Under them, don't start the real app: no network,
    /// database or Health access.
    private static let isHostingTests = ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("XCTest") }

    @State private var app: AppModel? = isHostingTests ? nil : AppModel()

    var body: some Scene {
        WindowGroup {
            if let app {
                root(app)
            } else {
                Color.clear
            }
        }
    }

    private func root(_ app: AppModel) -> some View {
        RootView()
            .appEnvironment(app)
            .environment(\.structuringService, StructuringServices.configured())
            .preferredColorScheme(.dark)
            .tint(Theme.glow)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.structuringService) private var service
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
                Task { await appModel.refresh() }
            }
        }
        .task { await appModel.entries.retitleSessionsLoggedInPieces(using: service) }
    }
}
