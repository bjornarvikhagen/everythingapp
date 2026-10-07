import Foundation
import SwiftData
import Testing
@testable import EverythingApp

@Suite("Entry store (SwiftData)")
struct EntryStoreTests {
    private func store(at url: URL) throws -> EntryStore {
        EntryStore(container: try ModelContainer(for: EntryRecord.self, configurations: ModelConfiguration(url: url)))
    }

    @Test func addEditAndDeleteSurviveARestart() throws {
        let url = TestData.temporaryStoreURL()
        var entry = TestData.weighIn(80, at: TestData.evening(daysAgo: 1))
        let note = LogEntry(date: .now, payload: .note("ankle sore"))

        let first = try store(at: url)
        first.add([entry, note])
        entry.payload = .weight(kg: 79.5)
        first.update(entry)
        first.remove(note)

        let reopened = try store(at: url)
        #expect(reopened.entries.map(\.payload) == [.weight(kg: 79.5)])
    }

    @Test func reloadPicksUpWritesFromElsewhere() throws {
        let url = TestData.temporaryStoreURL()
        let app = try store(at: url)
        let siri = try store(at: url)  // e.g. the Log anything shortcut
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
