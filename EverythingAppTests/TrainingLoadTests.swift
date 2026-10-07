import Foundation
import Testing
@testable import EverythingApp

@Suite("Training load and pain")
struct TrainingLoadTests {
    /// `kmPerWeek` spread over runs every other day for `weeks` weeks before the last 7 days.
    private func base(weeks: Int, kmPerRun: Double) -> [LogEntry] {
        stride(from: 8, to: 7 + weeks * 7, by: 2).map {
            TestData.loggedRun(at: TestData.evening(daysAgo: $0), km: kmPerRun, seconds: kmPerRun * 420)
        }
    }

    @Test func tooLittleHistoryIsStillBuilding() {
        let load = TrainingLoad(runs: TestData.runs([
            TestData.loggedRun(at: TestData.evening(daysAgo: 2), km: 5, seconds: 1800),
        ]))
        #expect(load.status == .building)
        #expect(load.ratio == nil)
    }

    @Test func steadyWeeksAreInTheSweetSpot() throws {
        let lastWeek = (1...6).filter { $0.isMultiple(of: 2) }.map {
            TestData.loggedRun(at: TestData.evening(daysAgo: $0), km: 5, seconds: 2100)
        }
        let load = TrainingLoad(runs: TestData.runs(base(weeks: 4, kmPerRun: 5) + lastWeek))
        #expect(load.status == .optimal)
        #expect(approximately(try #require(load.ratio), 1, within: 0.3))
    }

    @Test func aBigJumpIsFlagged() {
        let spike = (1...6).map { TestData.loggedRun(at: TestData.evening(daysAgo: $0), km: 8, seconds: 3600) }
        let load = TrainingLoad(runs: TestData.runs(base(weeks: 4, kmPerRun: 3) + spike))
        #expect(load.status == .high)
        #expect(load.needsAttention)
        #expect(load.headline?.hasPrefix("Load") == true)
    }

    @Test func recentPainIsReportedNewestFirst() {
        let load = TrainingLoad(runs: TestData.runs([
            TestData.loggedRun(at: TestData.evening(daysAgo: 1), km: 8, seconds: 3600, pain: 3, painArea: "ankle"),
            TestData.loggedRun(at: TestData.evening(daysAgo: 5), km: 5, seconds: 2100, pain: 2),
            TestData.loggedRun(at: TestData.evening(daysAgo: 20), km: 8, seconds: 3600, pain: 6),  // too old
        ]))
        #expect(load.recentPain.map(\.level) == [3, 2])
        #expect(load.recentPain.first?.label == "ankle pain 3/10")
    }

    @Test func painOnLongRunsOnlyIsAPattern() throws {
        let runs = TestData.runs([
            TestData.loggedRun(at: TestData.evening(daysAgo: 2), km: 8, seconds: 3600, pain: 3, painArea: "Ankle"),
            TestData.loggedRun(at: TestData.evening(daysAgo: 5), km: 4, seconds: 1700),
            TestData.loggedRun(at: TestData.evening(daysAgo: 9), km: 7.5, seconds: 3300, pain: 4, painArea: "ankle"),
            TestData.loggedRun(at: TestData.evening(daysAgo: 12), km: 5, seconds: 2100, pain: 0),
            TestData.loggedRun(at: TestData.evening(daysAgo: 16), km: 4, seconds: 1700),
        ])
        let pattern = try #require(TrainingLoad(runs: runs).pattern)
        #expect(pattern.thresholdKm == 7.5)
        #expect(pattern.painfulAbove == 2 && pattern.runsAbove == 2)
        #expect(pattern.label == "Ankle pain on 2 of 2 runs of \(Fmt.km(7.5)) or more")
    }

    @Test func painOnEveryRunIsNotADistancePattern() {
        let runs = TestData.runs([3, 6, 9].map {
            TestData.loggedRun(at: TestData.evening(daysAgo: $0), km: Double($0), seconds: Double($0) * 420, pain: 3)
        })
        #expect(TrainingLoad(runs: runs).pattern == nil)
    }

    @Test func feelIsCarriedOntoAMergedWatchRun() throws {
        let watch = TestData.healthRun(daysAgo: 2, km: 8, paceSecPerKm: 450)
        let logged = TestData.loggedRun(at: watch.start, km: 8, seconds: 3600, effort: 8, pain: 3, painArea: "ankle")
        let run = try #require(RunHistory(entries: [logged], healthRuns: [watch]).runs.first)
        #expect(run.effort == 8 && run.painLevel == 3 && run.painArea == "ankle")
        #expect(Fmt.feel(effort: run.effort, painLevel: run.painLevel, painArea: run.painArea) == "RPE 8 · ankle pain 3/10")
    }

    @Test func savedRunsWithoutFeelStillDecode() throws {
        let json = #"{"activity":"Run","distanceKm":5,"duration":1800,"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}"#
        let entry = try JSONDecoder().decode(CardioEntry.self, from: Data(json.utf8))
        #expect(entry.effort == nil && entry.painLevel == nil)
    }

    @Test func usualWeekOnlyAveragesTheWeeksThereAreLogsFor() {
        // Two runs, both within the last two calendar weeks at most.
        let load = TrainingLoad(runs: TestData.runs([
            TestData.loggedRun(at: TestData.evening(daysAgo: 2), km: 8, seconds: 3600),
            TestData.loggedRun(at: TestData.evening(daysAgo: 9), km: 8, seconds: 3600),
        ]))
        #expect((2...3).contains(load.chronicWeeks))
        #expect(load.chronicKm > 5)  // not 16 km / 4
    }
}
