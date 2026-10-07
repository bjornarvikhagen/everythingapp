import Foundation

enum StepsBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        guard let steps = c.steps else { return [] }
        return ["STEPS", "- Today: \(Fmt.number(steps.today)) (goal \(Fmt.number(c.goals.steps)), 7-day average \(Fmt.number(steps.average)))"]
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let days = (c.steps?.history ?? []).filter { c.week.contains($0.date) }
        guard !days.isEmpty else { return [] }
        return ["STEPS", "- \(Fmt.number(days.map(\.count).reduce(0, +) / days.count)) a day on average (goal \(Fmt.number(c.goals.steps)))"]
    }
}
