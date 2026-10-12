import Foundation
import SwiftData
import Testing
@testable import EverythingApp

@Suite("Entry store (SwiftData)")
struct EntryStoreTests {
    @Test func addEditAndDeleteSurviveARestart() throws {
        let url = TestData.temporaryStoreURL()
        var entry = TestData.weighIn(80, at: TestData.evening(daysAgo: 1))
        let note = LogEntry(date: .now, payload: .note("ankle sore"))

        let first = try TestData.persistentStore(at: url)
        first.add([entry, note])
        entry.payload = .weight(kg: 79.5)
        first.update(entry)
        first.remove(note)

        let reopened = try TestData.persistentStore(at: url)
        #expect(reopened.entries.map(\.payload) == [.weight(kg: 79.5)])
    }

    @Test func reloadPicksUpWritesFromElsewhere() throws {
        let url = TestData.temporaryStoreURL()
        let app = try TestData.persistentStore(at: url)
        let siri = try TestData.persistentStore(at: url)  // e.g. the Log anything shortcut
        siri.add([LogEntry(date: .now, payload: .note("from Siri"))])

        #expect(app.entries.isEmpty)
        app.reload()
        #expect(app.entries.count == 1)
    }

    @Test func backDatedEntriesAreSortedNewestFirst() {
        let store = EntryStore()
        store.add([TestData.weighIn(80, at: .now)])
        store.add([TestData.weighIn(81, at: TestData.evening(daysAgo: 5))])
        #expect(store.entries.map(\.payload) == [.weight(kg: 80), .weight(kg: 81)])
    }

    @Test func cachedQueriesAndChangeCallbackFollowEdits() {
        let store = EntryStore()
        var changes = 0
        store.onChange = { changes += 1 }
        store.add([TestData.loggedRun(at: .now, km: 5, seconds: 1500), TestData.weighIn(80, at: .now)])
        #expect(store.workouts.count == 1)
        #expect(store.weights.count == 1)
        #expect(changes == 1)  // one notification per add, not one per internal step

        var edited = store.entries[1]
        edited.date = .now.addingTimeInterval(60)
        store.update(edited)
        #expect(changes == 2)
    }

    @Test func weightIsComparedWithTheClosestWeighInToAWeekAgo() throws {
        let store = EntryStore(entries: [
            TestData.weighIn(72.5, at: .now),
            TestData.weighIn(73, at: TestData.evening(daysAgo: 1)),
            TestData.weighIn(82, at: TestData.evening(daysAgo: 240)),
        ])
        let comparison = try #require(store.weightComparison())
        #expect(comparison.reference.kg == 73)  // not the months-old 82 kg
    }

    @Test func mergeSkipsKnownEntries() {
        let existing = TestData.weighIn(80, at: .now)
        let store = EntryStore(entries: [existing])
        let added = store.merge([existing, TestData.weighIn(81, at: TestData.evening(daysAgo: 1))])
        #expect(added == 1)
        #expect(store.entries.count == 2)
    }
}

@Suite("Backups")
struct BackupTests {
    @Test func roundTripsEntriesProfileAndGoals() throws {
        let entries = EntryStore.sample().entries
        var goals = GoalsStore.Goals()
        goals.weeklyRunKm = 25
        let backup = Backup(exportedAt: .now, entries: entries, profile: .init(sex: .male, birthYear: 1996, heightCm: 182), goals: goals)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).json")
        try encoder.encode(backup).write(to: url)
        let restored = try BackupDocument.read(from: url)

        #expect(restored.entries.map(\.id) == entries.map(\.id))
        #expect(restored.entries.map(\.payload) == entries.map(\.payload))
        #expect(restored.profile?.heightCm == 182)
        #expect(restored.goals?.weeklyRunKm == 25)
    }
}

@Suite("Workouts vs runs")
struct WorkoutSplitTests {
    @Test func plainRunsLiveUnderRunningOnly() {
        let run = TestData.loggedRun(at: TestData.evening(daysAgo: 1), km: 5, seconds: 1800)
        let gym = TestData.lift("Rows", sets: 3, reps: 10, kg: 30, daysAgo: 2)
        let ride = LogEntry(date: TestData.evening(daysAgo: 3), payload: .workout(Workout(cardio: [CardioEntry(activity: .ride, distanceKm: 20)])))
        let mixed = LogEntry(date: TestData.evening(daysAgo: 4), payload: .workout(Workout(
            exercises: [ExerciseEntry(name: "Squats", sets: 3, reps: 5, weightKg: 60)],
            cardio: [CardioEntry(activity: .run, distanceKm: 3)]
        )))
        let store = EntryStore(entries: [run, gym, ride, mixed])
        #expect(store.nonRunWorkouts.map(\.entry.id) == [gym.id, ride.id, mixed.id])
    }
}

@Suite("Logging a session in pieces")
struct SessionAppendTests {
    private func workout(_ name: String, at date: Date) -> LogEntry {
        LogEntry(date: date, rawText: name, payload: .workout(Workout(title: name, exercises: [
            ExerciseEntry(name: name, sets: 3, reps: 10, weightKg: 30),
        ])))
    }

    @Test func workoutWithinTheHourIsAddedToTheSession() throws {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Rows", at: start)])
        let saved = store.log([workout("Dips", at: start.addingTimeInterval(40 * 60))])

        #expect(saved.added.isEmpty)
        #expect(store.entries.count == 1)
        let session = try #require(store.workouts.first)
        #expect(session.workout.exercises.map(\.name) == ["Rows", "Dips"])
        #expect(session.workout.title == "Rows")
        #expect(session.entry.date == start)
        #expect(session.entry.rawText == "Rows\nDips")
    }

    @Test func workoutsFurtherApartStaySeparate() {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Rows", at: start)])
        store.log([workout("Dips", at: start.addingTimeInterval(61 * 60))])
        #expect(store.workouts.count == 2)
    }

    @Test func keepSeparateAndNonWorkoutsAreAddedAsIs() {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Rows", at: start)])
        let dips = workout("Dips", at: start.addingTimeInterval(10 * 60))
        store.log([dips, TestData.weighIn(80, at: start)], keepingSeparate: [dips.id])
        #expect(store.workouts.count == 2)
        #expect(store.entries.count == 3)
    }

    @Test func twoNewWorkoutsBothJoinTheSameSession() throws {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Rows", at: start)])
        store.log([workout("Dips", at: start.addingTimeInterval(600)), workout("Curls", at: start.addingTimeInterval(900))])
        let session = try #require(store.workouts.first)
        #expect(store.workouts.count == 1)
        #expect(session.workout.exercises.map(\.name) == ["Rows", "Dips", "Curls"])
    }

    @Test func appendingPersists() throws {
        let url = TestData.temporaryStoreURL()
        let start = TestData.evening(daysAgo: 1)
        let first = try TestData.persistentStore(at: url)
        first.add([workout("Rows", at: start)])
        first.log([workout("Dips", at: start.addingTimeInterval(600))])

        let reopened = try TestData.persistentStore(at: url)
        #expect(reopened.workouts.count == 1)
        #expect(reopened.workouts.first?.workout.exercises.count == 2)
    }

    @Test func aGrownSessionIsRetitledForAllOfIt() async throws {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Chest press", at: start)])
        let saved = store.log([workout("Shoulder press", at: start.addingTimeInterval(600))])
        let renamed = await store.retitle(saved.appended, using: TitleStub(title: "Push day"))

        #expect(renamed.first?.payload.title == "Push day")
        #expect(store.workouts.first?.workout.title == "Push day")
    }

    @Test func aTitleThePersonSetIsKept() async throws {
        let start = TestData.evening(daysAgo: 1)
        var named = workout("Chest press", at: start)
        named.payload = .workout(Workout(title: "Chest", titleIsCustom: true, exercises: [ExerciseEntry(name: "Chest press", sets: 3, reps: 10)]))
        let store = EntryStore(entries: [named])
        let saved = store.log([workout("Flyes", at: start.addingTimeInterval(600))])
        await store.retitle(saved.appended, using: TitleStub(title: "Push day"))

        #expect(store.workouts.first?.workout.title == "Chest")
    }

    @Test func sessionsAlreadyLoggedInPiecesAreRepairedOnce() async throws {
        let start = TestData.evening(daysAgo: 1)
        let store = EntryStore(entries: [workout("Chest press", at: start), workout("Rows", at: start.addingTimeInterval(-86_400))])
        store.log([workout("Flyes", at: start.addingTimeInterval(600))])
        let defaults = try #require(UserDefaults(suiteName: "tests-\(UUID().uuidString)"))

        await store.retitleSessionsLoggedInPieces(using: TitleStub(title: "Push day"), defaults: defaults)
        #expect(store.workouts.map(\.workout.title) == ["Push day", "Rows"])

        await store.retitleSessionsLoggedInPieces(using: TitleStub(title: "Chest day"), defaults: defaults)
        #expect(store.workouts.first?.workout.title == "Push day")
    }
}

/// Names every session the same.
private struct TitleStub: StructuringService {
    let title: String
    var name: String { "Stub" }
    func structure(_ text: String, images: [Data], as kind: EntryKind) async throws -> [StructuredEntry] { [] }
    func revise(_ workout: Workout, instruction: String) async throws -> Workout { workout }
    func title(for workout: Workout) async throws -> String? { title }
}

@Suite("Editing a workout with AI")
struct WorkoutRevisionTests {
    private let original = Workout(
        title: "Pull",
        exercises: [
            ExerciseEntry(name: "Seated rows", sets: 2, reps: 10, weightKg: 34),
            ExerciseEntry(name: "Lat pulldowns", sets: 2, reps: 12, weightKg: 20),
        ],
        cardio: [CardioEntry(activity: .run, distanceKm: 5)]
    )

    @Test func revisionKeepsTheIDsOfRowsItKept() {
        let revised = Workout(
            title: "Pull",
            exercises: [
                ExerciseEntry(name: "Lat pulldowns", sets: 2, reps: 12, weightKg: 20),
                ExerciseEntry(name: "Seated row", sets: 2, reps: 10, weightKg: 36),
                ExerciseEntry(name: "Dips", sets: 3, reps: 8),
            ],
            cardio: [CardioEntry(activity: .run, distanceKm: 6)]
        ).keepingIDs(of: original)

        #expect(revised.exercises[0].id == original.exercises[1].id)
        #expect(revised.exercises[1].id == original.exercises[0].id)
        #expect(!original.exercises.map(\.id).contains(revised.exercises[2].id))
        #expect(revised.cardio[0].id == original.cardio[0].id)
    }

    @Test func aRetitleAskedForCountsAsThePersonsOwn() {
        var retitled = original
        retitled.title = "Back + run"
        #expect(retitled.keepingIDs(of: original).titleIsCustom == true)
        #expect(original.keepingIDs(of: original).titleIsCustom == nil)
    }

    @Test func changesListOnlyWhatMoved() {
        var revised = original
        revised.exercises[0].weightKg = 36
        revised.exercises.append(ExerciseEntry(name: "Dips", sets: 3, reps: 8))
        let lines = WorkoutChanges(from: original, to: revised).lines

        #expect(lines.filter { !$0.isAdded }.map(\.text) == ["Seated rows 2 × 10 · 34 kg"])
        #expect(lines.filter(\.isAdded).map(\.text) == ["Seated rows 2 × 10 · 36 kg", "Dips 3 × 8 · BW"])
        #expect(WorkoutChanges(from: original, to: original).lines.isEmpty)
    }

    @Test func mockAddsExercisesAndRefusesOtherChanges() async throws {
        let mock = MockStructuringService(latency: .zero)
        let revised = try await mock.revise(original, instruction: "add 3x8 dips")
        #expect(revised.exercises.map(\.name) == ["Seated rows", "Lat pulldowns", "Dips"])

        await #expect(throws: MockStructuringService.MockError.self) {
            try await mock.revise(original, instruction: "rows were 36 kg")
        }
    }
}
