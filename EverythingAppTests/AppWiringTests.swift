import Foundation
import Testing
@testable import EverythingApp

@Suite("App wiring and Luna's briefing")
struct AppWiringTests {
    /// An app model with in-memory data and no network-backed AI.
    private func makeApp(entries: [LogEntry] = []) -> AppModel {
        AppModel(
            layout: DashboardLayout(defaults: TestData.defaults()),
            entries: EntryStore(entries: entries),
            portfolio: PortfolioStore(snapshot: .sample),
            profile: ProfileStore(preview: .init(sex: .male, birthYear: 1996, heightCm: 182, weightKg: 80)),
            goals: GoalsStore(preview: .init()),
            luna: LunaStore(preview: .init(headline: "", message: "", createdAt: .now, entryCount: 0)),
            reviews: WeeklyReviewStore(preview: nil),
            plan: TrainingPlanStore(preview: nil)
        )
    }

    @Test func loggingARunRebuildsTrainingHistory() {
        let app = makeApp()
        #expect(app.training.runs.runs.isEmpty)
        app.entries.add([TestData.loggedRun(at: .now, km: 5, seconds: 1500)])
        #expect(app.training.runs.runs.count == 1)
    }

    @Test func dailyBriefingCollectsEveryModulesLines() {
        let app = makeApp(entries: [
            TestData.loggedRun(at: TestData.evening(daysAgo: 1), km: 8, seconds: 3600),
            TestData.lift("Squat", sets: 3, reps: 5, kg: 100, daysAgo: 1),
            TestData.weighIn(72.5, at: .now),
            LogEntry(date: .now, payload: .note("ankle a bit sore")),
        ])
        let text = LunaBriefing(context: app.briefingContext()).text

        for heading in ["NEWS", "RUNNING", "TRAINING", "FOOD & ENERGY", "WEIGHT", "NOTES", "PORTFOLIO"] {
            #expect(text.contains(heading), "missing \(heading)")
        }
        #expect(text.contains("8 km"))
        #expect(text.contains("ankle a bit sore"))
    }

    @Test func weeklyBriefingCoversTheWeekUnderReview() {
        let app = makeApp(entries: [TestData.loggedRun(at: TrainingCalendar.week(offset: -1).start.addingTimeInterval(3600), km: 10, seconds: 3000)])
        var context = app.briefingContext()
        context.week = TrainingCalendar.week(offset: -1)
        let text = WeeklyBriefing(context: context).text

        #expect(text.hasPrefix("Week:"))
        #expect(text.contains("RUNNING"))
        #expect(text.contains("10 km in 1 runs"))
    }

    @Test func goalsFlowIntoBriefings() {
        let app = makeApp()
        app.goals.goals.weeklyRunKm = 30
        app.entries.add([TestData.loggedRun(at: .now, km: 5, seconds: 1500)])
        #expect(LunaBriefing(context: app.briefingContext()).text.contains("Weekly distance goal: 30 km"))
    }
}
