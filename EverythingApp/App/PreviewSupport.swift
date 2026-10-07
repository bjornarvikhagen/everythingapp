import SwiftUI

extension AppModel {
    /// Sample data and isolated settings, so previews don't touch real data or the network.
    static var preview: AppModel {
        AppModel(
            layout: DashboardLayout(defaults: UserDefaults(suiteName: "previews") ?? .standard),
            entries: .sample(),
            portfolio: PortfolioStore(snapshot: .sample),
            market: MarketStore(preview: [
                MarketQuote(symbol: "^SP500-45", label: "S&P 500 IT", price: 7453.73, previousClose: 7400.24),
                MarketQuote(symbol: "^NDX", label: "Nasdaq 100", price: 31076.44, previousClose: 30807.93),
                MarketQuote(symbol: "BTC-USD", label: "BTC", price: 86274, previousClose: 85750),
                MarketQuote(symbol: "SOL-USD", label: "SOL", price: 120.35, previousClose: 120.75),
            ]),
            profile: ProfileStore(preview: .init(sex: .male, birthYear: 1996, heightCm: 182, weightKg: 82)),
            goals: GoalsStore(preview: .init()),
            luna: LunaStore(preview: .init(
                headline: "Rows are climbing",
                message: "Seated rows went up 4 kg since last week, and the portfolio is NOK 11 088 richer than this morning. Keep pulling.",
                createdAt: .now,
                entryCount: 0
            )),
            reviews: WeeklyReviewStore(preview: .init(
                weekStart: .now.addingTimeInterval(-7 * 86_400), weekEnd: .now,
                headline: "A strong pulling week",
                summary: "Three sessions, up from two, and seated rows climbed 4 kg.",
                highlights: ["3 sessions, up from 2", "Seated rows PR: 38 kg"],
                createdAt: .now
            )),
            plan: TrainingPlanStore(preview: nil)
        )
    }
}

extension View {
    func previewEnvironment() -> some View {
        appEnvironment(.preview)
            .preferredColorScheme(.dark)
            .tint(Theme.glow)
    }
}
