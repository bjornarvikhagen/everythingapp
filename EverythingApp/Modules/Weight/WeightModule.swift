import SwiftUI
import Charts

enum WeightModule {
    static let module = DashboardModule(
        id: "weight",
        title: "Weight",
        subtitle: "Latest weigh-in and weekly trend",
        icon: "scalemass",
        tint: Theme.Tint.weight,
        size: .small,
        card: { WeightCard() },
        detail: { WeightDetail() }
    )
}

struct WeightCard: View {
    @Environment(EntryStore.self) private var store

    var body: some View {
        let weights = store.weights
        VStack(alignment: .leading, spacing: 6) {
            if let latest = weights.first {
                BigValue(text: Fmt.kg(latest.kg), size: 26)
                if let comparison = store.weightComparison() {
                    let delta = comparison.latest.kg - comparison.reference.kg
                    DeltaLabel(value: delta, text: "\(Fmt.signedKg(delta)) \(Self.span(comparison.reference.date, to: comparison.latest.date))", lowerIsBetter: true)
                }
                Spacer(minLength: 8)
                Sparkline(values: weights.prefix(10).reversed().map(\.kg), tint: Theme.Tint.weight, filled: false)
                    .frame(height: 30)
            } else {
                EmptyModuleText(text: "Log a weigh-in to start your trend.")
            }
        }
    }
}

extension WeightCard {
    /// "· 7d" when the reference really is about a week back, otherwise "since yesterday",
    /// "since Sun 1 Feb" etc.
    static func span(_ reference: Date, to latest: Date) -> String {
        let days = latest.timeIntervalSince(reference) / 86_400
        if (6...8).contains(days.rounded()) { return "· 7d" }
        return Calendar.current.isDateInYesterday(reference) ? "since yesterday" : "since \(Fmt.day(reference))"
    }
}

struct WeightDetail: View {
    @Environment(EntryStore.self) private var store

    var body: some View {
        let weights = store.weights
        VStack(alignment: .leading, spacing: 20) {
            if let latest = weights.first {
                BigValue(text: Fmt.kg(latest.kg), size: 40)

                Chart(weights, id: \.entry.id) { point in
                    LineMark(x: .value("Date", point.entry.date), y: .value("kg", point.kg))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.Tint.weight)
                    PointMark(x: .value("Date", point.entry.date), y: .value("kg", point.kg))
                        .foregroundStyle(Theme.Tint.weight)
                        .symbolSize(18)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear)) {
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) {
                        AxisGridLine().foregroundStyle(.white.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.textTertiary)
                    }
                }
                .frame(height: 220)
                .card()
            }

            SectionLabel(title: "History")
            VStack(spacing: 0) {
                ForEach(weights.prefix(20), id: \.entry.id) { point in
                    HStack {
                        Text(Fmt.day(point.entry.date)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(Fmt.kg(point.kg)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.vertical, 10)
                    .editable(point.entry)
                }
            }
            .card()
        }
    }
}
