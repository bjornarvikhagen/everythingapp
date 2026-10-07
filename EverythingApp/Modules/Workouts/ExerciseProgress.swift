import Charts
import SwiftUI

/// Row in the Training detail's exercise list.
struct ExerciseRow: View {
    let history: ExerciseHistory

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(history.name).foregroundStyle(Theme.textPrimary)
                Text("\(history.sessions.count) \(history.sessions.count == 1 ? "session" : "sessions")")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            if let best = history.best {
                Text(best.weightKg.map { "Best \(Fmt.kg($0))" } ?? "Best \(best.reps) reps")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// Progress for one exercise: chart, personal best, and every session.
struct ExerciseProgressView: View {
    @Environment(TrainingStore.self) private var training
    let key: String

    enum Metric: String, CaseIterable, Identifiable {
        case weight = "Top weight", max = "Est. 1RM", volume = "Volume"
        var id: String { rawValue }
    }

    @State private var metric: Metric = .weight

    var body: some View {
        ScrollView {
            if let history = training.exercises.first(where: { $0.key == key }) {
                content(history)
                    .padding(.horizontal, Theme.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .background(AppBackground())
        .navigationTitle(training.exercises.first { $0.key == key }?.name ?? "Exercise")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Theme.background, for: .navigationBar)
    }

    private func content(_ history: ExerciseHistory) -> some View {
        let metrics: [Metric] = history.isBodyweight ? [.volume] : Metric.allCases
        let shown = metrics.contains(metric) ? metric : metrics[0]

        return VStack(alignment: .leading, spacing: 20) {
            if let best = history.best {
                VStack(alignment: .leading, spacing: 4) {
                    BigValue(text: best.weightKg.map { "\(Fmt.kg($0)) × \(best.reps)" } ?? "\(best.reps) reps", size: 36)
                    Text("Personal best · \(Fmt.day(best.date))\(best.estimatedMax.map { " · est. 1RM \(Fmt.kg($0.rounded()))" } ?? "")")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            ExerciseCoachCard(history: history)

            if history.sessions.count > 1 {
                VStack(spacing: 12) {
                    if metrics.count > 1 {
                        Picker("Metric", selection: $metric) {
                            ForEach(metrics) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Chart(history.sessions) { session in
                        let value = Self.value(session, shown)
                        LineMark(x: .value("Date", session.date), y: .value(shown.rawValue, value))
                            .foregroundStyle(Theme.Tint.workouts)
                        PointMark(x: .value("Date", session.date), y: .value(shown.rawValue, value))
                            .foregroundStyle(session.isRecord ? Theme.Tint.workouts : Theme.Tint.workouts.opacity(0.45))
                            .symbolSize(session.isRecord ? 40 : 20)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis {
                        AxisMarks { AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Theme.textTertiary) }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) {
                            AxisGridLine().foregroundStyle(.white.opacity(0.06))
                            AxisValueLabel().foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .frame(height: 200)
                }
                .card()
            }

            SectionLabel(title: "Sessions")
            VStack(spacing: 0) {
                ForEach(history.sessions.reversed()) { session in
                    HStack {
                        Text(Fmt.day(session.date)).foregroundStyle(Theme.textSecondary)
                        if session.isRecord {
                            Text("PR")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.Tint.workouts, in: Capsule())
                        }
                        Spacer()
                        Text("\(session.sets) × \(session.reps)\(session.weightKg.map { " @ \(Fmt.kg($0))" } ?? "")")
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 10)
                }
            }
            .card()
        }
    }

    private static func value(_ session: ExerciseHistory.Session, _ metric: Metric) -> Double {
        switch metric {
        case .weight: session.weightKg ?? 0
        case .max: session.estimatedMax ?? 0
        case .volume: session.weightKg == nil ? Double(session.sets * session.reps) : session.volumeKg
        }
    }
}
