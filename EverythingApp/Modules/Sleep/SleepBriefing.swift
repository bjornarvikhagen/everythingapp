import Foundation

enum SleepBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        guard let sleep = c.sleep else { return [] }
        guard let night = sleep.lastNight else { return ["SLEEP: no data for last night."] }
        return ["SLEEP", "- Last night: \(Fmt.duration(night.asleep)) (\(Fmt.time(night.bedtime))–\(Fmt.time(night.wake))); 7-night average \(Fmt.duration(sleep.average))"]
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let nights = (c.sleep?.nights ?? []).filter { c.week.contains($0.wake) }
        guard !nights.isEmpty else { return [] }
        let average = nights.map(\.asleep).reduce(0, +) / Double(nights.count)
        return ["SLEEP", "- \(Fmt.duration(average)) a night on average (\(nights.count) nights)"]
    }
}
