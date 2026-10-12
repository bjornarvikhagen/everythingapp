import SwiftUI

/// Owns every store, wires them together and coordinates refreshing. Adding a store means
/// adding it here and to `appEnvironment(_:)`; views then read it with `@Environment`.
@Observable
final class AppModel {
    let layout: DashboardLayout
    let entries: EntryStore
    let training: TrainingStore
    let health: HealthStore
    let portfolio: PortfolioStore
    let market: MarketStore
    let profile: ProfileStore
    let goals: GoalsStore
    let luna: LunaStore
    let reviews: WeeklyReviewStore
    let plan: TrainingPlanStore

    /// While a full refresh runs, entry reloads don't trigger their own Luna refresh.
    @ObservationIgnored private var isRefreshing = false

    init(
        layout: DashboardLayout = DashboardLayout(),
        entries: EntryStore = .persistent(),
        health: HealthStore = HealthStore(),
        portfolio: PortfolioStore = PortfolioStore(),
        market: MarketStore = MarketStore(),
        profile: ProfileStore = ProfileStore(),
        goals: GoalsStore = GoalsStore(),
        luna: LunaStore = LunaStore(),
        reviews: WeeklyReviewStore = WeeklyReviewStore(),
        plan: TrainingPlanStore = TrainingPlanStore()
    ) {
        self.layout = layout
        self.entries = entries
        self.training = TrainingStore()
        self.health = health
        self.portfolio = portfolio
        self.market = market
        self.profile = profile
        self.goals = goals
        self.luna = luna
        self.reviews = reviews
        self.plan = plan

        rebuildTraining()
        health.oldestEntry = entries.entries.last?.date
        entries.onChange = { [weak self] in self?.entriesChanged() }
        health.onChange = { [weak self] in self?.rebuildTraining() }
    }

    /// What modules can draw on when they brief Luna.
    func briefingContext() -> BriefingContext {
        BriefingContext(
            entries: entries.entries,
            training: training,
            health: health,
            portfolio: portfolio.snapshot,
            estimator: profile.estimator(using: entries),
            goals: goals.goals,
            plan: plan.plan
        )
    }

    /// On launch, on returning to the app, and on pull-to-refresh: re-read the log (Siri
    /// and iCloud write to it behind our back), refresh every data source, then let Luna
    /// write from the fresh data.
    func refresh(forceLuna: Bool = false) async {
        isRefreshing = true
        defer { isRefreshing = false }
        entries.reload()
        health.oldestEntry = entries.entries.last?.date
        async let healthRefresh: Void = health.refresh()
        async let portfolioRefresh: Void = portfolio.refresh()
        async let marketRefresh: Void = market.refresh()
        _ = await (healthRefresh, portfolioRefresh, marketRefresh)
        await refreshLuna(force: forceLuna)
    }

    func refreshLuna(force: Bool = false) async {
        await luna.refresh(context: briefingContext(), force: force)
    }

    func refreshWeeklyReview(force: Bool = false) async {
        await reviews.refreshIfNeeded(context: briefingContext(), force: force)
    }

    /// Luna writes a plan for `goal`. Returns false if it failed (see `plan.errorMessage`).
    func buildPlan(goal: TrainingPlan.Goal) async -> Bool {
        let built = await plan.build(goal: goal, context: briefingContext())
        if built { await refreshLuna(force: true) }
        return built
    }

    func adjustPlan(request: String = "") async -> Bool {
        await plan.adjust(context: briefingContext(), request: request)
    }

    private func rebuildTraining() {
        training.rebuild(entries: entries.entries, healthRuns: health.runs)
    }

    /// Something was logged, edited or deleted.
    private func entriesChanged() {
        rebuildTraining()
        // Back-dated before the Health history: reach further back for its steps.
        health.oldestEntry = entries.entries.last?.date
        if health.isHistoryShort, !isRefreshing {
            Task { await health.refresh() }
        }
        Task { await adjustPlanIfOvershot() }
        guard !isRefreshing else { return }
        Task { await refreshLuna() }
    }

    /// Ran well past the plan (a much longer run, or a sizeable extra one): Luna reworks
    /// the coming weeks around it. Only runs after the last rewrite count, so each run
    /// triggers this at most once.
    private func adjustPlanIfOvershot() async {
        guard let current = plan.plan, !current.isFinished, !plan.isWriting,
              let overshoot = current.overshoot(runs: training.runs.runs) else { return }
        let what = overshoot.planned.map { "\(Fmt.km(overshoot.ran)) where \(Fmt.km($0)) was planned" }
            ?? "an extra \(Fmt.km(overshoot.ran)) that wasn't in the plan"
        _ = await adjustPlan(request: "I just ran \(what). Rework the plan from here so it builds on what I'm actually doing.")
    }
}

extension View {
    /// Puts the app model and each of its stores into the environment.
    func appEnvironment(_ app: AppModel) -> some View {
        self
            .environment(app)
            .environment(app.layout)
            .environment(app.entries)
            .environment(app.training)
            .environment(app.health)
            .environment(app.portfolio)
            .environment(app.market)
            .environment(app.profile)
            .environment(app.goals)
            .environment(app.luna)
            .environment(app.reviews)
            .environment(app.plan)
    }
}
