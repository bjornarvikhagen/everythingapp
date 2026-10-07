import SwiftUI
import Charts

enum StepsModule {
    static let module = DashboardModule(
        id: "steps",
        title: "Steps",
        subtitle: "Today's steps from Apple Health",
        icon: "figure.walk",
        tint: Theme.Tint.steps,
        size: .tile,
        section: .today,
        briefing: StepsBriefing.module,
        card: { StepsCard() },
        detail: { StepsDetail() }
    )
}

struct StepsCard: View {
    @Environment(HealthStore.self) private var health
    @Environment(GoalsStore.self) private var goals

    var body: some View {
        if health.status == .connected, let steps = health.steps {
            let progress = Double(steps.today) / Double(goals.goals.steps)
            StatTile(value: Fmt.number(steps.today)) {
                Text("\(Int(progress * 100)) % of \((Double(goals.goals.steps) / 1000).formatted(.number.precision(.fractionLength(0...1))))k")
                    .foregroundStyle(progress >= 1 ? Theme.positive : Theme.textTertiary)
            }
        } else {
            StatTile(value: "–") {
                Text(health.status.tileCaption).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

struct StepsDetail: View {
    @Environment(HealthStore.self) private var health
    @Environment(GoalsStore.self) private var goals

    var body: some View {
        if health.status == .connected, let steps = health.steps {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        BigValue(text: Fmt.number(steps.today), size: 40)
                        Text("of \(Fmt.number(goals.goals.steps)) steps today")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    ProgressRing(
                        progress: Double(steps.today) / Double(goals.goals.steps),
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
                    RuleMark(y: .value("Goal", goals.goals.steps))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.white.opacity(0.25))
                }
                .weekdayXAxis()
                .gridYAxis()
                .frame(height: 200)
                .card()

                StatRow(label: "7-day average", value: Fmt.number(steps.average))
                    .card()
            }
        } else {
            HealthConnectPanel(icon: "figure.walk", tint: Theme.Tint.steps)
        }
    }
}
