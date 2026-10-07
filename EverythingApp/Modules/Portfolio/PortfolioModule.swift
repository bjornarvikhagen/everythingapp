import SwiftUI

enum PortfolioModule {
    static let module = DashboardModule(
        id: "portfolio",
        title: "Portfolio",
        subtitle: "Total value and today's change",
        icon: "chart.line.uptrend.xyaxis",
        tint: Theme.Tint.portfolio,
        size: .wide,
        section: .money,
        briefing: PortfolioBriefing.module,
        card: { PortfolioCard() },
        detail: { PortfolioDetail() }
    )
}

struct PortfolioCard: View {
    @Environment(PortfolioStore.self) private var portfolio

    var body: some View {
        if let snapshot = portfolio.snapshot {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    BigValue(text: Fmt.currency(snapshot.total, code: snapshot.currency))
                    DeltaLabel(
                        value: snapshot.dayChange,
                        text: "\(Fmt.signedCurrency(snapshot.dayChange, code: snapshot.currency)) (\(Fmt.signedPercent(snapshot.dayChangeFraction)))"
                    )
                    PortfolioFreshness(snapshot: snapshot, status: portfolio.status)
                }
                Spacer(minLength: 0)
                Sparkline(values: sparkValues(snapshot), tint: Theme.Tint.portfolio)
                    .frame(width: 130, height: 60)
            }
        } else {
            PortfolioStatusText(status: portfolio.status)
        }
    }

    /// Today's curve when there is one, otherwise the last month.
    private func sparkValues(_ snapshot: PortfolioSnapshot) -> [Double] {
        let today = snapshot.intraday.map(\.value)
        return today.count > 2 ? today : snapshot.daily.suffix(30).map(\.value)
    }
}

/// "Estimated 12:43", "Updated yesterday", with "· offline" if the last refresh failed.
private struct PortfolioFreshness: View {
    let snapshot: PortfolioSnapshot
    let status: PortfolioStore.Status

    var body: some View {
        let when = Calendar.current.isDateInToday(snapshot.asOf) ? Fmt.time(snapshot.asOf) : Fmt.day(snapshot.asOf)
        let prefix = snapshot.isEstimated ? "Estimated" : "Updated"
        let suffix = if case .failed = status { " · offline" } else { "" }
        Text("\(prefix) \(when)\(suffix)")
            .font(.caption)
            .foregroundStyle(Theme.textTertiary)
    }
}

private struct PortfolioStatusText: View {
    let status: PortfolioStore.Status

    var body: some View {
        HStack(spacing: 8) {
            if status == .loading || status == .idle {
                ProgressView().controlSize(.small)
            }
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
    }

    private var message: String {
        switch status {
        case .notConfigured: "Add your pfmanager login to Config/Secrets.xcconfig."
        case .idle, .loading: "Loading portfolio…"
        case .failed(let reason): reason
        }
    }
}

struct PortfolioDetail: View {
    enum Range: String, CaseIterable, Identifiable {
        case day = "1D", week = "1W", month = "1M", year = "1Y", all = "All"
        var id: String { rawValue }
    }

    @Environment(PortfolioStore.self) private var portfolio
    @State private var range: Range = .day

    var body: some View {
        Group {
            if let snapshot = portfolio.snapshot {
                content(snapshot)
            } else {
                PortfolioStatusText(status: portfolio.status)
                    .card()
            }
        }
        .task { await portfolio.refresh() }
    }

    private func content(_ snapshot: PortfolioSnapshot) -> some View {
        let points = points(for: range, in: snapshot)
        let change = (points.last?.value ?? 0) - (points.first?.value ?? 0)
        let currency = snapshot.currency

        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                BigValue(text: Fmt.currency(snapshot.total, code: currency), size: 40)
                DeltaLabel(value: change, text: "\(Fmt.signedCurrency(change, code: currency)) · \(range.rawValue)")
                PortfolioFreshness(snapshot: snapshot, status: portfolio.status)
            }

            Sparkline(values: points.map(\.value), tint: Theme.Tint.portfolio)
                .frame(height: 200)
                .animation(.easeInOut, value: range)

            Picker("Range", selection: $range) {
                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            VStack(spacing: 12) {
                breakdownRow("Funds", snapshot.fund, of: snapshot)
                breakdownRow("Crypto", snapshot.crypto, of: snapshot)
                breakdownRow("Cash", snapshot.cash, of: snapshot)
                if let invested = snapshot.invested, let gain = snapshot.totalReturn {
                    Divider().overlay(Theme.hairline)
                    row("Invested", Fmt.currency(invested, code: currency))
                    HStack {
                        Text("Return").foregroundStyle(Theme.textSecondary)
                        Spacer()
                        DeltaLabel(
                            value: gain,
                            text: "\(Fmt.signedCurrency(gain, code: currency)) (\(Fmt.signedPercent(invested > 0 ? gain / invested : 0)))"
                        )
                    }
                    .font(.subheadline)
                }
            }
            .card()

            SectionLabel(title: "Holdings")
            VStack(spacing: 0) {
                ForEach(snapshot.holdings) { holding in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(holding.name)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text([holding.kind.capitalized, holding.account].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.currency(holding.value, code: currency))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                            if let dayChange = holding.dayChange {
                                DeltaLabel(value: dayChange, text: Fmt.signedPercent(dayChange))
                            }
                        }
                    }
                    .padding(.vertical, 12)
                    if holding.id != snapshot.holdings.last?.id {
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
            .card()

            if let source = portfolio.sourceName {
                Text("From \(source)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func points(for range: Range, in snapshot: PortfolioSnapshot) -> [PortfolioSnapshot.Point] {
        let days: Double
        switch range {
        case .day: return snapshot.intraday.count > 1 ? snapshot.intraday : Array(snapshot.daily.suffix(2))
        case .week: days = 7
        case .month: days = 30
        case .year: days = 365
        case .all: return snapshot.daily
        }
        let cutoff = Date.now.addingTimeInterval(-days * 86_400)
        return snapshot.daily.filter { $0.date >= cutoff }
    }

    private func breakdownRow(_ label: String, _ value: Double, of snapshot: PortfolioSnapshot) -> some View {
        let share = snapshot.total > 0 ? value / snapshot.total : 0
        return row(label, "\(Fmt.currency(value, code: snapshot.currency))  ·  \(share.formatted(.percent.precision(.fractionLength(0))))")
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(Theme.textPrimary)
        }
        .font(.subheadline)
    }
}
