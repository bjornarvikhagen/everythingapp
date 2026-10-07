import SwiftUI
import Charts

enum SleepModule {
    static let module = DashboardModule(
        id: "sleep",
        title: "Sleep",
        subtitle: "Last night's sleep and the past week",
        icon: "moon.stars",
        tint: Theme.Tint.sleep,
        size: .tile,
        section: .today,
        briefing: SleepBriefing.module,
        card: { SleepCard() },
        detail: { SleepDetail() }
    )
}

struct SleepCard: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        if health.status == .connected, let night = health.sleep?.lastNight {
            StatTile(value: Fmt.duration(night.asleep)) {
                Text("\(Fmt.time(night.bedtime))–\(Fmt.time(night.wake))")
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
        } else {
            StatTile(value: "–") {
                Text(health.status.tileCaption).foregroundStyle(Theme.textTertiary)
            }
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
                    .weekdayXAxis()
                    .gridYAxis()
                    .frame(height: 200)
                    .card()

                    StatRow(label: "Average", value: Fmt.duration(sleep.average))
                        .card()
                }
            }
        } else {
            HealthConnectPanel(icon: "bed.double", tint: Theme.Tint.sleep)
        }
    }
}
