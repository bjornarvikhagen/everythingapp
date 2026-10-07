import Foundation

enum PlanBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        guard let plan = c.plan, !plan.isFinished else { return [] }
        let statuses = plan.statuses(runs: c.training.runs.runs, now: c.now)
        var lines = [
            "TRAINING PLAN",
            "- Goal: \(plan.goal.label) on \(Fmt.day(plan.goal.raceDate)) (\(plan.daysToRace(now: c.now)) days away)",
        ]
        if let next = plan.nextSession(now: c.now) {
            let when = Calendar.current.isDate(next.date, inSameDayAs: c.now) ? "Today" : "Next, \(Fmt.day(next.date))"
            let done = if case .done = statuses[next.id] { " (already done)" } else { "" }
            lines.append("- \(when): \(next.title), \(next.details)\(done)")
        }
        if let week = plan.week(containing: c.now) {
            lines.append("- This week: " + summary(week, statuses))
        }
        let missed = plan.missedSinceRevision(runs: c.training.runs.runs, now: c.now)
        if missed > 0 { lines.append("- Missed sessions since the plan was last adjusted: \(missed)") }
        return lines
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        guard let plan = c.plan, let week = plan.week(containing: c.week.start) else { return [] }
        let statuses = plan.statuses(runs: c.training.runs.runs, now: c.now)
        return [
            "TRAINING PLAN (\(plan.goal.label) on \(Fmt.day(plan.goal.raceDate)))",
            "- Week focus: \(week.focus). " + summary(week, statuses),
        ]
    }

    /// "2 of 3 sessions done, 1 missed; 11 of 16 km"
    private static func summary(_ week: TrainingPlan.Week, _ statuses: [TrainingPlan.Session.ID: TrainingPlan.Status]) -> String {
        var done = 0, missed = 0, km = 0.0
        for session in week.sessions {
            switch statuses[session.id] {
            case .done(let distance): done += 1; km += distance
            case .missed: missed += 1
            default: break
            }
        }
        var text = "\(done) of \(week.sessions.count) sessions done"
        if missed > 0 { text += ", \(missed) missed" }
        return text + "; \(Fmt.km(km)) of \(Fmt.km(week.plannedKm)) planned"
    }
}
