import Foundation

enum PortfolioBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        guard let p = c.portfolio else { return ["PORTFOLIO: not available."] }
        let money = { (v: Double) in Fmt.currency(v, code: p.currency) }
        let signed = { (v: Double) in Fmt.signedCurrency(v, code: p.currency) }
        var lines = ["PORTFOLIO (\(p.currency))"]
        lines.append("- Total: \(money(p.total))\(p.isEstimated ? " (intraday estimate)" : "") as of \(LocalDateTime.describe(p.asOf))")
        lines.append("- Today: \(signed(p.dayChange)) (\(Fmt.signedPercent(p.dayChangeFraction)))")
        if let last = c.lastPortfolioTotal, last > 0 {
            lines.append("- Since last visit: \(signed(p.total - last)) (\(Fmt.signedPercent(p.total / last - 1)))")
        }
        if let month = p.daily.first(where: { $0.date >= c.now.addingTimeInterval(-30 * 86_400) }), month.value > 0 {
            lines.append("- Last 30 days: \(signed(p.total - month.value)) (\(Fmt.signedPercent(p.total / month.value - 1)))")
        }
        if let invested = p.invested, let gain = p.totalReturn, invested > 0 {
            lines.append("- All-time return: \(signed(gain)) (\(Fmt.signedPercent(gain / invested))) on \(money(invested)) invested")
        }
        let movers = p.holdings.compactMap { h in h.dayChange.map { (h.name, $0) } }.sorted { $0.1 > $1.1 }
        if let best = movers.first, let worst = movers.last, movers.count > 1 {
            lines.append("- Best today: \(best.0) \(Fmt.signedPercent(best.1)); worst: \(worst.0) \(Fmt.signedPercent(worst.1))")
        }
        return lines
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        guard let p = c.portfolio else { return ["PORTFOLIO: not available."] }
        let points = p.daily.filter { $0.date >= c.week.start && $0.date <= c.week.end }
        guard let first = points.first, let last = points.last, first.value > 0 else { return ["PORTFOLIO: no data for this week."] }
        let change = last.value - first.value
        return [
            "PORTFOLIO (\(p.currency))",
            "- \(Fmt.currency(first.value, code: p.currency)) → \(Fmt.currency(last.value, code: p.currency)): \(Fmt.signedCurrency(change, code: p.currency)) (\(Fmt.signedPercent(change / first.value)))",
        ]
    }
}
