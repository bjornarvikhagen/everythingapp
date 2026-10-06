import SwiftUI
import Charts

enum StepsModule {
    static let module = DashboardModule(
        id: "steps",
        title: "Steps",
        subtitle: "Today's steps from Apple Health",
        icon: "figure.walk",
        tint: Theme.Tint.steps,
        size: .small,
        card: { StepsCard() },
        detail: { StepsDetail() }
    )
}

struct StepsCard: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        if health.status == .connected, let steps = health.steps {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    BigValue(text: Fmt.number(steps.today), size: 26)
                    Text("of \(Fmt.number(HealthStore.stepGoal))")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                ProgressRing(
                    progress: Double(steps.today) / Double(HealthStore.stepGoal),
                    tint: Theme.Tint.steps,
                    lineWidth: 5
                )
                .frame(width: 38, height: 38)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            HealthCardPrompt(status: health.status)
        }
    }
}

struct StepsDetail: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        if health.status == .connected, let steps = health.steps {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        BigValue(text: Fmt.number(steps.today), size: 40)
                        Text("of \(Fmt.number(HealthStore.stepGoal)) steps today")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    ProgressRing(
                        progress: Double(steps.today) / Double(HealthStore.stepGoal),
                        tint: Theme.Tint.steps,
                        lineWidth: 8
                    )
                    .frame(width: 64, height: 64)
                }

                Chart {
                    ForEach(steps.days) { day in
                        BarMark(
                            x: .value("Day", day.date, unit: .day),
                            y: .value("Steps", day.count)
                        )
                        .cornerRadius(5)
                        .foregroundStyle(Calendar.current.isDateInToday(day.date) ? Theme.Tint.steps : Theme.Tint.steps.opacity(0.35))
                    }
                    RuleMark(y: .value("Goal", HealthStore.stepGoal))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.white.opacity(0.25))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) {
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) {
                        AxisGridLine().foregroundStyle(.white.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.textTertiary)
                    }
                }
                .frame(height: 200)
                .card()

                HStack {
                    Text("7-day average").foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(Fmt.number(steps.average)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                }
                .card()
            }
        } else {
            HealthConnectPanel(icon: "figure.walk", tint: Theme.Tint.steps)
        }
    }
}
