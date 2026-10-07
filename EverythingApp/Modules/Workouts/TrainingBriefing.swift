import Foundation

enum TrainingBriefing {
    static var module: ModuleBriefing {
        ModuleBriefing(
            daily: { daily($0) + strengthDaily($0) + consistencyDaily($0) },
            weekly: { weekly($0) + strengthWeekly($0) + consistencyWeekly($0) }
        )
    }

    private static func workouts(_ c: BriefingContext, in interval: DateInterval? = nil) -> [(Date, Workout)] {
        c.entries.compactMap { entry -> (Date, Workout)? in
            guard case .workout(let w) = entry.payload else { return nil }
            if let interval, !interval.contains(entry.date) { return nil }
            return (entry.date, w)
        }
    }

    static func daily(_ c: BriefingContext) -> [String] {
        let workouts = workouts(c)
        guard !workouts.isEmpty else { return ["TRAINING: no workouts logged yet."] }

        let countThis = workouts.filter { RunHistory.week(offset: 0).contains($0.0) }.count
        let countLast = workouts.filter { RunHistory.week(offset: -1).contains($0.0) }.count

        var lines = ["TRAINING", "- Sessions this week: \(countThis); last week: \(countLast)"]
        lines.append("- Recent workouts, newest first:")
        for (date, workout) in workouts.prefix(6) {
            var parts = workout.exercises.map { e in
                "\(e.name) \(e.sets)x\(e.reps)" + (e.weightKg.map { " @\(Fmt.kg($0))" } ?? " bodyweight")
            }
            parts += workout.cardio.map { session in
                var text = session.activity.label
                if let km = session.distanceKm { text += " \(Fmt.km(km))" }
                if let t = session.duration { text += " in \(Fmt.duration(t))" }
                if let pace = session.paceSecondsPerKm { text += " (\(Fmt.pace(pace)))" }
                return text
            }
            let kcal = c.estimator.map { " (about \(Int($0.estimate(workout).kcal)) kcal)" } ?? ""
            lines.append("  - \(LocalDateTime.describe(date)) \"\(workout.title ?? "Workout")\"\(kcal): \(parts.joined(separator: "; "))")
        }
        return lines
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let this = workouts(c, in: c.week)
        let last = workouts(c, in: c.previousWeek)
        guard !this.isEmpty || !last.isEmpty else { return ["TRAINING: nothing logged."] }

        func km(_ list: [(Date, Workout)]) -> Double {
            list.flatMap(\.1.cardio).compactMap(\.distanceKm).reduce(0, +)
        }
        func volume(_ list: [(Date, Workout)]) -> Double {
            list.map(\.1.totalVolumeKg).reduce(0, +)
        }

        var lines = ["TRAINING"]
        lines.append("- Sessions: \(this.count) (week before: \(last.count))")
        lines.append("- Lifting volume: \(Fmt.kg(volume(this))) (week before: \(Fmt.kg(volume(last))))")
        lines.append("- Logged cardio distance (runs included): \(Fmt.km(km(this))) (week before: \(Fmt.km(km(last))))")
        for (date, workout) in this.reversed() {
            lines.append("  - \(Fmt.day(date)): \(workout.title ?? "Workout"): \(workout.summary)")
        }
        return lines
    }

    // MARK: Strength (wins, goals, next targets)

    private static func describe(_ wins: [LiftWin]) -> String {
        wins.map { "\($0.title) (\($0.value))" }.joined(separator: "; ")
    }

    private static func goalLines(_ c: BriefingContext) -> [String] {
        c.goals.strength.map { goal in
            let progress = StrengthCoach.progress(of: goal, history: c.training.exercise(goal.exerciseKey), now: c.now)
            var parts = ["\(goal.exercise) \(goal.target)"]
            if let deadline = goal.deadline { parts.append("by \(Fmt.day(deadline))") }
            if let achieved = progress.achievedAt {
                parts.append("ACHIEVED \(Fmt.day(achieved))")
            } else {
                parts.append("\(Int(progress.fraction * 100)) % of the way")
                if let onTrack = progress.onTrack { parts.append(onTrack ? "on track" : "behind schedule") }
                if let best = progress.best { parts.append("best since set \(best)") }
            }
            return "  - " + parts.joined(separator: ", ")
        }
    }

    static func strengthDaily(_ c: BriefingContext) -> [String] {
        guard !c.training.exercises.isEmpty else { return [] }
        var lines = ["STRENGTH", "- Lifting week streak: \(c.training.calendar.liftingWeekStreak(now: c.now)) weeks"]
        let recent = LiftWin.headlines(c.training.wins).filter { $0.date >= c.now.addingTimeInterval(-7 * 86_400) }
        if !recent.isEmpty {
            lines.append("- Wins in the last 7 days: " + describe(recent))
        }
        if !c.goals.strength.isEmpty {
            lines.append("- Goals:")
            lines += goalLines(c)
        }
        let next = StrengthCoach.nextSessions(c.training.exercises, now: c.now).prefix(4)
        if !next.isEmpty {
            lines.append("- Next-session targets: " + next.map { "\($0.exercise) \($0.target)" }.joined(separator: "; "))
        }
        return lines
    }

    static func strengthWeekly(_ c: BriefingContext) -> [String] {
        let wins = LiftWin.headlines(c.training.wins).filter { c.week.contains($0.date) }
        guard !wins.isEmpty || !c.goals.strength.isEmpty else { return [] }
        var lines = ["STRENGTH"]
        if !wins.isEmpty {
            lines.append("- Lifting wins this week (records and milestones): " + describe(wins))
        }
        if !c.goals.strength.isEmpty {
            lines.append("- Goals:")
            lines += goalLines(c)
        }
        return lines
    }

    // MARK: Consistency (training days across runs, gym and other cardio)

    static func consistencyDaily(_ c: BriefingContext) -> [String] {
        let calendar = c.training.calendar
        guard !calendar.days.isEmpty else { return [] }
        let lastWeek = DateInterval(start: c.now.addingTimeInterval(-7 * 86_400), end: c.now)
        return [
            "CONSISTENCY",
            "- Trained \(calendar.activeDays(in: lastWeek)) of the last 7 days; weekly streak (\(TrainingCalendar.streakDays)+ days a week): \(calendar.weekStreak(minDays: TrainingCalendar.streakDays, now: c.now)) weeks",
        ]
    }

    static func consistencyWeekly(_ c: BriefingContext) -> [String] {
        let calendar = c.training.calendar
        guard !calendar.days.isEmpty else { return [] }
        return [
            "CONSISTENCY",
            "- Training days: \(calendar.activeDays(in: c.week)) (week before: \(calendar.activeDays(in: c.previousWeek)))",
            "- Weekly streak: \(calendar.weekStreak(minDays: TrainingCalendar.streakDays, now: c.week.end.addingTimeInterval(-1))) weeks; longest ever \(calendar.longestWeekStreak(minDays: TrainingCalendar.streakDays, now: c.now))",
        ]
    }
}
