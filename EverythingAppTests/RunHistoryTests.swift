import Foundation
import Testing
@testable import EverythingApp

@Suite("Run history, records and predictions")
struct RunHistoryTests {
    @Test func handLoggedDuplicateOfAWatchRunIsMergedAndKeepsItsType() throws {
        let watch = TestData.healthRun(daysAgo: 4, km: 10, paceSecPerKm: 309, heartRate: 163)
        let logged = TestData.loggedRun(at: watch.start.addingTimeInterval(1200), km: 10, seconds: 3100, type: .tempo)
        let history = RunHistory(entries: [logged], healthRuns: [watch])

        #expect(history.runs.count == 1)
        let run = try #require(history.runs.first)
        #expect(run.duration == watch.duration)  // the watch's numbers win
        #expect(run.avgHeartRate == 163)
        #expect(run.runType == .tempo)  // the user's label is kept
        #expect(run.loggedEntry?.id == logged.id)  // records can still be traced to the log
    }

    @Test func oneWatchRunTakesOnlyOneLoggedRun() {
        let watch = TestData.healthRun(daysAgo: 4, km: 10, paceSecPerKm: 309)
        let first = TestData.loggedRun(at: watch.start.addingTimeInterval(600), km: 10, seconds: 3100)
        let second = TestData.loggedRun(at: watch.start.addingTimeInterval(5400), km: 10.5, seconds: 3200)
        #expect(RunHistory(entries: [first, second], healthRuns: [watch]).runs.count == 2)
    }

    @Test func distinctRunsAreNotMerged() {
        let watch = TestData.healthRun(daysAgo: 4, km: 10, paceSecPerKm: 309)
        let treadmill = TestData.loggedRun(at: TestData.evening(daysAgo: 2), km: 3, seconds: 840, type: .intervals)
        #expect(RunHistory(entries: [treadmill], healthRuns: [watch]).runs.count == 2)
    }

    @Test func distanceRecordsOnlyComeFromRunsOfAboutThatDistance() {
        let history = RunHistory(entries: [], healthRuns: [
            TestData.healthRun(daysAgo: 10, km: 10, paceSecPerKm: 280),  // fast, but a 10K
            TestData.healthRun(daysAgo: 5, km: 5.1, paceSecPerKm: 300),
        ])
        let fiveK = history.records.first { $0.kind == .distance(.fiveK) }
        #expect(fiveK?.run.distanceKm == 5.1)
        #expect(fiveK?.time == 1500)  // 5:00 /km timed at exactly 5 km
    }

    @Test func recordsAreMarkedWhenTheyHappenAndNotForSlowerRuns() throws {
        let history = RunHistory(entries: [], healthRuns: [
            TestData.healthRun(daysAgo: 20, km: 5, paceSecPerKm: 330),
            TestData.healthRun(daysAgo: 10, km: 5, paceSecPerKm: 300),
            TestData.healthRun(daysAgo: 3, km: 5, paceSecPerKm: 320),
        ])
        let byAge = history.runs.sorted { $0.date < $1.date }
        #expect(byAge[0].records.contains(.distance(.fiveK)))  // first 5K is the record
        #expect(byAge[1].records.contains(.distance(.fiveK)))  // faster: new record
        #expect(!byAge[2].records.contains(.distance(.fiveK)))  // slower: no record
    }

    @Test func longestAndFastestNeedAnEarlierRunToBeat() throws {
        let history = RunHistory(entries: [], healthRuns: [
            TestData.healthRun(daysAgo: 10, km: 5, paceSecPerKm: 330),
            TestData.healthRun(daysAgo: 3, km: 8, paceSecPerKm: 320),
        ])
        let first = try #require(history.runs.last)
        let second = try #require(history.runs.first)
        #expect(!first.records.contains(.longest))
        #expect(second.records.contains(.longest))
        #expect(second.records.contains(.fastestPace))
    }

    @Test func predictionsIgnoreIntervalsAndShortRuns() throws {
        let steady = TestData.loggedRun(at: TestData.evening(daysAgo: 3), km: 5, seconds: 1480)
        let intervals = TestData.loggedRun(at: TestData.evening(daysAgo: 2), km: 3, seconds: 840, type: .intervals)
        let predictions = try #require(RunHistory(entries: [steady, intervals], healthRuns: []).predictions)

        #expect(predictions.basis.distanceKm == 5)
        let tenK = try #require(predictions.times.first { $0.race == .tenK })
        // Riegel: 1480 × 2^1.06
        #expect(approximately(tenK.time, 1480 * pow(2, 1.06), within: 1))
    }

    @Test func weeklyDistanceEndsWithThisWeek() {
        let thisWeek = TrainingCalendar.week(offset: 0)
        let inThisWeek = TestData.loggedRun(at: thisWeek.start.addingTimeInterval(3600), km: 6, seconds: 2000)
        let history = RunHistory(entries: [inThisWeek], healthRuns: [])
        let weeks = history.weeklyDistance(weeks: 8)
        #expect(weeks.count == 8)
        #expect(weeks.last?.km == 6)
        #expect(weeks.dropLast().allSatisfy { $0.km == 0 })
    }

    @Test func badgesComeFromTheRecordKind() {
        #expect(RunRecord.distance(.fiveK).badge == "5K PR")
        #expect(RunRecord.longest.badge == "Longest run")
    }
}
