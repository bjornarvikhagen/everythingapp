import Foundation

enum TrainingBriefing {
    static var module: ModuleBriefing {
        ModuleBriefing(daily: { daily($0) + consistencyDaily($0) }, weekly: { weekly($0) + consistencyWeekly($0) })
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
        let records = c.training.exercises.flatMap { history in
            history.sessions.filter { $0.isRecord && c.week.contains($0.date) && history.sessions.count > 1 }
                .map { "\(history.name) \($0.weightKg.map(Fmt.kg) ?? "\($0.reps) reps")" }
        }
        if !records.isEmpty {
            lines.append("- New personal bests: " + records.joined(separator: "; "))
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
