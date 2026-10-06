import SwiftUI

extension View {
    /// Injects sample data and an isolated layout store so previews don't touch real settings.
    func previewEnvironment() -> some View {
        self
            .environment(DashboardLayout(defaults: UserDefaults(suiteName: "previews") ?? .standard))
            .environment(EntryStore.sample())
            .environment(HealthStore())
            .environment(PortfolioStore(snapshot: .sample))
            .environment(MarketStore(preview: [
                MarketQuote(symbol: "^SP500-45", label: "S&P 500 IT", price: 7453.73, previousClose: 7400.24),
                MarketQuote(symbol: "^NDX", label: "Nasdaq 100", price: 31076.44, previousClose: 30807.93),
                MarketQuote(symbol: "BTC-USD", label: "BTC", price: 86274, previousClose: 85750),
                MarketQuote(symbol: "SOL-USD", label: "SOL", price: 120.35, previousClose: 120.75),
            ]))
            .environment(WeeklyReviewStore(preview: .init(
                weekStart: .now.addingTimeInterval(-7 * 86_400), weekEnd: .now,
                headline: "A strong pulling week",
                summary: "Three sessions, up from two, and seated rows climbed 4 kg.",
                highlights: ["3 sessions, up from 2", "Seated rows PR: 38 kg"],
                createdAt: .now
            )))
            .environment(ProfileStore(preview: .init(sex: .male, birthYear: 1996, heightCm: 182, weightKg: 82)))
            .environment(LunaStore(preview: .init(
                headline: "Rows are climbing",
                message: "Seated rows went up 4 kg since last week, and the portfolio is NOK 11 088 richer than this morning. Keep pulling.",
                createdAt: .now,
                entryCount: 0
            )))
            .preferredColorScheme(.dark)
            .tint(Theme.glow)
    }
}
