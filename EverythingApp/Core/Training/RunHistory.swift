import Foundation

enum RaceDistance: String, CaseIterable, Codable, Identifiable {
    case fiveK, tenK, half, marathon

    var id: String { rawValue }

    var km: Double {
        switch self {
        case .fiveK: 5
        case .tenK: 10
        case .half: 21.0975
        case .marathon: 42.195
        }
    }

    var label: String {
        switch self {
        case .fiveK: "5K"
        case .tenK: "10K"
        case .half: "Half marathon"
        case .marathon: "Marathon"
        }
    }
}

/// A record a run can set.
enum RunRecord: Hashable, Identifiable {
    case distance(RaceDistance)
    case longest
    case fastestPace

    var id: String { label }

    var label: String {
        switch self {
        case .distance(let race): race.label
        case .longest: "Longest run"
        case .fastestPace: "Fastest pace"
        }
    }

    /// Short text for badges: "5K PR", "Longest run".
    var badge: String {
        if case .distance(let race) = self { "\(race.label) PR" } else { label }
    }
}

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
    var effort: Int? = nil
    var painLevel: Int? = nil
    var painArea: String? = nil
    let source: Source
    /// Records this run set when it happened.
    var records: [RunRecord] = []
    /// The log entry and cardio session behind this run, also when it was merged into a
    /// watch run, so records can be traced back to what was logged.
    var loggedEntry: LogEntry? = nil
    var loggedSessionID: String? = nil

    var pace: Double? { duration.map { $0 / distanceKm } }
}

/// All runs, merged and analysed: records, weekly distance and race predictions.
///
/// Health only gives a run's totals (no splits), so a distance record comes from runs of
/// about that distance (−2 % to +10 %), timed at the exact distance from their average pace.
struct RunHistory {
    struct Record: Identifiable {
        let kind: RunRecord
        /// Time at the exact distance for distance records; nil for longest / fastest pace.
        let time: TimeInterval?
        let run: Run
        var id: String { kind.id }
    }

    struct Prediction: Identifiable {
        let race: RaceDistance
        let time: TimeInterval
        var id: String { race.label }
    }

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
        var merged: Set<Int> = []
        for entry in entries {
            guard case .workout(let workout) = entry.payload else { continue }
            for session in workout.cardio where session.activity == .run {
                guard let km = session.distanceKm, km > 0 else { continue }
                let run = Run(
                    id: session.id.uuidString, date: entry.date, distanceKm: km, duration: session.duration,
                    avgHeartRate: session.avgHeartRate, maxHeartRate: session.maxHeartRate,
                    elevationGainM: session.elevationGainM, runType: session.runType,
                    effort: session.effort, painLevel: session.painLevel, painArea: session.painArea, source: .logged(entry),
                    loggedEntry: entry, loggedSessionID: session.id.uuidString
                )
                // The same run logged by hand and recorded by a watch: keep the watch's
                // numbers, but carry over the type and feel the user gave it. Each watch run
                // takes at most one logged run.
                if let index = health.indices.first(where: { !merged.contains($0) && Self.isSameRun(health[$0], run) }) {
                    merged.insert(index)
                    let watch = health[index]
                    health[index] = Run(
                        id: watch.id, date: watch.date, distanceKm: watch.distanceKm, duration: watch.duration,
                        avgHeartRate: watch.avgHeartRate ?? run.avgHeartRate, maxHeartRate: watch.maxHeartRate ?? run.maxHeartRate,
                        elevationGainM: watch.elevationGainM ?? run.elevationGainM, runType: run.runType,
                        effort: run.effort, painLevel: run.painLevel, painArea: run.painArea, source: watch.source,
                        loggedEntry: entry, loggedSessionID: run.loggedSessionID
                    )
                } else {
                    logged.append(run)
                }
            }
        }

        runs = Self.markRecords((health + logged).sorted { $0.date < $1.date }).reversed()
        records = Self.records(runs)
    }

    private static func isSameRun(_ a: Run, _ b: Run) -> Bool {
        abs(a.date.timeIntervalSince(b.date)) < 3 * 3600 && abs(a.distanceKm - b.distanceKm) <= max(a.distanceKm, b.distanceKm) * 0.15
    }

    private static func qualifies(_ run: Run, for km: Double) -> Bool {
        run.distanceKm >= km * 0.98 && run.distanceKm <= km * 1.10 && run.pace != nil
    }

    /// Walks the runs oldest first and labels each record as it's set.
    private static func markRecords(_ chronological: [Run]) -> [Run] {
        var bestTimes: [RaceDistance: TimeInterval] = [:]
        var longest = 0.0
        var fastestPace = Double.infinity
        return chronological.map { run in
            var run = run
            for race in RaceDistance.allCases where qualifies(run, for: race.km) {
                let time = run.pace! * race.km
                if time < bestTimes[race, default: .infinity] {
                    bestTimes[race] = time
                    run.records.append(.distance(race))
                }
            }
            if run.distanceKm > longest {
                if longest > 0 { run.records.append(.longest) }
                longest = run.distanceKm
            }
            if let pace = run.pace, run.distanceKm >= 3, pace < fastestPace {
                if fastestPace < .infinity { run.records.append(.fastestPace) }
                fastestPace = pace
            }
            return run
        }
    }

    // MARK: Records

    /// Current best per record, worked out once (views read it every render).
    let records: [Record]

    private static func records(_ runs: [Run]) -> [Record] {
        var result: [Record] = RaceDistance.allCases.compactMap { race in
            runs.filter { Self.qualifies($0, for: race.km) }
                .min { $0.pace! < $1.pace! }
                .map { Record(kind: .distance(race), time: $0.pace! * race.km, run: $0) }
        }
        if let longest = runs.max(by: { $0.distanceKm < $1.distanceKm }) {
            result.append(Record(kind: .longest, time: nil, run: longest))
        }
        if let fastest = runs.filter({ $0.distanceKm >= 3 && $0.pace != nil }).min(by: { $0.pace! < $1.pace! }) {
            result.append(Record(kind: .fastestPace, time: nil, run: fastest))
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
        return (basis, RaceDistance.allCases.map { Prediction(race: $0, time: riegel(basis, $0.km)) })
    }

    // MARK: Volume

    func distance(in interval: DateInterval) -> Double {
        runs.filter { interval.contains($0.date) }.map(\.distanceKm).reduce(0, +)
    }

    func runs(in interval: DateInterval) -> [Run] {
        runs.filter { interval.contains($0.date) }
    }

    /// Distance per week, oldest first, ending with the current week.
    func weeklyDistance(weeks: Int) -> [(weekStart: Date, km: Double)] {
        (0..<weeks).reversed().map { offset in
            let week = TrainingCalendar.week(offset: -offset)
            return (week.start, distance(in: week))
        }
    }
}
