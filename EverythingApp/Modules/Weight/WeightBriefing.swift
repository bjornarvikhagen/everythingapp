import Foundation

enum WeightBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    private static func weighIns(_ c: BriefingContext) -> [(Date, Double)] {
        c.entries.compactMap { entry -> (Date, Double)? in
            guard case .weight(let kg) = entry.payload else { return nil }
            return (entry.date, kg)
        }
    }

    static func daily(_ c: BriefingContext) -> [String] {
        let weights = weighIns(c)
        guard !weights.isEmpty else { return ["WEIGHT: not logged."] }
        // Real dates rather than "a week earlier": weigh-ins can be months apart.
        let recent = weights.prefix(5).map { "\(Fmt.kg($0.1)) on \(LocalDateTime.describe($0.0))" }
        return ["WEIGHT", "- Weigh-ins, newest first: " + recent.joined(separator: "; ")]
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let inWeek = weighIns(c).filter { c.week.contains($0.0) }.sorted { $0.0 < $1.0 }
        guard let first = inWeek.first, let last = inWeek.last else { return ["WEIGHT: no weigh-ins this week."] }
        return ["WEIGHT", inWeek.count > 1
            ? "- \(Fmt.kg(first.1)) on \(Fmt.day(first.0)) → \(Fmt.kg(last.1)) on \(Fmt.day(last.0)) (\(inWeek.count) weigh-ins)"
            : "- \(Fmt.kg(first.1)) on \(Fmt.day(first.0))"]
    }
}
