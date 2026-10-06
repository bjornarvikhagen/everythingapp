import SwiftUI

enum ModuleSize {
    /// Half width; two small modules share a row.
    case small
    /// Full width.
    case wide
}

/// A self-contained dashboard widget: a card for the home screen and a detail screen.
///
/// To add a module:
/// 1. Create a folder under `Modules/` with its views.
/// 2. Expose `static let module = DashboardModule(...)`.
/// 3. Add it to `ModuleRegistry.all`.
///
/// The dashboard wraps `card` in the shared `ModuleCard` chrome (icon, title, chevron),
/// so a module only renders its own content.
struct DashboardModule: Identifiable {
    let id: String
    let title: String
    /// One-liner shown in Settings.
    let subtitle: String
    let icon: String
    let tint: Color
    let size: ModuleSize
    let enabledByDefault: Bool

    private let makeCard: () -> AnyView
    private let makeDetail: () -> AnyView

    init<Card: View, Detail: View>(
        id: String,
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        size: ModuleSize,
        enabledByDefault: Bool = true,
        @ViewBuilder card: @escaping () -> Card,
        @ViewBuilder detail: @escaping () -> Detail
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
        self.size = size
        self.enabledByDefault = enabledByDefault
        self.makeCard = { AnyView(card()) }
        self.makeDetail = { AnyView(detail()) }
    }

    func card() -> AnyView { makeCard() }
    func detail() -> AnyView { makeDetail() }
}
