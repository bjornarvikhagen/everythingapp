import Foundation
import Testing
@testable import EverythingApp

@Suite("Consistency calendar")
struct TrainingCalendarTests {
    private func calendar(_ entries: [LogEntry]) -> TrainingCalendar {
        TrainingCalendar(entries: entries, runs: TestData.runs(entries))
    }

    /// A day in the week `offset` weeks from this one (0 = Monday).
    private func day(week offset: Int, weekday: Int) -> Date {
        let start = TrainingCalendar.weekStart(offset: offset)
        return TrainingCalendar.calendar.date(byAdding: .day, value: weekday, to: start)!.addingTimeInterval(18 * 3600)
    }

    @Test func aMondaySessionOnlyCountsForItsOwnWeek() {
        // A week's interval ends at the next Monday 00:00, the same key as that Monday.
        var lift = TestData.lift("Squat", sets: 3, reps: 5, kg: 100, daysAgo: 0)
        lift.date = day(week: 0, weekday: 0)
        let calendar = calendar([lift])
        #expect(calendar.liftingWeekStreak(now: day(week: 0, weekday: 2)) == 1)
        #expect(calendar.activeDays(in: TrainingCalendar.week(offset: -1, from: day(week: 0, weekday: 2))) == 0)
    }

    @Test func runsAndLiftsOnTheSameDayShareOneDay() {
        let date = TestData.evening(daysAgo: 1)
        var lift = TestData.lift("Rows", sets: 3, reps: 10, kg: 30, daysAgo: 1)
        lift.date = date.addingTimeInterval(-3600)
        let calendar = calendar([TestData.loggedRun(at: date, km: 5, seconds: 1800), lift])
        let day = calendar.day(date)
        #expect(day.runKm == 5 && day.strength)
        #expect(calendar.days.count == 1)
    }

    @Test func weekStreakCountsWeeksWithEnoughTrainingDays() {
        var entries: [LogEntry] = []
        for week in -3 ... -1 {
            entries.append(TestData.loggedRun(at: day(week: week, weekday: 1), km: 5, seconds: 1800))
            entries.append(TestData.loggedRun(at: day(week: week, weekday: 4), km: 5, seconds: 1800))
        }
        entries.append(TestData.loggedRun(at: day(week: -5, weekday: 1), km: 5, seconds: 1800))  // one day: breaks it
        let calendar = calendar(entries)
        // This week hasn't reached 2 days yet, so the streak runs from last week.
        #expect(calendar.weekStreak(minDays: 2, now: day(week: 0, weekday: 0)) == 3)
        #expect(calendar.longestWeekStreak(minDays: 2, now: day(week: 0, weekday: 0)) == 3)
    }

    @Test func aBrokenWeekEndsTheStreak() {
        let entries = [
            TestData.loggedRun(at: day(week: -2, weekday: 1), km: 5, seconds: 1800),
            TestData.loggedRun(at: day(week: -2, weekday: 3), km: 5, seconds: 1800),
            TestData.loggedRun(at: day(week: -1, weekday: 3), km: 5, seconds: 1800),
        ]
        #expect(calendar(entries).weekStreak(minDays: 2, now: day(week: 0, weekday: 0)) == 0)
    }
}
