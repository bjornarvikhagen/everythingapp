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
    }

    func day(_ date: Date) -> Day {
        days[Self.calendar.startOfDay(for: date)] ?? Day()
    }

    func activeDays(in interval: DateInterval) -> Int {
        days.filter { interval.contains($0.key) && $0.value.isActive }.count
    }

    func strengthDays(in interval: DateInterval) -> Int {
        days.filter { interval.contains($0.key) && $0.value.strength }.count
    }

    /// Weeks in a row with at least one lifting session, counted like `weekStreak`.
    func liftingWeekStreak(now: Date = .now) -> Int {
        var offset = strengthDays(in: Self.week(offset: 0, from: now)) > 0 ? 0 : -1
        var streak = 0
        while strengthDays(in: Self.week(offset: offset, from: now)) > 0 {
            streak += 1
            offset -= 1
        }
        return streak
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

    /// Weeks in a row with at least `minDays` training days. The current week counts once
    /// it's reached the target; until then the streak is still alive from last week.
    func weekStreak(minDays: Int = 2, now: Date = .now) -> Int {
        var offset = activeDays(in: Self.week(offset: 0, from: now)) >= minDays ? 0 : -1
        var streak = 0
        while activeDays(in: Self.week(offset: offset, from: now)) >= minDays {
            streak += 1
            offset -= 1
        }
        return streak
    }

    /// Longest run of weeks with at least `minDays` training days.
    func longestWeekStreak(minDays: Int = 2, now: Date = .now) -> Int {
        guard let first = days.keys.min() else { return 0 }
        let weeks = Self.calendar.dateComponents([.weekOfYear], from: Self.weekStart(from: first), to: Self.weekStart(from: now)).weekOfYear ?? 0
        var longest = 0, current = 0
        for offset in stride(from: -weeks, through: 0, by: 1) {
            if activeDays(in: Self.week(offset: offset, from: now)) >= minDays {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        return longest
    }

    /// Training days per weekday over the last `weeks` weeks, Monday first.
    func weekdayCounts(weeks: Int = 12, now: Date = .now) -> [Int] {
        let since = Self.weekStart(offset: -(weeks - 1), from: now)
        var counts = Array(repeating: 0, count: 7)
        for (date, day) in days where date >= since && date <= now && day.isActive {
            // Calendar weekday: 1 = Sunday … 7 = Saturday → 0 = Monday … 6 = Sunday.
            counts[(Self.calendar.component(.weekday, from: date) + 5) % 7] += 1
        }
        return counts
    }
}
