import Charts
import SwiftUI

/// One exercise across all logged workouts.
struct ExerciseHistory: Identifiable {
    struct Session: Identifiable {
        let date: Date
        let sets: Int
        let reps: Int
        /// Heaviest weight that session; nil for bodyweight.
        let weightKg: Double?
        let volumeKg: Double
        /// Set when this session beat every earlier one (top weight, or reps for bodyweight).
        var isRecord = false

        var id: Date { date }
        /// Epley: weight × (1 + reps / 30).
        var estimatedMax: Double? { weightKg.map { $0 * (1 + Double(reps) / 30) } }
        /// What progress is measured on: weight, or reps for bodyweight moves.
        var score: Double { weightKg ?? Double(reps) }
    }

    let key: String
    let name: String
    /// Oldest first.
    let sessions: [Session]

    var id: String { key }
    var isBodyweight: Bool { sessions.allSatisfy { $0.weightKg == nil } }
    var best: Session? { sessions.max { $0.score < $1.score } }
    var latest: Session? { sessions.last }

    /// "Seated Rows " and "seated row" are the same exercise.
    static func key(for name: String) -> String {
        var key = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if key.hasSuffix("s") && !key.hasSuffix("ss") { key.removeLast() }
        return key
    }
}

extension EntryStore {
    /// Every exercise ever logged, most recently trained first.
    var exerciseHistories: [ExerciseHistory] {
        var byKey: [String: (name: String, sessions: [ExerciseHistory.Session])] = [:]
        for (entry, workout) in workouts.reversed() {  // oldest first
            // Same exercise twice in one workout counts as one session.
            let grouped = Dictionary(grouping: workout.exercises) { ExerciseHistory.key(for: $0.name) }
            for (key, rows) in grouped {
                let heaviest = rows.compactMap(\.weightKg).max()
                let top = rows.max { ($0.weightKg ?? 0, $0.reps) < ($1.weightKg ?? 0, $1.reps) }!
                let session = ExerciseHistory.Session(
                    date: entry.date,
                    sets: rows.reduce(0) { $0 + $1.sets },
                    reps: top.reps,
                    weightKg: heaviest,
                    volumeKg: rows.reduce(0) { $0 + $1.volumeKg }
                )
                byKey[key, default: (top.name, [])].sessions.append(session)
                byKey[key]?.name = top.name  // latest spelling wins
            }
        }

        return byKey.map { key, value in
            var best = -Double.infinity
            let sessions = value.sessions.map { session -> ExerciseHistory.Session in
                var session = session
                session.isRecord = session.score > best
                best = max(best, session.score)
                return session
            }
            return ExerciseHistory(key: key, name: value.name, sessions: sessions)
        }
        .sorted { ($0.latest?.date ?? .distantPast) > ($1.latest?.date ?? .distantPast) }
    }
}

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
    @Environment(EntryStore.self) private var store
    let key: String

    enum Metric: String, CaseIterable, Identifiable {
        case weight = "Top weight", max = "Est. 1RM", volume = "Volume"
        var id: String { rawValue }
    }

    @State private var metric: Metric = .weight

    var body: some View {
        ScrollView {
            if let history = store.exerciseHistories.first(where: { $0.key == key }) {
                content(history)
                    .padding(.horizontal, Theme.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .background(AppBackground())
        .navigationTitle(store.exerciseHistories.first { $0.key == key }?.name ?? "Exercise")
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
