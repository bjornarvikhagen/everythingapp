import Foundation

/// Which days had training, for the consistency heatmap and streaks. Runs come from
/// `RunHistory` (logged and watch), strength and other cardio from the log.
struct TrainingCalendar {
    struct Day: Equatable {
        var runKm: Double = 0
        var strength = false
        /// Rides, swims, walks and other logged cardio.
        var otherCardio = false

        var isActive: Bool { runKm > 0 || strength || otherCardio }
    }

    /// Weeks start on Monday, whatever the locale says.
    static let calendar: Calendar = {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }()

    /// A week counts towards the streak with this many training days.
    static let streakDays = 2

    /// Keyed by start of day.
    let days: [Date: Day]
    /// Active and lifting days per week, keyed by Monday, so streaks look weeks up instead
    /// of scanning every day.
    private let weeks: [Date: (active: Int, strength: Int)]

    init(entries: [LogEntry], runs: [Run]) {
        let calendar = Self.calendar
        var days: [Date: Day] = [:]
        for run in runs {
            days[calendar.startOfDay(for: run.date), default: Day()].runKm += run.distanceKm
        }
        for entry in entries {
            guard case .workout(let workout) = entry.payload else { continue }
            let day = calendar.startOfDay(for: entry.date)
            if !workout.exercises.isEmpty {
                days[day, default: Day()].strength = true
            }
            if workout.cardio.contains(where: { $0.activity != .run }) {
                days[day, default: Day()].otherCardio = true
            }
        }
        self.days = days

        var weeks: [Date: (active: Int, strength: Int)] = [:]
        for (date, day) in days {
            let week = Self.weekStart(from: date)
            if day.isActive { weeks[week, default: (active: 0, strength: 0)].active += 1 }
            if day.strength { weeks[week, default: (active: 0, strength: 0)].strength += 1 }
        }
        self.weeks = weeks
    }

    func day(_ date: Date) -> Day {
        days[Self.calendar.startOfDay(for: date)] ?? Day()
    }

    /// Days are keyed by midnight, so the interval's end (the next Monday, for a week) is
    /// left out.
    func activeDays(in interval: DateInterval) -> Int {
        days.count { $0.key >= interval.start && $0.key < interval.end && $0.value.isActive }
    }

    /// Monday of the week `offset` weeks from the one containing `date`.
    static func weekStart(offset: Int = 0, from date: Date = .now) -> Date {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        return calendar.date(byAdding: .weekOfYear, value: offset, to: start)!
    }

    static func week(offset: Int = 0, from date: Date = .now) -> DateInterval {
        let start = weekStart(offset: offset, from: date)
        return DateInterval(start: start, end: calendar.date(byAdding: .weekOfYear, value: 1, to: start)!)
    }

    /// Weeks in a row with at least `minDays` training days.
    func weekStreak(minDays: Int = streakDays, now: Date = .now) -> Int {
        streak(now: now) { $0.active >= minDays }
    }

    /// Weeks in a row with at least one lifting session.
    func liftingWeekStreak(now: Date = .now) -> Int {
        streak(now: now) { $0.strength > 0 }
    }

    /// Longest run of weeks with at least `minDays` training days.
    func longestWeekStreak(minDays: Int = streakDays, now: Date = .now) -> Int {
        guard var week = weeks.keys.min() else { return 0 }
        let last = Self.weekStart(from: now)
        var longest = 0, current = 0
        while week <= last {
            current = (weeks[week]?.active ?? 0) >= minDays ? current + 1 : 0
            longest = max(longest, current)
            week = Self.calendar.date(byAdding: .weekOfYear, value: 1, to: week)!
        }
        return longest
    }

    /// Weeks in a row that `holds`, counting back from this week. The current week counts
    /// once it holds; until then the streak is still alive from last week.
    private func streak(now: Date, _ holds: ((active: Int, strength: Int)) -> Bool) -> Int {
        func week(_ offset: Int) -> (active: Int, strength: Int) {
            weeks[Self.weekStart(offset: offset, from: now)] ?? (active: 0, strength: 0)
        }
        var offset = holds(week(0)) ? 0 : -1
        var streak = 0
        while holds(week(offset)) {
            streak += 1
            offset -= 1
        }
        return streak
    }
}
