import Foundation

enum RunningBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        let history = c.training.runs
        guard let last = history.runs.first else { return ["RUNNING: no runs yet."] }
        var line = "- Last run \(Fmt.day(last.date)): \(Fmt.km(last.distanceKm))"
        if let duration = last.duration { line += " in \(Fmt.clock(duration))" }
        if let pace = last.pace { line += " (\(Fmt.pace(pace)))" }
        if !last.records.isEmpty { line += " — new record: \(last.records.map(\.label).joined(separator: ", "))" }
        var lines = [
            "RUNNING",
            "- This week: \(Fmt.km(history.distance(in: RunHistory.week(offset: 0)))); last week: \(Fmt.km(history.distance(in: RunHistory.week(offset: -1))))",
            line,
        ]
        if c.goals.weeklyRunKm > 0 {
            lines.append("- Weekly distance goal: \(c.goals.weeklyRunKm) km")
        }
        return lines
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let history = c.training.runs
        let this = history.runs(in: c.week)
        let before = history.distance(in: c.previousWeek)
        guard !this.isEmpty || before > 0 else { return ["RUNNING: no runs."] }

        var lines = ["RUNNING"]
        lines.append("- Distance: \(Fmt.km(history.distance(in: c.week))) in \(this.count) runs (week before: \(Fmt.km(before)))")
        if c.goals.weeklyRunKm > 0 {
            lines.append("- Weekly distance goal: \(c.goals.weeklyRunKm) km")
        }
        for run in this.reversed() {
            var parts = [Fmt.km(run.distanceKm)]
            if let duration = run.duration { parts.append(Fmt.clock(duration)) }
            if let pace = run.pace { parts.append(Fmt.pace(pace)) }
            if let type = run.runType { parts.append(type.label.lowercased()) }
            if let hr = run.avgHeartRate { parts.append("avg HR \(hr)") }
            if let up = run.elevationGainM, up >= 1 { parts.append("+\(Int(up)) m") }
            let records = run.records.isEmpty ? "" : " — NEW RECORD: \(run.records.map(\.label).joined(separator: ", "))"
            lines.append("  - \(Fmt.day(run.date)): \(parts.joined(separator: ", "))\(records)")
        }
        if let predictions = history.predictions {
            lines.append("- Current race predictions: " + predictions.times.map { "\($0.race.label) \(Fmt.clock($0.time))" }.joined(separator: ", "))
        }
        return lines
    }
}
