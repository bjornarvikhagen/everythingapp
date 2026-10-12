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

    @Test func tenKInAnHourIsAboutOneKcalPerKgPerKmLessResting() {
        let run = Workout(cardio: [CardioEntry(activity: .run, distanceKm: 10, duration: 3600)])
        #expect(approximately(man.estimate(run).kcal, 820 - man.bmr / 24, within: 1))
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

    @Test func runWithPhoneOnTheTreadmillKeepsTheDaysWalking() {
        let yesterday = TestData.evening(daysAgo: 1)
        let run = TestData.loggedRun(at: yesterday, km: 5, seconds: 1800)
        // Phone on the console: Health saw only a few hundred steps around the run.
        let day = man.day(yesterday, entries: [run], steps: 8_000, stepsDuring: { _ in 300 })
        let walkedKm = (8_000 - 300) * man.strideMeters / 1000
        #expect(approximately(day.steps, 0.5 * 82 * walkedKm))
        #expect(day.training > 300)
    }

    @Test func runWithPhoneInPocketIsNotCountedTwice() {
        let yesterday = TestData.evening(daysAgo: 1)
        let run = TestData.loggedRun(at: yesterday, km: 5, seconds: 1800)
        // More steps than the run's distance around it: only the run's 5 km come off.
        let day = man.day(yesterday, entries: [run], steps: 14_000, stepsDuring: { _ in 8_000 })
        let walkedKm = 14_000 * man.strideMeters / 1000 - 5
        #expect(approximately(day.steps, 0.5 * 82 * walkedKm))
    }

    @Test func appleWatchMeasurementsReplaceEstimates() {
        let yesterday = TestData.evening(daysAgo: 1)
        let day = man.day(yesterday, entries: [], steps: 10_000, measured: MeasuredEnergy(active: 600, basal: 1700))
        #expect(day.isMeasured)
        #expect(day.burned == 2300)
    }

    @Test func trainingMatchesTheWorkoutOnTopOfAFullRestingDay() {
        let yesterday = TestData.evening(daysAgo: 1)
        let run = TestData.loggedRun(at: yesterday, km: 10, seconds: 3600)
        guard case .workout(let workout) = run.payload else { return }
        let day = man.day(yesterday, entries: [run], steps: nil)
        #expect(approximately(day.training, man.estimate(workout).kcal))
        #expect(approximately(day.resting, man.bmr))
    }

    @Test func theWorkingAddsUpToTheNumbersShown() {
        let lift = Workout(exercises: [ExerciseEntry(name: "Chest press", sets: 3, reps: 10, weightKg: 40)],
                           cardio: [CardioEntry(activity: .run, distanceKm: 5)])
        let estimate = man.estimate(lift)
        #expect(estimate.parts.map(\.name) == ["Chest press", "Run"])
        #expect(estimate.parts[1].assumedTime)
        #expect(approximately(estimate.kcal, estimate.parts.reduce(0) { $0 + $1.kcal } - estimate.restingKcal))

        let yesterday = TestData.evening(daysAgo: 1)
        let run = TestData.loggedRun(at: yesterday, km: 5, seconds: 1800)
        let day = man.day(yesterday, entries: [run], steps: 8_000, stepsDuring: { _ in 300 })
        let overlap = try? #require(day.overlaps.first)
        #expect(overlap?.stepsSeen == 300)
        #expect(approximately(day.walkedKm, 8_000 * man.strideMeters / 1000 - (overlap?.countedKm ?? 0)))
        #expect(approximately(day.steps, EnergyEstimator.walkingKcalPerKgKm * 82 * day.walkedKm))
        #expect(day.workouts.map(\.id) == [run.id])
    }

    @Test func pastDaysCountTheWholeRestingBurn() {
        let day = man.day(TestData.evening(daysAgo: 2), entries: [], steps: nil)
        #expect(approximately(day.resting, man.bmr))
    }
}
