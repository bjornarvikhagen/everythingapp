import Foundation

/// What a module can draw on when it tells Luna about itself. Built by `AppModel`.
struct BriefingContext {
    var now: Date = .now
    let entries: [LogEntry]
    let training: TrainingStore
    let health: HealthStore
    let portfolio: PortfolioSnapshot?
    let estimator: EnergyEstimator?
    let goals: GoalsStore.Goals
    var plan: TrainingPlan? = nil
    /// Portfolio total at the user's previous visit (daily greeting only).
    var lastPortfolioTotal: Double?
    /// The week under review (weekly review only).
    var week = DateInterval(start: .now, duration: 0)

    var previousWeek: DateInterval {
        let start = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: week.start)!
        return DateInterval(start: start, end: week.start)
    }

    /// Health data, only once the user has connected Health.
    var steps: StepsSummary? { health.status == .connected ? health.steps : nil }
    var sleep: SleepSummary? { health.status == .connected ? health.sleep : nil }
}

/// A module's contribution to Luna: plain-text lines for the daily greeting and for the
/// weekly review. Luna only sees what modules put here, so a module owns what she knows
/// about it.
struct ModuleBriefing {
    var daily: (@MainActor (BriefingContext) -> [String])?
    var weekly: (@MainActor (BriefingContext) -> [String])?
}
