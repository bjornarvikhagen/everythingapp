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
        if let next = plan.nextSession(runs: c.training.runs.runs, now: c.now) {
            let when = Calendar.current.isDate(next.date, inSameDayAs: c.now) ? "Today" : "Next (planned for \(Fmt.day(next.date)), any day this week is fine)"
            lines.append("- \(when): \(next.title), \(next.details)")
        }
        if let week = plan.week(containing: c.now) {
            lines.append("- This week: " + summary(week, statuses, ran: plan.runKm(in: week, runs: c.training.runs.runs, now: c.now)))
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
            "- Week focus: \(week.focus). " + summary(week, statuses, ran: plan.runKm(in: week, runs: c.training.runs.runs, now: c.now)),
        ]
    }

    /// "2 of 3 sessions done, 1 missed; 11 km run of 16 km planned"
    private static func summary(_ week: TrainingPlan.Week, _ statuses: [TrainingPlan.Session.ID: TrainingPlan.Status], ran: Double) -> String {
        var done = 0, missed = 0
        for session in week.sessions {
            switch statuses[session.id] {
            case .done: done += 1
            case .missed: missed += 1
            default: break
            }
        }
        var text = "\(done) of \(week.sessions.count) sessions done"
        if missed > 0 { text += ", \(missed) missed" }
        return text + "; \(Fmt.km(ran)) run of \(Fmt.km(week.plannedKm)) planned"
    }
}
