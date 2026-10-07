import Foundation

enum ConsistencyBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }, weekly: { weekly($0) }) }

    static func daily(_ c: BriefingContext) -> [String] {
        let calendar = c.training.calendar
        guard !calendar.days.isEmpty else { return [] }
        let lastWeek = DateInterval(start: c.now.addingTimeInterval(-7 * 86_400), end: c.now)
        return [
            "CONSISTENCY",
            "- Trained \(calendar.activeDays(in: lastWeek)) of the last 7 days; weekly streak (\(ConsistencyModule.streakDays)+ days a week): \(calendar.weekStreak(minDays: ConsistencyModule.streakDays, now: c.now)) weeks",
        ]
    }

    static func weekly(_ c: BriefingContext) -> [String] {
        let calendar = c.training.calendar
        guard !calendar.days.isEmpty else { return [] }
        return [
            "CONSISTENCY",
            "- Training days: \(calendar.activeDays(in: c.week)) (week before: \(calendar.activeDays(in: c.previousWeek)))",
            "- Weekly streak: \(calendar.weekStreak(minDays: ConsistencyModule.streakDays, now: c.week.end.addingTimeInterval(-1))) weeks; longest ever \(calendar.longestWeekStreak(minDays: ConsistencyModule.streakDays, now: c.now))",
        ]
    }
}
