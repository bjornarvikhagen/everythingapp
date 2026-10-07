import Foundation

/// Every module the app knows about. The order here is the default order within each
/// section; users can reorder, hide and move modules between sections in Settings
/// (see `DashboardLayout`).
enum ModuleRegistry {
    static let all: [DashboardModule] = [
        // Training
        RunningModule.module,
        PlanModule.module,
        WorkoutsModule.module,
        ConsistencyModule.module,
        // Today
        EnergyModule.module,
        StepsModule.module,
        WeightModule.module,
        SleepModule.module,
        RecentLogModule.module,
        // Money
        PortfolioModule.module,
        // Week
        WeeklyReviewModule.module,
    ]

    static func module(id: String) -> DashboardModule? {
        all.first { $0.id == id }
    }
}
