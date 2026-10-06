import SwiftUI

enum EnergyModule {
    static let module = DashboardModule(
        id: "energy",
        title: "Energy",
        subtitle: "Calories burned vs eaten today",
        icon: "flame",
        tint: Theme.Tint.energy,
        size: .wide,
        card: { EnergyCard() },
        detail: { EnergyDetail() }
    )
}

struct EnergyCard: View {
    @Environment(ProfileStore.self) private var profile
    @Environment(EntryStore.self) private var store
    @Environment(HealthStore.self) private var health

    var body: some View {
        if let estimator = profile.estimator(using: store) {
            let today = estimator.day(.now, entries: store.entries, steps: health.steps?.today, measured: health.measuredEnergy(on: .now))
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(text: "\(Fmt.number(Int(today.burned))) kcal")
                        Text(today.isMeasured ? "burned so far · Apple Watch" : "burned so far · estimated")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Fmt.number(today.eaten)) eaten")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        BalanceText(balance: today.balance)
                    }
                }
                EnergyBar(day: today)
            }
        } else {
            EmptyModuleText(text: "Add sex, age and height in Settings to estimate calories burned.")
        }
    }
}

/// "620 kcal deficit" / "300 kcal surplus".
private struct BalanceText: View {
    let balance: Double

    var body: some View {
        Text("\(Fmt.number(Int(abs(balance)))) kcal \(balance < 0 ? "deficit" : "surplus")")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
    }
}

/// Stacked bar: resting, steps and training, with a legend.
private struct EnergyBar: View {
    let day: EnergyEstimator.DayEnergy

    private var segments: [(label: String, value: Double, color: Color)] {
        if day.isMeasured {
            return [
                ("Resting", day.resting, Color.white.opacity(0.28)),
                ("Active", day.active, Theme.Tint.workouts),
            ]
        }
        return [
            ("Resting", day.resting, Color.white.opacity(0.28)),
            ("Steps", day.steps, Theme.Tint.steps),
            ("Training", day.training, Theme.Tint.workouts),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(segments, id: \.label) { segment in
                        if segment.value > 0 {
                            Capsule()
                                .fill(segment.color)
                                .frame(width: max(geo.size.width * segment.value / max(day.burned, 1) - 2, 4))
                        }
                    }
                }
            }
            .frame(height: 6)

            HStack(spacing: 14) {
                ForEach(segments, id: \.label) { segment in
                    HStack(spacing: 5) {
                        Circle().fill(segment.color).frame(width: 6, height: 6)
                        Text("\(segment.label) \(Fmt.number(Int(segment.value)))")
                            .monospacedDigit()
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
        }
    }
}

struct EnergyDetail: View {
    @Environment(ProfileStore.self) private var profile
    @Environment(EntryStore.self) private var store
    @Environment(HealthStore.self) private var health

    var body: some View {
        if let estimator = profile.estimator(using: store) {
            let days = lastSevenDays(estimator)
            VStack(alignment: .leading, spacing: 20) {
                EnergyCard().card()

                SectionLabel(title: "Last 7 days")
                VStack(spacing: 0) {
                    ForEach(days.reversed()) { day in
                        HStack {
                            Text(Fmt.day(day.date)).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Fmt.number(day.eaten)) in · \(Fmt.number(Int(day.burned))) out")
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textPrimary)
                                BalanceText(balance: day.balance)
                            }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 10)
                    }
                }
                .card()

                Text("""
                Days with Apple Watch data use its measured resting and active energy. Other days are \
                estimates: resting \(Fmt.number(Int(estimator.bmr))) kcal/day (Mifflin–St Jeor, \(Fmt.kg(estimator.weightKg))), \
                training from activity METs, steps from Apple Health; logged runs and walks aren't \
                counted again as steps.
                """)
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
            }
        } else {
            IntegrationPlaceholder(
                icon: "person.crop.circle",
                title: "Set up your profile",
                message: "Add sex, age and height in Settings → Profile. Weight comes from your latest weigh-in.",
                tint: Theme.Tint.energy
            )
        }
    }

    private func lastSevenDays(_ estimator: EnergyEstimator) -> [EnergyEstimator.DayEnergy] {
        let calendar = Calendar.current
        let stepsByDay = Dictionary(
            (health.steps?.days ?? []).map { (calendar.startOfDay(for: $0.date), $0.count) },
            uniquingKeysWith: +
        )
        return (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: .now))
        }
        .map { day in
            estimator.day(day, entries: store.entries, steps: stepsByDay[day], measured: health.measuredEnergy(on: day))
        }
    }
}
