import SwiftUI

enum NutritionModule {
    static let module = DashboardModule(
        id: "nutrition",
        title: "Nutrition",
        subtitle: "Calories and macros eaten today",
        icon: "fork.knife",
        tint: Theme.Tint.nutrition,
        size: .wide,
        card: { NutritionCard() },
        detail: { NutritionDetail() }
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

struct NutritionCard: View {
    @Environment(EntryStore.self) private var store
    private let goals = NutritionGoals.default

    var body: some View {
        let totals = DayTotals(meals: store.meals(on: .now).map(\.meal))

        HStack(spacing: 18) {
            ZStack {
                ProgressRing(progress: Double(totals.kcal) / Double(goals.kcal), tint: Theme.Tint.nutrition, lineWidth: 7)
                VStack(spacing: 0) {
                    Text(Fmt.number(totals.kcal))
                        .font(.system(.headline, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Text("kcal")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: 74, height: 74)

            VStack(spacing: 9) {
                MacroRow(label: "Protein", value: totals.protein, goal: goals.proteinG)
                MacroRow(label: "Carbs", value: totals.carbs, goal: goals.carbsG)
                MacroRow(label: "Fat", value: totals.fat, goal: goals.fatG)
            }
        }
    }
}

private struct MacroRow: View {
    let label: String
    let value: Double
    let goal: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(label).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(Int(value)) / \(Int(goal)) g")
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
            .font(.caption)
            ProgressBar(progress: value / goal, tint: Theme.Tint.nutrition, height: 4)
        }
    }
}

struct NutritionDetail: View {
    @Environment(EntryStore.self) private var store
    private let goals = NutritionGoals.default

    var body: some View {
        let meals = store.meals(on: .now)
        let totals = DayTotals(meals: meals.map(\.meal))

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                BigValue(text: "\(Fmt.number(totals.kcal)) kcal", size: 40)
                Text("\(Fmt.number(max(goals.kcal - totals.kcal, 0))) kcal left of \(Fmt.number(goals.kcal))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }

            NutritionCard()
                .card()

            if meals.isEmpty {
                IntegrationPlaceholder(
                    icon: "fork.knife",
                    title: "Nothing logged today",
                    message: "Try \"had 2 eggs and a coffee for breakfast\".",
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
