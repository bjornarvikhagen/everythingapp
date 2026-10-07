import Foundation

/// One exercise across all logged workouts.
struct ExerciseHistory: Identifiable {
    struct Session: Identifiable {
        let date: Date
        /// The logged workout this session is part of.
        var entryID: LogEntry.ID? = nil
        let sets: Int
        let reps: Int
        /// Heaviest weight that session; nil for bodyweight.
        let weightKg: Double?
        let volumeKg: Double
        /// Set when this session beat every earlier one (top weight, or reps for bodyweight).
        /// The first session is the baseline, not a record.
        var isRecord = false

        var id: Date { date }
        var estimatedMax: Double? { weightKg.map { StrengthCoach.estimatedMax($0, reps: reps) } }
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
    /// Best estimated one-rep max ever; nil for bodyweight.
    var bestEstimatedMax: Double? { sessions.compactMap(\.estimatedMax).max() }
    var latest: Session? { sessions.last }

    /// "Seated Rows " and "seated row" are the same exercise.
    nonisolated static func key(for name: String) -> String {
        var key = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if key.hasSuffix("s") && !key.hasSuffix("ss") { key.removeLast() }
        return key
    }
}

extension ExerciseHistory {
    /// Every exercise ever logged, most recently trained first.
    static func all(from entries: [LogEntry]) -> [ExerciseHistory] {
        let workouts = entries.compactMap { entry -> (LogEntry, Workout)? in
            guard case .workout(let workout) = entry.payload else { return nil }
            return (entry, workout)
        }
        var byKey: [String: (name: String, sessions: [ExerciseHistory.Session])] = [:]
        // Oldest first, whatever order the entries came in (drafts are appended to the log).
        for (entry, workout) in workouts.sorted(by: { $0.0.date < $1.0.date }) {
            // Same exercise twice in one workout counts as one session.
            let grouped = Dictionary(grouping: workout.exercises) { ExerciseHistory.key(for: $0.name) }
            for (key, rows) in grouped {
                let heaviest = rows.compactMap(\.weightKg).max()
                let top = rows.max { ($0.weightKg ?? 0, $0.reps) < ($1.weightKg ?? 0, $1.reps) }!
                let session = ExerciseHistory.Session(
                    date: entry.date,
                    entryID: entry.id,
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
            let sessions = value.sessions.enumerated().map { index, session -> ExerciseHistory.Session in
                var session = session
                session.isRecord = index > 0 && session.score > best
                best = max(best, session.score)
                return session
            }
            return ExerciseHistory(key: key, name: value.name, sessions: sessions)
        }
        .sorted { ($0.latest?.date ?? .distantPast) > ($1.latest?.date ?? .distantPast) }
    }
}
