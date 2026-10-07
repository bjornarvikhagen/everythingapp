import Foundation
import Observation

/// Derived training data: every run (logged and from Apple Health) with records and
/// predictions, every exercise's history, and which days had training. Rebuilt by
/// `AppModel` only when entries or Health runs change, instead of on every render.
@Observable
final class TrainingStore {
    private(set) var runs = RunHistory(entries: [], healthRuns: [])
    private(set) var exercises: [ExerciseHistory] = []
    private(set) var calendar = TrainingCalendar(entries: [], runs: [])
    /// Lifting records and milestones, the best one per exercise per workout, newest first.
    private(set) var wins: [LiftWin] = []
    private(set) var winsByEntry: [LogEntry.ID: [LiftWin]] = [:]

    func rebuild(entries: [LogEntry], healthRuns: [HealthRun]) {
        runs = RunHistory(entries: entries, healthRuns: healthRuns)
        exercises = ExerciseHistory.all(from: entries)
        calendar = TrainingCalendar(entries: entries, runs: runs.runs)
        wins = LiftWin.headlines(LiftWin.all(from: entries, exercises: exercises))
        winsByEntry = Dictionary(grouping: wins, by: \.entryID)
    }

    func exercise(_ key: String) -> ExerciseHistory? {
        exercises.first { $0.key == key }
    }

    /// Load depends on the current time, so it's worked out when asked for.
    func load(now: Date = .now) -> TrainingLoad {
        TrainingLoad(runs: runs.runs, now: now)
    }
}
