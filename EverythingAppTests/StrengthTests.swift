import Foundation
import Testing
@testable import EverythingApp

@Suite("Lifting wins")
struct LiftWinTests {
    private func wins(_ entries: [LogEntry]) -> [LiftWin] {
        LiftWin.all(from: entries, exercises: ExerciseHistory.all(from: entries))
    }

    @Test func firstSessionIsTheBaselineNotARecord() {
        #expect(wins([TestData.lift("Bench press", sets: 3, reps: 5, kg: 100, daysAgo: 1)]).isEmpty)
    }

    @Test func heavierLiftIsAWeightPRAndPlateMilestone() {
        let heavy = TestData.lift("Bench press", sets: 3, reps: 5, kg: 100, daysAgo: 1)
        let found = wins([TestData.lift("Bench press", sets: 3, reps: 5, kg: 95, daysAgo: 8), heavy])
        let kinds = found.filter { $0.entryID == heavy.id }.map(\.kind)
        #expect(kinds.contains(.heaviest))
        #expect(kinds.contains(.plates(2)))
        #expect(LiftWin.headlines(found).first?.kind == .plates(2))  // milestone outranks the PR
    }

    @Test func moreRepsAtTheSameWeightIsARepAndEstimatedMaxPR() {
        let better = TestData.lift("Seated rows", sets: 2, reps: 12, kg: 34, daysAgo: 1)
        let kinds = wins([TestData.lift("Seated rows", sets: 2, reps: 10, kg: 34, daysAgo: 8), better])
            .filter { $0.entryID == better.id }.map(\.kind)
        #expect(kinds.contains(.reps))
        #expect(kinds.contains(.estimatedMax))
        #expect(!kinds.contains(.heaviest))
        #expect(!kinds.contains(where: { if case .plates = $0 { true } else { false } }))  // not a barbell lift
    }

    @Test func bodyweightRepMilestones() {
        let pullups = TestData.lift("Pull-ups", sets: 3, reps: 10, kg: nil, daysAgo: 1)
        let kinds = wins([TestData.lift("Pull-ups", sets: 3, reps: 8, kg: nil, daysAgo: 8), pullups]).map(\.kind)
        #expect(kinds.contains(.reps))
        #expect(kinds.contains(.repMilestone(10)))
    }

    @Test func tonnageMilestoneIsCrossedOnce() {
        // 3 × 10 × 200 kg = 6 t a session; 10 t is passed on the second.
        let sessions = (1...3).map { TestData.lift("Leg press", sets: 3, reps: 10, kg: 200, daysAgo: 10 - $0) }
        let tonnage = wins(sessions).filter { $0.kind == .tonnage(10) }
        #expect(tonnage.map(\.entryID) == [sessions[1].id])
    }

    @Test func platesCountOnABarbell() {
        #expect(LiftWin.plates(59) == 0)
        #expect(LiftWin.plates(60) == 1)
        #expect(LiftWin.plates(140) == 3)
        #expect(LiftWin.usesPlates("bench press"))
        #expect(!LiftWin.usesPlates("dumbbell bench press"))
    }
}

@Suite("Strength coach")
struct StrengthCoachTests {
    private func history(_ entries: [LogEntry]) throws -> ExerciseHistory {
        try #require(ExerciseHistory.all(from: entries).first)
    }

    @Test func addsARepInsideTheRange() throws {
        let next = try #require(StrengthCoach.nextSession(for: history([TestData.lift("Seated rows", sets: 3, reps: 9, kg: 34, daysAgo: 1)])))
        #expect(next.step == .addReps)
        #expect(next.reps == 10)
        #expect(next.weightKg == 34)
    }

    @Test func addsWeightAtTheTopOfTheRange() throws {
        let rows = try #require(StrengthCoach.nextSession(for: history([TestData.lift("Seated rows", sets: 3, reps: 12, kg: 34, daysAgo: 1)])))
        #expect(rows.step == .addWeight)
        #expect(rows.weightKg == 36.5)
        #expect(rows.reps == 8)

        let squat = try #require(StrengthCoach.nextSession(for: history([TestData.lift("Squat", sets: 3, reps: 5, kg: 100, daysAgo: 1)])))
        #expect(squat.weightKg == 105)  // bigger jumps on heavy lower-body lifts
        #expect(squat.reps == 5)  // low reps progress linearly: same reps, heavier
    }

    @Test func deloadsAfterThreeSessionsWithoutProgress() throws {
        let stalled = try history([
            TestData.lift("Bench press", sets: 3, reps: 5, kg: 80, daysAgo: 28),
            TestData.lift("Bench press", sets: 3, reps: 4, kg: 80, daysAgo: 21),
            TestData.lift("Bench press", sets: 3, reps: 5, kg: 77.5, daysAgo: 14),
            TestData.lift("Bench press", sets: 3, reps: 4, kg: 80, daysAgo: 7),
        ])
        let next = try #require(StrengthCoach.nextSession(for: stalled))
        #expect(next.step == .deload)
        #expect(next.weightKg == 72)
    }

    @Test func suggestedGoalBeatsTheCurrentBestAtRealisticPace() throws {
        let bench = try history([
            TestData.lift("Bench press", sets: 4, reps: 8, kg: 62.5, daysAgo: 21),
            TestData.lift("Bench press", sets: 4, reps: 8, kg: 65, daysAgo: 14),
            TestData.lift("Bench press", sets: 4, reps: 8, kg: 67.5, daysAgo: 7),
        ])
        let suggestion = try #require(StrengthCoach.suggestGoal(for: bench, weeks: 8))
        let kg = try #require(suggestion.targetKg)
        #expect(suggestion.targetReps == 8)
        #expect(kg > 67.5)
        // Capped at 2 % a week on est. 1RM, however fast the recent trend.
        let best = try #require(bench.bestEstimatedMax)
        #expect(StrengthCoach.estimatedMax(kg, reps: 8) <= best * 1.16 + 0.01)
        #expect(kg.truncatingRemainder(dividingBy: 2.5) == 0)
    }

    @Test func bodyweightGoalIsMoreReps() throws {
        let dips = try history([TestData.lift("Dips", sets: 3, reps: 12, kg: nil, daysAgo: 3)])
        let suggestion = try #require(StrengthCoach.suggestGoal(for: dips))
        #expect(suggestion.targetKg == nil)
        #expect(suggestion.targetReps == 15)
    }

    @Test func goalProgressAndAchievement() throws {
        let created = TestData.evening(daysAgo: 15)
        let entries = [
            TestData.lift("Bench press", sets: 3, reps: 5, kg: 80, daysAgo: 20),
            TestData.lift("Bench press", sets: 3, reps: 5, kg: 85, daysAgo: 10),
        ]
        let goal = StrengthGoal(exerciseKey: "bench press", exercise: "Bench press", targetKg: 90, targetReps: 5,
                                deadline: created.addingTimeInterval(30 * 86_400), createdAt: created,
                                baseline: StrengthCoach.estimatedMax(80, reps: 5))
        let halfway = StrengthCoach.progress(of: goal, history: try history(entries))
        #expect(approximately(halfway.fraction, 0.5))
        #expect(halfway.achievedAt == nil)
        #expect(halfway.onTrack == true)
        #expect(halfway.best == "85 kg × 5")

        let done = StrengthCoach.progress(of: goal, history: try history(entries + [TestData.lift("Bench press", sets: 1, reps: 6, kg: 90, daysAgo: 1)]))
        #expect(done.fraction == 1)
        #expect(done.achievedAt != nil)
    }

    @Test func suggestionsSkipExercisesThatHaveAGoal() {
        let exercises = ExerciseHistory.all(from: [
            TestData.lift("Bench press", sets: 3, reps: 5, kg: 80, daysAgo: 2),
            TestData.lift("Squat", sets: 3, reps: 5, kg: 100, daysAgo: 3),
        ])
        let goal = StrengthGoal(exerciseKey: "squat", exercise: "Squat", targetKg: 110, targetReps: 5, baseline: 116)
        #expect(StrengthCoach.suggestions(exercises, goals: [goal]).map(\.exerciseKey) == ["bench press"])
    }
}

@Suite("Strength goals storage")
struct StrengthGoalStorageTests {
    @Test func goalsSavedBeforeStrengthGoalsStillLoad() throws {
        let old = #"{"kcal":2100,"proteinG":150,"carbsG":200,"fatG":70,"steps":8000,"weeklyRunKm":20}"#
        let goals = try JSONDecoder().decode(GoalsStore.Goals.self, from: Data(old.utf8))
        #expect(goals.kcal == 2100)
        #expect(goals.weeklyRunKm == 20)
        #expect(goals.strength.isEmpty)
    }

    @Test func strengthGoalsPersistAndOneGoalPerExercise() {
        let defaults = TestData.defaults()
        let store = GoalsStore(defaults: defaults)
        store.setStrengthGoal(StrengthGoal(exerciseKey: "squat", exercise: "Squat", targetKg: 110, targetReps: 5, baseline: 116))
        store.setStrengthGoal(StrengthGoal(exerciseKey: "squat", exercise: "Squat", targetKg: 120, targetReps: 3, baseline: 116))
        #expect(GoalsStore(defaults: defaults).goals.strength.map(\.targetKg) == [120])
    }
}
