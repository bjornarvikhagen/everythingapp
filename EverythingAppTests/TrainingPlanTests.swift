import Foundation
import Testing
@testable import EverythingApp

@Suite("Training plan")
struct TrainingPlanTests {
    private let cal = TrainingCalendar.calendar

    /// Wednesday of the current week, 12:00.
    private var wednesday: Date {
        cal.date(byAdding: .day, value: 2, to: TrainingCalendar.weekStart())!.addingTimeInterval(12 * 3600)
    }

    private func reply(_ json: String) throws -> PlanPrompt.Reply {
        try JSONDecoder().decode(PlanPrompt.Reply.self, from: Data(json.utf8))
    }

    private func session(_ date: Date, km: Double = 5, type: RunType = .easy) -> TrainingPlan.Session {
        TrainingPlan.Session(date: date, type: type, distanceKm: km, details: "")
    }

    private func plan(_ weeks: [TrainingPlan.Week], created: Date) -> TrainingPlan {
        TrainingPlan(
            goal: .init(race: .tenK, targetTime: 3900, raceDate: weeks.last!.start.addingTimeInterval(6 * 86_400), runsPerWeek: 3, notes: ""),
            summary: "", weeks: weeks, createdAt: created
        )
    }

    @Test func weekStartsRunFromThisWeekToRaceWeekOnMondays() throws {
        let race = cal.date(byAdding: .day, value: 20, to: wednesday)!  // Tuesday, three weeks on
        let starts = TrainingPlan.weekStarts(from: wednesday, to: race)
        #expect(starts.count == 3 + 1)
        #expect(starts.allSatisfy { cal.component(.weekday, from: $0) == 2 })
        #expect(try #require(starts.first) == TrainingCalendar.weekStart(from: wednesday))
    }

    @Test func replyBecomesDatedSessionsAndDropsThePast() throws {
        let starts = TrainingPlan.weekStarts(from: wednesday, to: cal.date(byAdding: .day, value: 8, to: wednesday)!)
        let weeks = PlanPrompt.weeks(from: try reply("""
        {"summary": "s", "note": "", "weeks": [
          {"focus": "Base", "sessions": [
            {"weekday": 1, "type": "easy", "distance_km": 4, "details": "past, dropped"},
            {"weekday": 3, "type": "easy", "distance_km": 5.04, "details": "today"},
            {"weekday": 6, "type": "long", "distance_km": 8, "details": "long"},
            {"weekday": 9, "type": "easy", "distance_km": 3, "details": "bad weekday"}
          ]},
          {"focus": "Race week", "sessions": [{"weekday": 4, "type": "race", "distance_km": 10, "details": "race"}]},
          {"focus": "extra week", "sessions": []}
        ]}
        """), weekStarts: starts, now: wednesday)

        #expect(weeks.count == 2)
        #expect(weeks[0].sessions.map(\.details) == ["today", "long"])
        #expect(weeks[0].sessions[0].distanceKm == 5)
        #expect(cal.isDate(weeks[0].sessions[0].date, inSameDayAs: wednesday))
        #expect(weeks[1].sessions.first?.type == .race)
        #expect(cal.component(.weekday, from: weeks[1].sessions[0].date) == 5)  // Thursday
    }

    @Test func runsTickOffSessionsOnTheDayOrADayEitherSide() {
        let monday = TrainingCalendar.weekStart(from: wednesday)
        let day = { (n: Int) in self.cal.date(byAdding: .day, value: n, to: monday)!.addingTimeInterval(9 * 3600) }
        let tuesday = session(day(1)), thursday = session(day(3)), saturday = session(day(5), km: 8, type: .long)
        let plan = plan([TrainingPlan.Week(start: monday, focus: "Base", sessions: [tuesday, thursday, saturday])], created: monday)

        let runs = TestData.runs([
            TestData.loggedRun(at: day(1).addingTimeInterval(8 * 3600), km: 5.2, seconds: 2200),  // Tuesday: on the day
            TestData.loggedRun(at: day(6), km: 7.5, seconds: 3400),  // Sunday: moved long run
        ])
        let now = day(4)  // Friday
        let statuses = plan.statuses(runs: runs, now: now)
        #expect(statuses[tuesday.id] == .done(km: 5.2))
        #expect(statuses[thursday.id] == .missed)
        #expect(statuses[saturday.id] == .upcoming)

        let afterWeekend = plan.statuses(runs: runs, now: day(7))
        #expect(afterWeekend[saturday.id] == .done(km: 7.5))
        #expect(plan.missedSinceRevision(runs: runs, now: day(7)) == 1)
    }

    @Test func adjustingKeepsThePastAndReplacesTheRest() {
        let thisWeek = TrainingCalendar.weekStart(from: wednesday)
        let lastWeek = cal.date(byAdding: .weekOfYear, value: -1, to: thisWeek)!
        let monday = session(thisWeek), friday = session(cal.date(byAdding: .day, value: 4, to: thisWeek)!)
        let kept = [
            TrainingPlan.Week(start: lastWeek, focus: "Base", sessions: [session(lastWeek)]),
            TrainingPlan.Week(start: thisWeek, focus: "Build", sessions: [monday, friday]),
        ]
        let newSaturday = session(cal.date(byAdding: .day, value: 5, to: thisWeek)!, km: 6)
        let merged = PlanPrompt.merge(
            kept: kept,
            new: [TrainingPlan.Week(start: thisWeek, focus: "Easier", sessions: [newSaturday])],
            now: wednesday
        )
        #expect(merged.count == 2)
        #expect(merged[0] == kept[0])
        #expect(merged[1].focus == "Easier")
        #expect(merged[1].sessions.map(\.id) == [monday.id, newSaturday.id])  // Friday replaced, Monday kept
    }

    @Test func nextSessionIsTodayOrLater() {
        let today = session(wednesday), tomorrow = session(wednesday.addingTimeInterval(86_400))
        let plan = plan([TrainingPlan.Week(start: TrainingCalendar.weekStart(from: wednesday), focus: "", sessions: [tomorrow, today])], created: wednesday)
        #expect(plan.nextSession(now: wednesday.addingTimeInterval(3 * 3600))?.id == today.id)
    }

    @Test func targetTimesParse() {
        #expect(PlanGoalSheet.parseClock("25:30") == 1530)
        #expect(PlanGoalSheet.parseClock("1:05:00") == 3900)
        #expect(PlanGoalSheet.parseClock("65") == 3900)
        #expect(PlanGoalSheet.parseClock("abc") == nil)
        #expect(PlanGoalSheet.parseClock("") == nil)
    }

    @Test func planSurvivesARoundTrip() throws {
        let original = plan([TrainingPlan.Week(start: TrainingCalendar.weekStart(), focus: "Base", sessions: [session(wednesday)])], created: wednesday)
        let decoded = try JSONDecoder().decode(TrainingPlan.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
    }
}
