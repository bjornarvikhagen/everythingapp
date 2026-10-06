import Foundation

/// Every module the app knows about. The order here is the default dashboard order;
/// users can reorder and hide modules from Settings (see `DashboardLayout`).
enum ModuleRegistry {
    static let all: [DashboardModule] = [
        PortfolioModule.module,
        RunningModule.module,
        WeeklyReviewModule.module,
        WeightModule.module,
        WorkoutsModule.module,
        NutritionModule.module,
        EnergyModule.module,
        StepsModule.module,
        SleepModule.module,
        RecentLogModule.module,
    ]

    static func module(id: String) -> DashboardModule? {
        all.first { $0.id == id }
    }
}
