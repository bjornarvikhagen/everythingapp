import SwiftUI
import Charts

enum SleepModule {
    static let module = DashboardModule(
        id: "sleep",
        title: "Sleep",
        subtitle: "Last night's sleep and the past week",
        icon: "moon.stars",
        tint: Theme.Tint.sleep,
        size: .small,
        card: { SleepCard() },
        detail: { SleepDetail() }
    )
}

struct SleepCard: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        if health.status == .connected, let sleep = health.sleep {
            VStack(alignment: .leading, spacing: 6) {
                if let night = sleep.lastNight {
                    BigValue(text: Fmt.duration(night.asleep), size: 26)
                    Text("\(Fmt.time(night.bedtime)) – \(Fmt.time(night.wake))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    BigValue(text: "–", size: 26)
                    Text("No sleep recorded last night")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(sleep.nights) { night in
                        Capsule()
                            .fill(night.id == sleep.lastNight?.id ? Theme.Tint.sleep : Theme.Tint.sleep.opacity(0.3))
                            .frame(height: max(4, 30 * min(night.asleep / 3600, 9) / 9))
                    }
                }
                .frame(height: 30, alignment: .bottom)
            }
        } else {
            HealthCardPrompt(status: health.status)
        }
    }
}

struct SleepDetail: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        if health.status == .connected, let sleep = health.sleep {
            VStack(alignment: .leading, spacing: 20) {
                if let night = sleep.lastNight {
                    VStack(alignment: .leading, spacing: 4) {
                        BigValue(text: Fmt.duration(night.asleep), size: 40)
                        Text("Asleep last night · \(Fmt.time(night.bedtime)) – \(Fmt.time(night.wake))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if sleep.nights.isEmpty {
                    IntegrationPlaceholder(
                        icon: "bed.double",
                        title: "No sleep data yet",
                        message: "Track sleep with Apple Watch or a sleep schedule in the Health app.",
                        tint: Theme.Tint.sleep
                    )
                } else {
                    Chart(sleep.nights) { night in
                        BarMark(
                            x: .value("Night", night.date, unit: .day),
                            y: .value("Hours", night.asleep / 3600)
                        )
                        .cornerRadius(5)
                        .foregroundStyle(night.id == sleep.lastNight?.id ? Theme.Tint.sleep : Theme.Tint.sleep.opacity(0.35))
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
                        Text("Average").foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(Fmt.duration(sleep.average)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    }
                    .card()
                }
            }
        } else {
            HealthConnectPanel(icon: "bed.double", tint: Theme.Tint.sleep)
        }
    }
}
