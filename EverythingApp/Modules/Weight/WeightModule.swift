import SwiftUI
import Charts

enum WeightModule {
    static let module = DashboardModule(
        id: "weight",
        title: "Weight",
        subtitle: "Latest weigh-in and weekly trend",
        icon: "scalemass",
        tint: Theme.Tint.weight,
        size: .tile,
        section: .today,
        briefing: WeightBriefing.module,
        card: { WeightCard() },
        detail: { WeightDetail() }
    )
}

struct WeightCard: View {
    @Environment(EntryStore.self) private var store

    var body: some View {
        if let latest = store.weights.first {
            StatTile(value: Fmt.kg(latest.kg)) {
                if let comparison = store.weightComparison() {
                    let delta = comparison.latest.kg - comparison.reference.kg
                    DeltaLabel(value: delta, text: "\(Fmt.signedKg(delta)) \(Self.span(comparison.reference.date, to: comparison.latest.date))", lowerIsBetter: true)
                        .font(.caption2)
                } else {
                    Text(Fmt.day(latest.entry.date)).foregroundStyle(Theme.textTertiary)
                }
            }
        } else {
            StatTile(value: "–") {
                Text("No weigh-ins").foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

extension WeightCard {
    /// The real gap to the weigh-in compared against: "· 1d", "· 7d", "· 248d". Sparse
    /// weigh-ins mean it isn't always a week.
    fileprivate static func span(_ reference: Date, to latest: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: reference), to: Calendar.current.startOfDay(for: latest)).day ?? 0
        return "· \(max(days, 1))d"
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
                .gridYAxis()
                .frame(height: 220)
                .card()
            }

            if !weights.isEmpty {
                SectionLabel(title: "History")
                VStack(spacing: 0) {
                    ForEach(weights.prefix(20), id: \.entry.id) { point in
                        StatRow(label: Fmt.day(point.entry.date), value: Fmt.kg(point.kg))
                            .padding(.vertical, 10)
                            .editable(point.entry)
                    }
                }
                .card()
            }
        }
    }
}
