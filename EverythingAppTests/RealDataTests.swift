import Foundation
import Testing
@testable import EverythingApp

/// Checks against a real backup, to catch what made-up data can't: put an export from
/// Settings → Data at RealData/backup.json in the repo root (git-ignored). Skipped without
/// it. Also writes RealData/report.txt: every day's workouts, kcal and titles, to read.
@Suite("Real data", .enabled(if: RealData.backup != nil, "No RealData/backup.json"))
struct RealDataTests {
    private var backup: Backup { RealData.backup! }

    @Test func everyEntryInTheFileLoads() throws {
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: RealData.url)) as? [String: Any]
        let count = (raw?["entries"] as? [Any])?.count
        #expect(count == backup.entries.count)
    }

    /// The "Chest press" bug: a session logged in pieces named after one of its pieces.
    @Test func sessionsLoggedInPiecesAreNamedForTheWholeSession() {
        for entry in backup.entries {
            guard case .workout(let workout) = entry.payload, workout.titleIsCustom != true,
                  workout.exercises.count + workout.cardio.count > 1, let title = workout.title else { continue }
            let pieces = workout.exercises.map(\.name) + workout.cardio.map(\.activity.label)
            #expect(!pieces.contains { $0.localizedCaseInsensitiveCompare(title) == .orderedSame },
                    "\(Fmt.day(entry.date)): '\(title)' names one piece of \(pieces)")
        }
    }

    /// Each day's working adds up, and its training is exactly what its workouts show.
    @Test func everyDayAddsUp() throws {
        let estimator = try #require(RealData.estimator, "Backup has no full profile")
        for day in RealData.days {
            let energy = estimator.day(day, entries: backup.entries, steps: nil)
            let shown = backup.entries
                .filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
                .compactMap { entry -> Double? in
                    guard case .workout(let workout) = entry.payload else { return nil }
                    return estimator.estimate(workout).kcal
                }
            #expect(abs(energy.training - shown.reduce(0, +)) < 0.001, "\(Fmt.day(day))")
            #expect(abs(energy.burned - (energy.resting + energy.steps + energy.training)) < 0.001, "\(Fmt.day(day))")
        }
    }

    @Test func writeReport() throws {
        let estimator = RealData.estimator
        var lines: [String] = []
        for day in RealData.days.reversed() {
            lines.append("\n== \(day.formatted(date: .complete, time: .omitted))")
            for entry in backup.entries.filter({ Calendar.current.isDate($0.date, inSameDayAs: day) }).reversed() {
                var line = "\(Fmt.time(entry.date))  \(entry.payload.kind)  \(entry.payload.title): \(entry.payload.detail)"
                if case .workout(let workout) = entry.payload {
                    if let estimator { line += "  [≈ \(Int(estimator.estimate(workout).kcal)) active kcal]" }
                    if workout.titleIsCustom == true { line += "  [title set by you]" }
                    let untimed = workout.cardio.filter { $0.distanceKm == nil }
                    if !untimed.isEmpty { line += "  [no distance: \(untimed.map(\.activity.label))]" }
                }
                lines.append(line)
                if let raw = entry.rawText, raw.contains("\n") || raw.count > 0 {
                    lines.append("        logged as: \(raw.replacingOccurrences(of: "\n", with: " | "))")
                }
            }
            if let estimator {
                let energy = estimator.day(day, entries: backup.entries, steps: nil)
                lines.append("  → eaten \(energy.eaten), resting \(Int(energy.resting)), training \(Int(energy.training)) (steps need Health, not in backups)")
            }
        }
        try lines.joined(separator: "\n").write(to: RealData.url.deletingLastPathComponent().appending(path: "report.txt"), atomically: true, encoding: .utf8)
    }
}

enum RealData {
    static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "RealData/backup.json")

    static let backup: Backup? = {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Backup.self, from: data)
    }()

    /// From the backup's profile and latest weigh-in, as the app would build it.
    static var estimator: EnergyEstimator? {
        guard let backup, let profile = backup.profile else { return nil }
        let store = ProfileStore(preview: profile)
        return store.estimator(latestWeighIn: EntryStore(entries: backup.entries).weights.first?.kg)
    }

    /// Every day with an entry, oldest first.
    static var days: [Date] {
        Array(Set((backup?.entries ?? []).map { Calendar.current.startOfDay(for: $0.date) })).sorted()
    }
}
