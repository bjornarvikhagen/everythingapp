import SwiftUI

@main
struct EverythingApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .appEnvironment(app)
                .environment(\.structuringService, OpenAIStructuringService.fromBundle() ?? MockStructuringService())
                .preferredColorScheme(.dark)
                .tint(Theme.glow)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var appModel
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
    }
}
