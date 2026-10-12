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
        briefing: EnergyBriefing.module,
        card: { EnergyCard() },
        detail: { EnergyDetail() }
    )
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
    @Environment(GoalsStore.self) private var goals
    @Environment(ProfileStore.self) private var profile
    @Environment(EntryStore.self) private var store
    @Environment(HealthStore.self) private var health
    /// The day to show; today on the dashboard.
    var day: Date = .now

    var body: some View {
        let totals = DayTotals(meals: store.meals(on: day).map(\.meal))
        let isToday = Calendar.current.isDateInToday(day)
        VStack(alignment: .leading, spacing: 12) {
            if let estimator = profile.estimator(using: store) {
                let today = estimator.day(day, entries: store.entries, steps: health.steps(on: day), stepsDuring: health.steps(during:), measured: health.measuredEnergy(on: day))
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(text: "\(Fmt.number(Int(today.burned))) kcal", size: 26)
                        Text("\(isToday ? "burned so far" : "burned") · \(today.isMeasured ? "Apple Watch" : "estimated")")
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
                    Text("eaten of \(Fmt.number(goals.goals.kcal))")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
                Text("Add your profile in Settings to see calories burned.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            MacroStrip(totals: totals, goals: goals.goals)
        }
    }
}

/// Protein, carbs and fat side by side, each with a thin bar towards today's goal.
private struct MacroStrip: View {
    let totals: DayTotals
    let goals: GoalsStore.Goals

    var body: some View {
        HStack(spacing: 14) {
            column("Protein", totals.protein, Double(goals.proteinG))
            column("Carbs", totals.carbs, Double(goals.carbsG))
            column("Fat", totals.fat, Double(goals.fatG))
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

/// Stacked bar with a legend: resting and active (Apple Watch), or resting, steps and
/// training (estimate).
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
    @State private var day = Calendar.current.startOfDay(for: .now)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DayStepper(day: $day)
            EnergyCard(day: day).card()

            DayFood(day: day)

            if let estimator = profile.estimator(using: store) {
                SectionLabel(title: "Last 7 days")
                VStack(spacing: 0) {
                    ForEach(lastSevenDays(estimator).reversed()) { summary in
                        let isSelected = Calendar.current.isDate(summary.date, inSameDayAs: day)
                        Button {
                            withAnimation(.snappy) { day = summary.date }
                        } label: {
                            HStack {
                                Text(Fmt.day(summary.date))
                                    .foregroundStyle(isSelected ? Theme.Tint.energy : Theme.textSecondary)
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(Fmt.number(summary.eaten)) in · \(Fmt.number(Int(summary.burned))) out")
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.textPrimary)
                                    BalanceText(balance: summary.balance)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card()

                Text("""
                Days with Apple Watch data use its measured resting and active energy. Other days are \
                estimates: resting \(Fmt.number(Int(estimator.bmr))) kcal/day (Mifflin–St Jeor, \(Fmt.kg(estimator.weightKg))), \
                training from activity METs, steps from Apple Health. Steps your phone counted during \
                a logged run or walk aren't counted twice.
                """)
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func lastSevenDays(_ estimator: EnergyEstimator) -> [EnergyEstimator.DayEnergy] {
        let calendar = Calendar.current
        let days = (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: .now))
        }
        // Entries are newest first: only the last week's are needed, not the whole log.
        let recent = Array(store.entries.prefix { $0.date >= days[0] })
        return days.map { day in
            estimator.day(day, entries: recent, steps: health.steps(on: day), stepsDuring: health.steps(during:), measured: health.measuredEnergy(on: day))
        }
    }
}

/// ‹ Today › — steps back through earlier days.
private struct DayStepper: View {
    @Binding var day: Date

    var body: some View {
        let calendar = Calendar.current
        let isToday = calendar.isDateInToday(day)
        HStack {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 36)
            }
            Spacer()
            VStack(spacing: 1) {
                Text(Fmt.day(day))
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                if !isToday {
                    Button("Back to today") { withAnimation(.snappy) { day = calendar.startOfDay(for: .now) } }
                        .font(.caption)
                }
            }
            Spacer()
            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 36)
            }
            .disabled(isToday)
        }
        .font(.body.weight(.semibold))
        .padding(.vertical, 4)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func step(_ days: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: days, to: day) else { return }
        withAnimation(.snappy) { day = min(next, Calendar.current.startOfDay(for: .now)) }
    }
}

/// One day's meals, each editable, with what's left of the calorie goal and a way to
/// add food to that day.
private struct DayFood: View {
    @Environment(EntryStore.self) private var store
    @Environment(GoalsStore.self) private var goalsStore
    let day: Date
    @State private var isAdding = false

    var body: some View {
        let meals = store.meals(on: day).sorted { $0.entry.date < $1.entry.date }
        let totals = DayTotals(meals: meals.map(\.meal))
        let goals = goalsStore.goals
        let isToday = Calendar.current.isDateInToday(day)

        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: isToday
                ? "Food today · \(Fmt.number(max(goals.kcal - totals.kcal, 0))) kcal left of \(Fmt.number(goals.kcal))"
                : "Food · \(Fmt.number(totals.kcal)) of \(Fmt.number(goals.kcal)) kcal")
            if meals.isEmpty {
                IntegrationPlaceholder(
                    icon: "fork.knife",
                    title: isToday ? "Nothing logged today" : "Nothing logged",
                    message: isToday
                        ? "Try \"had 2 eggs and a coffee for breakfast\", or snap your plate."
                        : "Add what you ate, e.g. \"pasta bolognese for dinner, a banana in the afternoon\".",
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
            Button {
                isAdding = true
            } label: {
                Label(isToday ? "Add food" : "Add food to \(Fmt.dayInSentence(day))", systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle())
            if !meals.isEmpty {
                Text("Tap a meal to edit it, or hold for more.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .sheet(isPresented: $isAdding) {
            CaptureView(kind: .food, day: day)
        }
    }
}
