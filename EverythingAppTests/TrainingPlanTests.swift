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

    /// A plan with Tuesday 5 km, Thursday 5 km and Saturday 8 km in the current week.
    private func weekPlan() -> (plan: TrainingPlan, day: (Int) -> Date, sessions: [TrainingPlan.Session]) {
        let monday = TrainingCalendar.weekStart(from: wednesday)
        let day = { (n: Int) in self.cal.date(byAdding: .day, value: n, to: monday)!.addingTimeInterval(9 * 3600) }
        let sessions = [session(day(1)), session(day(3)), session(day(5), km: 8, type: .long)]
        return (plan([TrainingPlan.Week(start: monday, focus: "Base", sessions: sessions)], created: monday), day, sessions)
    }

    @Test func runsTickOffSessionsInOrderWhateverTheDay() {
        let (plan, day, sessions) = weekPlan()
        let runs = TestData.runs([
            TestData.loggedRun(at: day(2), km: 5.2, seconds: 2200),  // Wednesday
            TestData.loggedRun(at: day(3), km: 7, seconds: 3100),  // Thursday, longer than planned
        ])
        let statuses = plan.statuses(runs: runs, now: day(4))
        #expect(statuses[sessions[0].id] == .done(km: 5.2))
        #expect(statuses[sessions[1].id] == .done(km: 7))
        #expect(statuses[sessions[2].id] == .upcoming)
        #expect(plan.runKm(in: plan.weeks[0], runs: runs, now: day(4)) == 12.2)
    }

    @Test func openSessionsAreOnlyMissedOnceTheWeekIsOver() {
        let (plan, day, sessions) = weekPlan()
        let friday = plan.statuses(runs: [], now: day(4))
        #expect(friday[sessions[0].id] == .upcoming)  // Tuesday's run can still happen
        #expect(plan.nextSession(runs: [], now: day(4))?.id == sessions[0].id)
        let nextMonday = plan.statuses(runs: [], now: day(7))
        #expect(nextMonday[sessions[0].id] == .missed)
    }

    @Test func runsBeforeThePlanExistedDontCount() {
        let (base, day, sessions) = weekPlan()
        var plan = base
        plan.createdAt = day(2)  // Wednesday
        let runs = TestData.runs([TestData.loggedRun(at: day(0), km: 8, seconds: 3600)])  // Monday
        #expect(plan.statuses(runs: runs, now: day(3))[sessions[0].id] == .upcoming)
    }

    @Test func runningWellPastThePlanIsAnOvershoot() throws {
        let (plan, day, _) = weekPlan()
        let small = TestData.runs([TestData.loggedRun(at: day(1), km: 5.5, seconds: 2400)])
        #expect(plan.overshoot(runs: small, now: day(2)) == nil)  // close enough

        let long = TestData.runs([TestData.loggedRun(at: day(1), km: 7, seconds: 3100)])
        let over = try #require(plan.overshoot(runs: long, now: day(2)))
        #expect(over.ran == 7 && over.planned == 5)

        var revised = plan
        revised.revisedAt = day(1).addingTimeInterval(3 * 3600)  // already reworked after it
        #expect(revised.overshoot(runs: long, now: day(2)) == nil)
    }

    @Test func anExtraRunIsAnOvershoot() throws {
        let (plan, day, _) = weekPlan()
        let runs = TestData.runs((0..<4).map { TestData.loggedRun(at: day($0 + 1), km: 5, seconds: 2200) })
        let over = try #require(plan.overshoot(runs: runs, now: day(6)))
        #expect(over.planned == nil)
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

    @Test func adjustingKeepsDoneSessionsEvenIfTheirDayIsAhead() {
        let thisWeek = TrainingCalendar.weekStart(from: wednesday)
        let saturday = session(cal.date(byAdding: .day, value: 5, to: thisWeek)!)  // ticked off by an early run
        let sunday = session(cal.date(byAdding: .day, value: 6, to: thisWeek)!)
        let merged = PlanPrompt.merge(
            kept: [TrainingPlan.Week(start: thisWeek, focus: "Base", sessions: [saturday])],
            new: [TrainingPlan.Week(start: thisWeek, focus: "Base", sessions: [sunday])],
            done: [saturday.id],
            now: wednesday
        )
        #expect(merged[0].sessions.map(\.id) == [saturday.id, sunday.id])
    }

    @Test func nextSessionIsTodayOrLater() {
        let today = session(wednesday), tomorrow = session(wednesday.addingTimeInterval(86_400))
        let plan = plan([TrainingPlan.Week(start: TrainingCalendar.weekStart(from: wednesday), focus: "", sessions: [tomorrow, today])], created: wednesday)
        #expect(plan.nextSession(runs: [], now: wednesday.addingTimeInterval(3 * 3600))?.id == today.id)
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
