import SwiftUI

struct DashboardView: View {
    @Environment(DashboardLayout.self) private var layout
    @Environment(HealthStore.self) private var health
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(EntryStore.self) private var store
    @Environment(LunaStore.self) private var luna
    @Environment(ProfileStore.self) private var profile
    @Environment(MarketStore.self) private var market
    @State private var showCapture = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    DashboardHeader { showSettings = true }

                    let sections = layout.visibleSections
                    if sections.isEmpty {
                        IntegrationPlaceholder(
                            icon: "square.grid.2x2",
                            title: "Your dashboard is empty",
                            message: "Turn modules on in Settings to choose what shows here."
                        )
                    }
                    ForEach(sections, id: \.section) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.section.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.leading, 4)
                            ModuleGrid(modules: group.modules)
                        }
                    }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, 24)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: layout.visibleSections.flatMap { $0.modules.map(\.id) })
            }
            .scrollIndicators(.hidden)
            .refreshable {
                async let healthRefresh: Void = health.refresh()
                async let portfolioRefresh: Void = portfolio.refresh()
                async let marketRefresh: Void = market.refresh()
                _ = await (healthRefresh, portfolioRefresh, marketRefresh)
                await luna.refresh(entries: store, portfolio: portfolio, health: health, profile: profile, force: true)
            }
            // Something was logged or deleted: let Luna react to it.
            .onChange(of: store.entries.count) {
                Task { await luna.refresh(entries: store, portfolio: portfolio, health: health, profile: profile) }
            }
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) {
                CaptureBar { showCapture = true }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DashboardRoute.self) { route in
                switch route {
                case .briefing: BriefingView()
                case .exercise(let key): ExerciseProgressView(key: key)
                }
            }
            .navigationDestination(for: String.self) { id in
                if let module = ModuleRegistry.module(id: id) {
                    ModuleDetailView(module: module)
                }
            }
            .sheet(isPresented: $showCapture) {
                CaptureView()
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}

private struct DashboardHeader: View {
    @Environment(LunaStore.self) private var luna
    @State private var showShowroom = false
    var onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Edge to edge: bleeds out of the dashboard's side padding.
            TickerTape()
                .padding(.horizontal, -Theme.gutter)

            // Car centred on the screen; settings pinned to the right without shifting it.
            ZStack {
                // A pre-rendered turntable clip of the 3D car; tap for the live 3D viewer.
                // No drag here, so it never fights the dashboard's scrolling.
                CarTurntableView()
                    .frame(width: 280, height: 112)
                    .contentShape(.rect)
                    .onTapGesture { showShowroom = true }
                    .accessibilityLabel("The Everything App")
                    .accessibilityHint("Opens the 3D car")
                    .accessibilityAddTraits(.isButton)
                HStack {
                    Spacer()
                    Button(action: onSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                            .background(Theme.surface, in: Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Settings")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textTertiary)
                // Luna's headline replaces the stock greeting once she has written one.
                Text(luna.greeting?.headline ?? greeting)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                // A two-line preview; the full message and the FT headlines live on the Briefing screen.
                if luna.greeting != nil {
                    NavigationLink(value: DashboardRoute.briefing) {
                        LunaLine(message: luna.greeting?.message, isThinking: luna.isThinking)
                    }
                    .buttonStyle(PressableStyle())
                } else {
                    LunaLine(message: nil, isThinking: luna.isThinking)
                }
            }
        }
        .padding(.top, 8)
        .animation(.easeInOut(duration: 0.6), value: luna.greeting)
        .fullScreenCover(isPresented: $showShowroom) {
            CarShowroomView()
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}

/// One-line preview of Luna's message under the title; the full text is in the Briefing.
/// The sparkle pulses while she writes a new one.
enum DashboardRoute: Hashable {
    case briefing
    /// Progress for one exercise, by `ExerciseHistory.key`.
    case exercise(String)
}

private struct LunaLine: View {
    let message: String?
    let isThinking: Bool

    var body: some View {
        if message != nil || isThinking {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "sparkle")
                    .font(.caption)
                    .foregroundStyle(Theme.glow)
                    .symbolEffect(.pulse, isActive: isThinking)
                VStack(alignment: .leading, spacing: 6) {
                    Text(message.map(Fmt.keepingNumbersTogether) ?? "Luna is catching up on the day…")
                        .font(.subheadline)
                        .foregroundStyle(message == nil ? Theme.textTertiary : Theme.textSecondary)
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)
                        .contentTransition(.opacity)
                    if message != nil {
                        HStack(spacing: 3) {
                            Text("Today's briefing")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.glow)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .transition(.opacity)
        }
    }
}

/// The always-available "log anything" entry point, floating above the dashboard.
private struct CaptureBar: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.glow)
                Text("Log a workout, meal, weight…")
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .padding(.horizontal, 20)
            .frame(height: 54)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 20)
        .padding(.bottom, 6)
        // Fade the dashboard out underneath the bar instead of letting it show through.
        .background(
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                .ignoresSafeArea()
        )
    }
}

#Preview {
    DashboardView()
        .previewEnvironment()
}
