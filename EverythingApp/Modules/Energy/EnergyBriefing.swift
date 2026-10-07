import Foundation

enum EnergyBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        var lines = ["FOOD & ENERGY"]
        let meals = c.entries.compactMap { entry -> Meal? in
            guard case .meal(let meal) = entry.payload, Calendar.current.isDate(entry.date, inSameDayAs: c.now) else { return nil }
            return meal
        }
        if meals.isEmpty {
            lines.append("- Food today: nothing logged.")
        } else {
            let kcal = meals.reduce(0) { $0 + $1.kcal }
            let protein = meals.reduce(0) { $0 + $1.proteinG }
            let names = meals.flatMap { $0.items.map(\.name) }.joined(separator: ", ")
            lines.append("- Food today: \(kcal) of \(c.goals.kcal) kcal, protein \(Int(protein)) of \(c.goals.proteinG) g (\(names))")
        }

        guard let estimator = c.estimator else {
            lines.append("- Calories burned: profile not set up, so no estimates.")
            return lines
        }
        let today = estimator.day(c.now, entries: c.entries, steps: c.steps?.today, measured: c.health.measuredEnergy(on: c.now))
        let balance = today.balance < 0 ? "\(Int(-today.balance)) kcal deficit" : "\(Int(today.balance)) kcal surplus"
        lines.append(today.isMeasured
            ? "- Burned so far today (Apple Watch): \(Int(today.burned)) kcal (resting \(Int(today.resting)), active \(Int(today.active)))"
            : "- Burned so far today (estimate): \(Int(today.burned)) kcal (resting \(Int(today.resting)), steps \(Int(today.steps)), training \(Int(today.training)))")
        lines.append("- Balance so far: \(balance)")
        lines.append("- Resting burn: \(Int(estimator.bmr)) kcal/day at \(Fmt.kg(estimator.weightKg))")
        return lines
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let calendar = Calendar.current
        let mealDays = Set(c.entries.compactMap { entry -> Date? in
            guard case .meal = entry.payload, c.week.contains(entry.date) else { return nil }
            return calendar.startOfDay(for: entry.date)
        })
        guard !mealDays.isEmpty else { return ["FOOD & ENERGY: no meals logged."] }

        var lines = ["FOOD & ENERGY (days with meals logged: \(mealDays.count); goal \(c.goals.kcal) kcal, \(c.goals.proteinG) g protein a day)"]
        let stepsByDay = Dictionary((c.steps?.days ?? []).map { (calendar.startOfDay(for: $0.date), $0.count) }, uniquingKeysWith: +)
        var eaten = 0.0, burned = 0.0, measured = 0
        for day in mealDays {
            if let estimator = c.estimator {
                let energy = estimator.day(day, entries: c.entries, steps: stepsByDay[day], measured: c.health.measuredEnergy(on: day))
                burned += energy.burned
                if energy.isMeasured { measured += 1 }
            }
            eaten += Double(c.entries.filter { calendar.isDate($0.date, inSameDayAs: day) }.compactMap { entry -> Int? in
                guard case .meal(let meal) = entry.payload else { return nil }
                return meal.kcal
            }.reduce(0, +))
        }
        let days = Double(mealDays.count)
        lines.append("- Eaten: \(Int(eaten / days)) kcal a day on average")
        if c.estimator != nil {
            lines.append("- Burned: \(Int(burned / days)) kcal a day on average (\(measured) of \(mealDays.count) days measured by Apple Watch, the rest estimated)")
        }
        return lines
    }
}
