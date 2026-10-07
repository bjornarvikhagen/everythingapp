import Foundation
import Testing
@testable import EverythingApp

@Suite("Energy estimates")
struct EnergyEstimatorTests {
    let man = EnergyEstimator(sex: .male, age: 30, heightCm: 182, weightKg: 82)

    @Test func mifflinStJeorRestingBurn() {
        #expect(approximately(man.bmr, 1812.5))
        let woman = EnergyEstimator(sex: .female, age: 30, heightCm: 182, weightKg: 82)
        #expect(approximately(man.bmr - woman.bmr, 166))
    }

    @Test func tenKInAnHourIsAboutOneKcalPerKgPerKm() {
        let run = Workout(cardio: [CardioEntry(activity: .run, distanceKm: 10, duration: 3600)])
        #expect(approximately(man.estimate(run).kcal, 820, within: 1))
    }

    @Test func distanceOnlyRunAssumesTypicalSpeed() {
        let run = Workout(cardio: [CardioEntry(activity: .run, distanceKm: 5)])
        #expect(approximately(man.estimate(run).minutes, 30))
    }

    @Test func loggedRunsAreNotCountedAgainAsSteps() {
        let yesterday = TestData.evening(daysAgo: 1)
        let run = TestData.loggedRun(at: yesterday, km: 10, seconds: 3600)
        let withRun = man.day(yesterday, entries: [run], steps: 18_000)
        let walkedKm = 18_000 * man.strideMeters / 1000 - 10
        #expect(approximately(withRun.steps, 0.5 * 82 * walkedKm))
    }

    @Test func appleWatchMeasurementsReplaceEstimates() {
        let yesterday = TestData.evening(daysAgo: 1)
        let day = man.day(yesterday, entries: [], steps: 10_000, measured: MeasuredEnergy(active: 600, basal: 1700))
        #expect(day.isMeasured)
        #expect(day.burned == 2300)
    }

    @Test func pastDaysCountTheWholeRestingBurn() {
        let day = man.day(TestData.evening(daysAgo: 2), entries: [], steps: nil)
        #expect(approximately(day.resting, man.bmr))
    }
}
