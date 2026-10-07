import Testing
@testable import EverythingApp

@Suite("Exercise history")
struct ExerciseHistoryTests {
    @Test func namesAreMatchedLoosely() {
        #expect(ExerciseHistory.key(for: "Seated Rows ") == ExerciseHistory.key(for: "seated row"))
        #expect(ExerciseHistory.key(for: "Bench press") == "bench press")  // "ss" isn't trimmed
    }

    @Test func personalBestsAreMarkedInOrder() throws {
        let histories = ExerciseHistory.all(from: [
            TestData.lift("Seated rows", sets: 2, reps: 10, kg: 34, daysAgo: 14),
            TestData.lift("seated row", sets: 3, reps: 8, kg: 40, daysAgo: 7),
            TestData.lift("Seated rows", sets: 2, reps: 10, kg: 36, daysAgo: 1),
        ])
        let rows = try #require(histories.first)
        #expect(histories.count == 1)
        #expect(rows.sessions.map(\.isRecord) == [false, true, false])  // the first is the baseline
        #expect(rows.best?.weightKg == 40)
    }

    @Test func sameExerciseTwiceInOneWorkoutIsOneSession() throws {
        let entry = LogEntry(date: TestData.evening(daysAgo: 1), payload: .workout(Workout(exercises: [
            ExerciseEntry(name: "Squat", sets: 3, reps: 5, weightKg: 100),
            ExerciseEntry(name: "Squat", sets: 2, reps: 3, weightKg: 110),
        ])))
        let squat = try #require(ExerciseHistory.all(from: [entry]).first)
        #expect(squat.sessions.count == 1)
        #expect(squat.sessions[0].sets == 5)
        #expect(squat.sessions[0].weightKg == 110)
    }

    @Test func epleyEstimatedMax() throws {
        let squat = try #require(ExerciseHistory.all(from: [TestData.lift("Squat", sets: 3, reps: 5, kg: 100, daysAgo: 1)]).first)
        #expect(approximately(try #require(squat.sessions.first?.estimatedMax), 100 * (1 + 5.0 / 30)))
    }
}
