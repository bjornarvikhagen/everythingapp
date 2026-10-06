import Foundation

/// The numbers behind a weekly review: one week, compared with the week before.
struct WeeklyBriefing {
    let week: DateInterval
    let entries: [LogEntry]
    let exercises: [ExerciseHistory]
    let portfolio: PortfolioSnapshot?
    let health: HealthStore
    let estimator: EnergyEstimator?

    private var previousWeek: DateInterval {
        let start = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: week.start)!
        return DateInterval(start: start, end: week.start)
    }

    var text: String {
        var lines = [
            "Week: \(LocalDateTime.describe(week.start)) to \(LocalDateTime.describe(week.end))",
            "",
        ]
        lines += training
        lines.append("")
        lines += running
        lines.append("")
        lines += body
        lines.append("")
        lines += energy
        lines.append("")
        lines += money
        return lines.joined(separator: "\n")
    }

    // MARK: Sections

    private func workouts(in interval: DateInterval) -> [(Date, Workout)] {
        entries.compactMap { entry -> (Date, Workout)? in
            guard case .workout(let w) = entry.payload, interval.contains(entry.date) else { return nil }
            return (entry.date, w)
        }
    }

    private var training: [String] {
        let this = workouts(in: week)
        let last = workouts(in: previousWeek)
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
        let records = exercises.flatMap { history in
            history.sessions.filter { $0.isRecord && week.contains($0.date) && history.sessions.count > 1 }
                .map { "\(history.name) \($0.weightKg.map(Fmt.kg) ?? "\($0.reps) reps")" }
        }
        if !records.isEmpty {
            lines.append("- New personal bests: " + records.joined(separator: "; "))
        }
        return lines
    }

    /// Logged runs plus Apple Health running workouts.
    private var running: [String] {
        let history = RunHistory(entries: entries, healthRuns: health.runs)
        let this = history.runs(in: week)
        let before = history.distance(in: previousWeek)
        guard !this.isEmpty || before > 0 else { return ["RUNNING: no runs."] }

        var lines = ["RUNNING"]
        lines.append("- Distance: \(Fmt.km(history.distance(in: week))) in \(this.count) runs (week before: \(Fmt.km(before)))")
        for run in this.reversed() {
            var parts = [Fmt.km(run.distanceKm)]
            if let duration = run.duration { parts.append(Fmt.clock(duration)) }
            if let pace = run.pace { parts.append(Fmt.pace(pace)) }
            if let type = run.runType { parts.append(type.label.lowercased()) }
            if let hr = run.avgHeartRate { parts.append("avg HR \(hr)") }
            if let up = run.elevationGainM, up >= 1 { parts.append("+\(Int(up)) m") }
            let records = run.records.isEmpty ? "" : " — NEW RECORD: \(run.records.joined(separator: ", "))"
            lines.append("  - \(Fmt.day(run.date)): \(parts.joined(separator: ", "))\(records)")
        }
        if let predictions = history.predictions {
            lines.append("- Current race predictions: " + predictions.times.map { "\($0.label) \(Fmt.clock($0.time))" }.joined(separator: ", "))
        }
        return lines
    }

    private var body: [String] {
        let weighIns = entries.compactMap { entry -> (Date, Double)? in
            guard case .weight(let kg) = entry.payload, week.contains(entry.date) else { return nil }
            return (entry.date, kg)
        }.sorted { $0.0 < $1.0 }
        var lines = ["BODY"]
        if let first = weighIns.first, let last = weighIns.last {
            lines.append(weighIns.count > 1
                ? "- Weight: \(Fmt.kg(first.1)) on \(Fmt.day(first.0)) → \(Fmt.kg(last.1)) on \(Fmt.day(last.0)) (\(weighIns.count) weigh-ins)"
                : "- Weight: \(Fmt.kg(first.1)) on \(Fmt.day(first.0))")
        } else {
            lines.append("- Weight: no weigh-ins this week.")
        }

        let steps = (health.steps?.days ?? []).filter { week.contains($0.date) }
        if !steps.isEmpty {
            lines.append("- Steps: \(Fmt.number(steps.map(\.count).reduce(0, +) / steps.count)) a day on average")
        }
        let nights = (health.sleep?.nights ?? []).filter { week.contains($0.wake) }
        if !nights.isEmpty {
            let average = nights.map(\.asleep).reduce(0, +) / Double(nights.count)
            lines.append("- Sleep: \(Fmt.duration(average)) a night on average (\(nights.count) nights)")
        }
        return lines
    }

    private var energy: [String] {
        let calendar = Calendar.current
        let mealDays = Set(entries.compactMap { entry -> Date? in
            guard case .meal = entry.payload, week.contains(entry.date) else { return nil }
            return calendar.startOfDay(for: entry.date)
        })
        guard !mealDays.isEmpty else { return ["FOOD & ENERGY: no meals logged."] }

        var lines = ["FOOD & ENERGY (days with meals logged: \(mealDays.count))"]
        let stepsByDay = Dictionary((health.steps?.days ?? []).map { (calendar.startOfDay(for: $0.date), $0.count) }, uniquingKeysWith: +)
        var eaten = 0.0, burned = 0.0, measured = 0
        for day in mealDays {
            let measurement = health.measuredEnergy(on: day)
            if let estimator {
                let energy = estimator.day(day, entries: entries, steps: stepsByDay[day], measured: measurement)
                burned += energy.burned
                if energy.isMeasured { measured += 1 }
            }
            eaten += Double(entries.filter { calendar.isDate($0.date, inSameDayAs: day) }.compactMap { entry -> Int? in
                guard case .meal(let meal) = entry.payload else { return nil }
                return meal.kcal
            }.reduce(0, +))
        }
        let days = Double(mealDays.count)
        lines.append("- Eaten: \(Int(eaten / days)) kcal a day on average")
        if estimator != nil {
            lines.append("- Burned: \(Int(burned / days)) kcal a day on average (\(measured) of \(mealDays.count) days measured by Apple Watch, the rest estimated)")
        }
        return lines
    }

    private var money: [String] {
        guard let portfolio else { return ["PORTFOLIO: not available."] }
        let points = portfolio.daily.filter { $0.date >= week.start && $0.date <= week.end }
        guard let first = points.first, let last = points.last, first.value > 0 else { return ["PORTFOLIO: no data for this week."] }
        let change = last.value - first.value
        return [
            "PORTFOLIO (\(portfolio.currency))",
            "- \(Fmt.currency(first.value, code: portfolio.currency)) → \(Fmt.currency(last.value, code: portfolio.currency)): \(Fmt.signedCurrency(change, code: portfolio.currency)) (\(Fmt.signedPercent(change / first.value)))",
        ]
    }
}
