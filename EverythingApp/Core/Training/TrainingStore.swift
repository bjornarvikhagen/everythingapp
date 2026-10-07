import Foundation
import Observation

/// Derived training data: every run (logged and from Apple Health) with records and
/// predictions, and every exercise's history. Rebuilt by `AppModel` only when entries or
/// Health runs change, instead of on every render.
@Observable
final class TrainingStore {
    private(set) var runs = RunHistory(entries: [], healthRuns: [])
    private(set) var exercises: [ExerciseHistory] = []

    func rebuild(entries: [LogEntry], healthRuns: [HealthRun]) {
        runs = RunHistory(entries: entries, healthRuns: healthRuns)
        exercises = ExerciseHistory.all(from: entries)
    }
}
