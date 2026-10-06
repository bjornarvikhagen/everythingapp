import Foundation

/// One run, from the log or from Apple Health.
struct Run: Identifiable {
    enum Source {
        case logged(LogEntry)
        /// The recording app, e.g. "Workout" or "Strava".
        case health(String)
    }

    let id: String
    let date: Date
    let distanceKm: Double
    let duration: TimeInterval?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    let elevationGainM: Double?
    let runType: RunType?
    let source: Source
    /// Records this run set when it happened: "5K", "Longest run", "Fastest pace"…
    var records: [String] = []

    var pace: Double? { duration.map { $0 / distanceKm } }

    var loggedEntry: LogEntry? {
        if case .logged(let entry) = source { entry } else { nil }
    }
}

/// All runs, merged and analysed: records, weekly distance and race predictions.
///
/// Health only gives a run's totals (no splits), so a distance record comes from runs of
/// about that distance (−2 % to +10 %), timed at the exact distance from their average pace.
struct RunHistory {
    struct Record: Identifiable {
        let label: String
        /// Time at the exact distance for distance records; nil for longest / fastest pace.
        let time: TimeInterval?
        let run: Run
        var id: String { label }
    }

    struct Prediction: Identifiable {
        let label: String
        let time: TimeInterval
        var id: String { label }
    }

    static let raceDistances: [(label: String, km: Double)] = [
        ("5K", 5), ("10K", 10), ("Half marathon", 21.0975), ("Marathon", 42.195),
    ]

    /// Newest first.
    let runs: [Run]

    init(entries: [LogEntry], healthRuns: [HealthRun]) {
        var health = healthRuns.compactMap { run -> Run? in
            guard let km = run.distanceKm, km > 0.2 else { return nil }
            return Run(
                id: run.id.uuidString, date: run.start, distanceKm: km, duration: run.duration,
                avgHeartRate: run.avgHeartRate, maxHeartRate: run.maxHeartRate,
                elevationGainM: run.elevationGainM, runType: nil, source: .health(run.source)
            )
        }

        var logged: [Run] = []
        for entry in entries {
            guard case .workout(let workout) = entry.payload else { continue }
            for session in workout.cardio where session.activity == "Run" {
                guard let km = session.distanceKm, km > 0 else { continue }
                let run = Run(
                    id: session.id.uuidString, date: entry.date, distanceKm: km, duration: session.duration,
                    avgHeartRate: session.avgHeartRate, maxHeartRate: session.maxHeartRate,
                    elevationGainM: session.elevationGainM, runType: session.runType, source: .logged(entry)
                )
                // The same run logged by hand and recorded by a watch: keep the watch's
                // numbers, but carry over the type the user gave it.
                if let index = health.firstIndex(where: { Self.isSameRun($0, run) }) {
                    let watch = health[index]
                    health[index] = Run(
                        id: watch.id, date: watch.date, distanceKm: watch.distanceKm, duration: watch.duration,
                        avgHeartRate: watch.avgHeartRate ?? run.avgHeartRate, maxHeartRate: watch.maxHeartRate ?? run.maxHeartRate,
                        elevationGainM: watch.elevationGainM ?? run.elevationGainM, runType: run.runType, source: watch.source
                    )
                } else {
                    logged.append(run)
                }
            }
        }

        runs = Self.markRecords((health + logged).sorted { $0.date < $1.date }).reversed()
    }

    private static func isSameRun(_ a: Run, _ b: Run) -> Bool {
        abs(a.date.timeIntervalSince(b.date)) < 3 * 3600 && abs(a.distanceKm - b.distanceKm) <= max(a.distanceKm, b.distanceKm) * 0.15
    }

    private static func qualifies(_ run: Run, for km: Double) -> Bool {
        run.distanceKm >= km * 0.98 && run.distanceKm <= km * 1.10 && run.pace != nil
    }

    /// Walks the runs oldest first and labels each record as it's set.
    private static func markRecords(_ chronological: [Run]) -> [Run] {
        var bestTimes: [String: TimeInterval] = [:]
        var longest = 0.0
        var fastestPace = Double.infinity
        return chronological.map { run in
            var run = run
            for (label, km) in raceDistances where qualifies(run, for: km) {
                let time = run.pace! * km
                if time < bestTimes[label, default: .infinity] {
                    bestTimes[label] = time
                    run.records.append(label)
                }
            }
            if run.distanceKm > longest {
                if longest > 0 { run.records.append("Longest run") }
                longest = run.distanceKm
            }
            if let pace = run.pace, run.distanceKm >= 3, pace < fastestPace {
                if fastestPace < .infinity { run.records.append("Fastest pace") }
                fastestPace = pace
            }
            return run
        }
    }

    // MARK: Records

    var records: [Record] {
        var result: [Record] = Self.raceDistances.compactMap { label, km in
            runs.filter { Self.qualifies($0, for: km) }
                .min { $0.pace! < $1.pace! }
                .map { Record(label: label, time: $0.pace! * km, run: $0) }
        }
        if let longest = runs.max(by: { $0.distanceKm < $1.distanceKm }) {
            result.append(Record(label: "Longest run", time: nil, run: longest))
        }
        if let fastest = runs.filter({ $0.distanceKm >= 3 && $0.pace != nil }).min(by: { $0.pace! < $1.pace! }) {
            result.append(Record(label: "Fastest pace", time: nil, run: fastest))
        }
        return result
    }

    /// Riegel (T2 = T1 × (D2 / D1)^1.06) from the strongest steady run of ~5 km+ in the last
    /// 90 days, i.e. the one predicting the fastest 10K. Interval sessions and short runs
    /// are left out: Riegel overestimates from them.
    var predictions: (basis: Run, times: [Prediction])? {
        let cutoff = Date.now.addingTimeInterval(-90 * 86_400)
        func riegel(_ run: Run, _ km: Double) -> TimeInterval {
            run.duration! * pow(km / run.distanceKm, 1.06)
        }
        guard let basis = runs
            .filter({ $0.date >= cutoff && $0.distanceKm >= 4.8 && $0.duration != nil && $0.runType != .intervals })
            .min(by: { riegel($0, 10) < riegel($1, 10) }) else { return nil }
        return (basis, Self.raceDistances.map { Prediction(label: $0.label, time: riegel(basis, $0.km)) })
    }

    // MARK: Volume

    func distance(in interval: DateInterval) -> Double {
        runs.filter { interval.contains($0.date) }.map(\.distanceKm).reduce(0, +)
    }

    func runs(in interval: DateInterval) -> [Run] {
        runs.filter { interval.contains($0.date) }
    }

    static func week(offset: Int, from date: Date = .now) -> DateInterval {
        let calendar = Calendar.current
        let current = calendar.dateInterval(of: .weekOfYear, for: date)!
        let start = calendar.date(byAdding: .weekOfYear, value: offset, to: current.start)!
        return DateInterval(start: start, end: calendar.date(byAdding: .weekOfYear, value: 1, to: start)!)
    }

    /// Distance per week, oldest first, ending with the current week.
    func weeklyDistance(weeks: Int) -> [(weekStart: Date, km: Double)] {
        (0..<weeks).reversed().map { offset in
            let week = Self.week(offset: -offset)
            return (week.start, distance(in: week))
        }
    }
}
