import Foundation
import SwiftData
@testable import EverythingApp

/// Shared builders for tests.
enum TestData {
    private static let calendar = Calendar.current

    /// 18:00 on the day `ago` days before today.
    static func evening(daysAgo ago: Int) -> Date {
        calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: .now))!.addingTimeInterval(18 * 3600)
    }

    static func healthRun(daysAgo: Int, km: Double, paceSecPerKm: Double, heartRate: Int? = nil) -> HealthRun {
        HealthRun(
            id: UUID(), start: evening(daysAgo: daysAgo), duration: km * paceSecPerKm, distanceKm: km,
            avgHeartRate: heartRate, maxHeartRate: nil, elevationGainM: nil, source: "Workout"
        )
    }

    static func loggedRun(
        at date: Date, km: Double, seconds: TimeInterval?, type: RunType? = nil,
        effort: Int? = nil, pain: Int? = nil, painArea: String? = nil
    ) -> LogEntry {
        LogEntry(date: date, payload: .workout(Workout(cardio: [
            CardioEntry(activity: .run, distanceKm: km, duration: seconds, runType: type, effort: effort, painLevel: pain, painArea: painArea),
        ])))
    }

    /// Runs from logged entries, newest first.
    static func runs(_ entries: [LogEntry]) -> [Run] {
        RunHistory(entries: entries, healthRuns: []).runs
    }

    static func lift(_ name: String, sets: Int, reps: Int, kg: Double?, daysAgo: Int) -> LogEntry {
        LogEntry(date: evening(daysAgo: daysAgo), payload: .workout(Workout(exercises: [
            ExerciseEntry(name: name, sets: sets, reps: reps, weightKg: kg),
        ])))
    }

    static func weighIn(_ kg: Double, at date: Date) -> LogEntry {
        LogEntry(date: date, payload: .weight(kg: kg))
    }

    /// A fresh, isolated UserDefaults.
    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "tests-\(UUID().uuidString)")!
    }

    static func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "tests-\(UUID().uuidString).store")
    }

    /// A SwiftData-backed store at `url`; open it twice to simulate a restart.
    static func persistentStore(at url: URL) throws -> EntryStore {
        EntryStore(container: try ModelContainer(for: EntryRecord.self, configurations: ModelConfiguration(url: url)))
    }
}

func approximately(_ a: Double, _ b: Double, within tolerance: Double = 0.01) -> Bool {
    abs(a - b) <= tolerance
}
