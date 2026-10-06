import SwiftUI

enum EnergyModule {
    static let module = DashboardModule(
        id: "energy",
        title: "Energy & food",
        subtitle: "Calories in and out, and today's macros",
        icon: "flame",
        tint: Theme.Tint.energy,
        size: .wide,
        section: .today,
        card: { EnergyCard() },
        detail: { EnergyDetail() }
    )
}

/// Daily targets. Will move into Settings once goals are configurable.
struct NutritionGoals {
    var kcal = 2_400
    var proteinG = 160.0
    var carbsG = 260.0
    var fatG = 80.0

    static let `default` = NutritionGoals()
}

private struct DayTotals {
    var kcal = 0
    var protein = 0.0
    var carbs = 0.0
    var fat = 0.0

    init(meals: [Meal]) {
        for meal in meals {
            kcal += meal.kcal
            protein += meal.proteinG
            carbs += meal.carbsG
            fat += meal.fatG
        }
    }
}

struct EnergyCard: View {
    @Environment(ProfileStore.self) private var profile
    @Environment(EntryStore.self) private var store
    @Environment(HealthStore.self) private var health

    var body: some View {
        let totals = DayTotals(meals: store.meals(on: .now).map(\.meal))
        VStack(alignment: .leading, spacing: 12) {
            if let estimator = profile.estimator(using: store) {
                let today = estimator.day(.now, entries: store.entries, steps: health.steps?.today, measured: health.measuredEnergy(on: .now))
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(text: "\(Fmt.number(Int(today.burned))) kcal", size: 26)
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
            } else {
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    BigValue(text: "\(Fmt.number(totals.kcal)) kcal", size: 26)
                    Text("eaten of \(Fmt.number(NutritionGoals.default.kcal))")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
                Text("Add your profile in Settings to see calories burned.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            MacroStrip(totals: totals)
        }
    }
}

/// Protein, carbs and fat side by side, each with a thin bar towards today's goal.
private struct MacroStrip: View {
    let totals: DayTotals
    private let goals = NutritionGoals.default

    var body: some View {
        HStack(spacing: 14) {
            column("Protein", totals.protein, goals.proteinG)
            column("Carbs", totals.carbs, goals.carbsG)
            column("Fat", totals.fat, goals.fatG)
        }
    }

    private func column(_ label: String, _ value: Double, _ goal: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
                Text("\(Int(value))/\(Int(goal)) g").monospacedDigit().foregroundStyle(Theme.textTertiary)
            }
            .font(.caption2)
            .lineLimit(1)
            ProgressBar(progress: value / goal, tint: Theme.Tint.nutrition, height: 3)
        }
        .frame(maxWidth: .infinity)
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
        VStack(alignment: .leading, spacing: 20) {
            EnergyCard().card()

            if let estimator = profile.estimator(using: store) {
                SectionLabel(title: "Last 7 days")
                VStack(spacing: 0) {
                    ForEach(lastSevenDays(estimator).reversed()) { day in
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
            }

            TodaysFood()

            if let estimator = profile.estimator(using: store) {
                Text("""
                Days with Apple Watch data use its measured resting and active energy. Other days are \
                estimates: resting \(Fmt.number(Int(estimator.bmr))) kcal/day (Mifflin–St Jeor, \(Fmt.kg(estimator.weightKg))), \
                training from activity METs, steps from Apple Health; logged runs and walks aren't \
                counted again as steps.
                """)
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
            }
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

/// Today's meals, each editable, with what's left of the calorie goal.
private struct TodaysFood: View {
    @Environment(EntryStore.self) private var store
    private let goals = NutritionGoals.default

    var body: some View {
        let meals = store.meals(on: .now)
        let totals = DayTotals(meals: meals.map(\.meal))

        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Food today · \(Fmt.number(max(goals.kcal - totals.kcal, 0))) kcal left of \(Fmt.number(goals.kcal))")
            if meals.isEmpty {
                IntegrationPlaceholder(
                    icon: "fork.knife",
                    title: "Nothing logged today",
                    message: "Try \"had 2 eggs and a coffee for breakfast\", or snap your plate.",
                    tint: Theme.Tint.nutrition
                )
            }
            ForEach(meals, id: \.entry.id) { item in
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(title: "\(item.meal.name ?? "Meal") · \(Fmt.time(item.entry.date))")
                    MealSummaryView(meal: item.meal)
                        .card()
                        .editable(item.entry)
                }
            }
        }
    }
}
