import SwiftUI

enum ModuleSize {
    /// A third of the width: a single stat. Three tiles share a row.
    case tile
    /// Half width; two small modules share a row.
    case small
    /// Full width.
    case wide

    var perRow: Int {
        switch self {
        case .tile: 3
        case .small: 2
        case .wide: 1
        }
    }
}

/// Dashboard sections, in default display order. Each module has a default section; users
/// can reorder sections and move modules between them in Settings.
enum DashboardSection: String, CaseIterable, Identifiable, Codable {
    case training, today, money, week

    var id: String { rawValue }

    var title: String {
        switch self {
        case .training: "Training"
        case .today: "Today"
        case .money: "Money"
        case .week: "Week"
        }
    }

    var icon: String {
        switch self {
        case .training: "figure.run"
        case .today: "sun.max"
        case .money: "chart.line.uptrend.xyaxis"
        case .week: "calendar"
        }
    }
}

/// A self-contained dashboard widget: a card for the home screen and a detail screen.
///
/// To add a module:
/// 1. Create a folder under `Modules/` with its views.
/// 2. Expose `static let module = DashboardModule(...)`.
/// 3. Add it to `ModuleRegistry.all`.
///
/// The dashboard wraps `card` in the shared `ModuleCard` chrome, so a module only renders
/// its own content. `briefing` lets a module tell Luna about itself.
struct DashboardModule: Identifiable {
    let id: String
    let title: String
    /// One-liner shown in Settings.
    let subtitle: String
    let icon: String
    let tint: Color
    let size: ModuleSize
    let section: DashboardSection
    let enabledByDefault: Bool
    /// What Luna learns about this module (daily greeting and weekly review).
    let briefing: ModuleBriefing

    private let makeCard: () -> AnyView
    private let makeDetail: () -> AnyView

    init<Card: View, Detail: View>(
        id: String,
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        size: ModuleSize,
        section: DashboardSection,
        enabledByDefault: Bool = true,
        briefing: ModuleBriefing = ModuleBriefing(),
        @ViewBuilder card: @escaping () -> Card,
        @ViewBuilder detail: @escaping () -> Detail
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
        self.size = size
        self.section = section
        self.enabledByDefault = enabledByDefault
        self.briefing = briefing
        self.makeCard = { AnyView(card()) }
        self.makeDetail = { AnyView(detail()) }
    }

    func card() -> AnyView { makeCard() }
    func detail() -> AnyView { makeDetail() }
}
