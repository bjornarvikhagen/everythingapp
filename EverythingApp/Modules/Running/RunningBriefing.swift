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
            "- This week: \(Fmt.km(history.distance(in: TrainingCalendar.week(offset: 0)))); last week: \(Fmt.km(history.distance(in: TrainingCalendar.week(offset: -1))))",
            line,
        ]
        if let feel = Fmt.feel(effort: last.effort, painLevel: last.painLevel, painArea: last.painArea) {
            lines.append("- How the last run felt: \(feel)")
        }
        if c.goals.weeklyRunKm > 0 {
            lines.append("- Weekly distance goal: \(c.goals.weeklyRunKm) km")
        }
        lines += loadLines(c)
        return lines
    }

    /// Injury guard: load ratio and pain. Luna should bring it up when it's a warning.
    static func loadLines(_ c: BriefingContext) -> [String] {
        let load = c.training.load(now: c.now)
        var line = "- Training load: last 7 days \(Fmt.km(load.acuteKm)) vs usual week \(Fmt.km(load.chronicKm))"
        if let ratio = load.ratio { line += " (ratio \(ratio.formatted(.number.precision(.fractionLength(2)))))" }
        line += " — \(load.status.label)\(load.status.isWarning ? " (WARNING: injury risk, suggest easing off)" : "")"
        var lines = [line]
        for pain in load.recentPain {
            lines.append("- Pain logged: \(pain.label) after \(Fmt.km(pain.run.distanceKm)) on \(Fmt.day(pain.run.date))")
        }
        if let pattern = load.pattern { lines.append("- Pain pattern: \(pattern.label)") }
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
            if let feel = Fmt.feel(effort: run.effort, painLevel: run.painLevel, painArea: run.painArea) { parts.append(feel) }
            let records = run.records.isEmpty ? "" : " — NEW RECORD: \(run.records.map(\.label).joined(separator: ", "))"
            lines.append("  - \(Fmt.day(run.date)): \(parts.joined(separator: ", "))\(records)")
        }
        if let predictions = history.predictions {
            lines.append("- Current race predictions: " + predictions.times.map { "\($0.race.label) \(Fmt.clock($0.time))" }.joined(separator: ", "))
        }
        lines += loadLines(c)
        return lines
    }
}
