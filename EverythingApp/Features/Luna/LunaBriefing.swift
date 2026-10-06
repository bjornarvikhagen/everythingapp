import Foundation

/// Turns the app's current state into a plain-text briefing for Luna. Everything Luna
/// says must come from here, so it includes enough detail to compare (per-exercise sets,
/// reps and weights; portfolio value at the last visit).
struct LunaBriefing {
    var now: Date = .now
    var entries: [LogEntry]
    var portfolio: PortfolioSnapshot?
    var steps: StepsSummary?
    var sleep: SleepSummary?
    var lastVisit: Date?
    var lastPortfolioTotal: Double?
    var previousMessage: String?
    var estimator: EnergyEstimator?
    var measuredToday: MeasuredEnergy?
    var healthRuns: [HealthRun] = []
    var topStories: [NewsStory] = []
    var marketStories: [NewsStory] = []

    var text: String {
        var lines: [String] = []
        lines.append("Now: \(LocalDateTime.describe(now)) (\(TimeZone.current.identifier)), \(partOfDay).")
        if let lastVisit {
            lines.append("Last visit: \(LocalDateTime.describe(lastVisit)) (\(ago(lastVisit)) ago).")
        } else {
            lines.append("Last visit: none, this is the first visit.")
        }
        if let previousMessage {
            lines.append("Your previous greeting (don't repeat it): \"\(previousMessage)\"")
        }

        lines.append("")
        lines += newsSection
        lines.append("")
        lines += portfolioSection
        lines.append("")
        lines += trainingSection
        lines.append("")
        lines += runningSection
        lines.append("")
        lines += bodySection
        lines.append("")
        lines += energySection
        return lines.joined(separator: "\n")
    }

    // MARK: Sections

    /// Markets first (that's the focus), then the FT's top stories, deduplicated. Numbered
    /// 1… in the prompt; Luna cites stories by that number.
    var numberedStories: [NewsStory] {
        let markets = Array(marketStories.prefix(6))
        let seen = Set(markets.map(\.id))
        return markets + topStories.prefix(8).filter { !seen.contains($0.id) }
    }

    private var newsSection: [String] {
        let stories = numberedStories
        guard !stories.isEmpty else { return ["NEWS: headlines unavailable right now."] }
        let marketCount = min(marketStories.count, 6)
        var lines = ["NEWS (Financial Times). Cite stories by number."]
        for (index, story) in stories.enumerated() {
            if index == 0 && marketCount > 0 { lines.append("- Markets:") }
            if index == marketCount { lines.append("- Top stories:") }
            let age = story.published.map { " (\(ago($0)) ago)" } ?? ""
            let summary = story.summary.isEmpty ? "" : " — \(story.summary)"
            lines.append("  [\(index + 1)] \(story.title)\(summary)\(age)")
        }
        return lines
    }

    private var portfolioSection: [String] {
        guard let p = portfolio else { return ["PORTFOLIO: not available."] }
        let money = { (v: Double) in Fmt.currency(v, code: p.currency) }
        let signed = { (v: Double) in Fmt.signedCurrency(v, code: p.currency) }
        var lines = ["PORTFOLIO (\(p.currency))"]
        lines.append("- Total: \(money(p.total))\(p.isEstimated ? " (intraday estimate)" : "") as of \(LocalDateTime.describe(p.asOf))")
        lines.append("- Today: \(signed(p.dayChange)) (\(Fmt.signedPercent(p.dayChangeFraction)))")
        if let last = lastPortfolioTotal, last > 0 {
            lines.append("- Since last visit: \(signed(p.total - last)) (\(Fmt.signedPercent(p.total / last - 1)))")
        }
        if let month = p.daily.first(where: { $0.date >= now.addingTimeInterval(-30 * 86_400) }), month.value > 0 {
            lines.append("- Last 30 days: \(signed(p.total - month.value)) (\(Fmt.signedPercent(p.total / month.value - 1)))")
        }
        if let invested = p.invested, let gain = p.totalReturn, invested > 0 {
            lines.append("- All-time return: \(signed(gain)) (\(Fmt.signedPercent(gain / invested))) on \(money(invested)) invested")
        }
        let movers = p.holdings.compactMap { h in h.dayChange.map { (h.name, $0) } }.sorted { $0.1 > $1.1 }
        if let best = movers.first, let worst = movers.last, movers.count > 1 {
            lines.append("- Best today: \(best.0) \(Fmt.signedPercent(best.1)); worst: \(worst.0) \(Fmt.signedPercent(worst.1))")
        }
        return lines
    }

    private var trainingSection: [String] {
        let workouts = entries.compactMap { entry -> (Date, Workout)? in
            guard case .workout(let w) = entry.payload else { return nil }
            return (entry.date, w)
        }
        guard !workouts.isEmpty else { return ["TRAINING: no workouts logged yet."] }

        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeek) ?? thisWeek
        let countThis = workouts.filter { $0.0 >= thisWeek }.count
        let countLast = workouts.filter { $0.0 >= lastWeek && $0.0 < thisWeek }.count

        var lines = ["TRAINING", "- Sessions this week: \(countThis); last week: \(countLast)"]
        lines.append("- Recent workouts, newest first:")
        for (date, workout) in workouts.prefix(6) {
            var parts = workout.exercises.map { e in
                "\(e.name) \(e.sets)x\(e.reps)" + (e.weightKg.map { " @\(Fmt.kg($0))" } ?? " bodyweight")
            }
            parts += workout.cardio.map { c in
                var text = c.activity
                if let km = c.distanceKm { text += " \(Fmt.km(km))" }
                if let t = c.duration { text += " in \(Fmt.duration(t))" }
                if let pace = c.paceSecondsPerKm { text += " (\(Fmt.pace(pace)))" }
                return text
            }
            let kcal = estimator.map { " (about \(Int($0.estimate(workout).kcal)) kcal)" } ?? ""
            lines.append("  - \(LocalDateTime.describe(date)) \"\(workout.title ?? "Workout")\"\(kcal): \(parts.joined(separator: "; "))")
        }
        return lines
    }

    private var runningSection: [String] {
        let history = RunHistory(entries: entries, healthRuns: healthRuns)
        guard let last = history.runs.first else { return ["RUNNING: no runs yet."] }
        var line = "- Last run \(Fmt.day(last.date)): \(Fmt.km(last.distanceKm))"
        if let duration = last.duration { line += " in \(Fmt.clock(duration))" }
        if let pace = last.pace { line += " (\(Fmt.pace(pace)))" }
        if !last.records.isEmpty { line += " — new record: \(last.records.joined(separator: ", "))" }
        return [
            "RUNNING",
            "- This week: \(Fmt.km(history.distance(in: RunHistory.week(offset: 0)))); last week: \(Fmt.km(history.distance(in: RunHistory.week(offset: -1))))",
            line,
        ]
    }

    private var bodySection: [String] {
        var lines = ["BODY & DAY"]

        let weights = entries.compactMap { entry -> (Date, Double)? in
            guard case .weight(let kg) = entry.payload else { return nil }
            return (entry.date, kg)
        }
        if !weights.isEmpty {
            // Real dates rather than "a week earlier": weigh-ins can be months apart.
            let recent = weights.prefix(5).map { "\(Fmt.kg($0.1)) on \(LocalDateTime.describe($0.0))" }
            lines.append("- Weigh-ins, newest first: " + recent.joined(separator: "; "))
        } else {
            lines.append("- Weight: not logged.")
        }

        let meals = entries.compactMap { entry -> Meal? in
            guard case .meal(let meal) = entry.payload, Calendar.current.isDate(entry.date, inSameDayAs: now) else { return nil }
            return meal
        }
        let goals = NutritionGoals.default
        if meals.isEmpty {
            lines.append("- Food today: nothing logged.")
        } else {
            let kcal = meals.reduce(0) { $0 + $1.kcal }
            let protein = meals.reduce(0) { $0 + $1.proteinG }
            let names = meals.flatMap { $0.items.map(\.name) }.joined(separator: ", ")
            lines.append("- Food today: \(kcal) of \(goals.kcal) kcal, protein \(Int(protein)) of \(Int(goals.proteinG)) g (\(names))")
        }

        if let steps {
            lines.append("- Steps today: \(Fmt.number(steps.today)) (goal \(Fmt.number(HealthStore.stepGoal)), 7-day average \(Fmt.number(steps.average)))")
        }
        if let sleep {
            if let night = sleep.lastNight {
                lines.append("- Sleep last night: \(Fmt.duration(night.asleep)) (\(Fmt.time(night.bedtime))–\(Fmt.time(night.wake))); 7-night average \(Fmt.duration(sleep.average))")
            } else {
                lines.append("- Sleep last night: no data.")
            }
        }

        let notes = entries.prefix(20).compactMap { entry -> String? in
            guard case .note(let text) = entry.payload else { return nil }
            return "\(Fmt.day(entry.date)): \(text)"
        }
        if !notes.isEmpty {
            lines.append("- Recent notes: " + notes.prefix(2).joined(separator: " | "))
        }
        return lines
    }

    private var energySection: [String] {
        guard let estimator else { return ["ENERGY: profile not set up, so no calorie estimates."] }
        let today = estimator.day(now, entries: entries, steps: steps?.today, measured: measuredToday)
        let balance = today.balance < 0 ? "\(Int(-today.balance)) kcal deficit" : "\(Int(today.balance)) kcal surplus"
        return [
            "ENERGY (estimates)",
            today.isMeasured
                ? "- Burned so far today (Apple Watch): \(Int(today.burned)) kcal (resting \(Int(today.resting)), active \(Int(today.active)))"
                : "- Burned so far today (estimate): \(Int(today.burned)) kcal (resting \(Int(today.resting)), steps \(Int(today.steps)), training \(Int(today.training)))",
            "- Eaten today: \(today.eaten) kcal, so a \(balance) so far",
            "- Resting burn: \(Int(estimator.bmr)) kcal/day at \(Fmt.kg(estimator.weightKg))",
        ]
    }

    // MARK: Helpers

    private var partOfDay: String {
        switch Calendar.current.component(.hour, from: now) {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "night"
        }
    }

    private func ago(_ date: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 48 * 60 { return "\(minutes / 60) h" }
        return "\(minutes / 1440) days"
    }
}
