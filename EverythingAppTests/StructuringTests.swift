import Foundation
import Testing
@testable import EverythingApp

@Suite("Offline log structuring")
struct MockStructuringTests {
    @Test func splitsTextIntoFragments() {
        let text = "2x10 34kg seated rows\n2x12 20kg lat pulldowns, and i ran 10km in 1h"
        #expect(MockStructuringService.fragments(of: text) == ["2x10 34kg seated rows", "2x12 20kg lat pulldowns", "ran 10km in 1h"])
    }

    @Test func decimalCommaIsNotASeparator() {
        #expect(MockStructuringService.fragments(of: "cycled 25,5 km in 1h 10min") == ["cycled 25,5 km in 1h 10min"])
    }

    @Test func parsesSetsRepsAndWeight() throws {
        let exercise = try #require(MockStructuringService.parseExercise("2x10 34kg seated rows"))
        #expect(exercise.name == "Seated rows")
        #expect(exercise.sets == 2)
        #expect(exercise.reps == 10)
        #expect(exercise.weightKg == 34)
    }

    @Test func bodyweightExerciseHasNoWeight() throws {
        let exercise = try #require(MockStructuringService.parseExercise("3x12 dips"))
        #expect(exercise.weightKg == nil)
    }

    @Test func parsesCardioDistanceAndDuration() throws {
        let ride = try #require(MockStructuringService.parseCardio("cycled 25,5 km in 1h 10min"))
        #expect(ride.activity == .ride)
        #expect(ride.distanceKm == 25.5)
        #expect(ride.duration == 4200)
    }

    @Test func wordContainingRunWithoutDistanceIsNotARun() {
        #expect(MockStructuringService.parseCardio("had brunch") == nil)
    }

    @Test func structuresTheExampleAsOneWorkout() async throws {
        let service = MockStructuringService(latency: .zero)
        let result = try await service.structure("2x10 34kg seated rows\n2x12 20kg lat pulldowns, and i ran 10km in 1h", as: .auto)
        #expect(result.count == 1)
        guard case .workout(let workout) = try #require(result.first).payload else {
            Issue.record("Expected a workout")
            return
        }
        #expect(workout.exercises.map(\.name) == ["Seated rows", "Lat pulldowns"])
        #expect(workout.cardio.first?.paceSecondsPerKm == 360)
    }

    @Test func structuresAWeighIn() async throws {
        let result = try await MockStructuringService(latency: .zero).structure("weighed 82.1 kg this morning", as: .auto)
        #expect(result.map(\.payload) == [.weight(kg: 82.1)])
    }

    @Test func noteKindKeepsTheText() async throws {
        let result = try await MockStructuringService(latency: .zero).structure("felt great", as: .note)
        #expect(result.map(\.payload) == [.note("felt great")])
    }
}

@Suite("Local date-time format exchanged with the LLM")
struct LocalDateTimeTests {
    @Test func parsesMinutesAndSeconds() throws {
        let minutes = try #require(LocalDateTime.parse("2026-09-29T18:00"))
        let seconds = try #require(LocalDateTime.parse("2026-09-29T18:00:00"))
        #expect(minutes == seconds)
        #expect(Calendar.current.component(.hour, from: minutes) == 18)
    }

    @Test func rejectsFreeText() {
        #expect(LocalDateTime.parse("last tuesday") == nil)
    }

    @Test func describesWithWeekday() throws {
        let date = try #require(LocalDateTime.parse("2026-09-29T18:00"))
        #expect(LocalDateTime.describe(date) == "Tuesday 2026-09-29 18:00")
    }
}

@Suite("Activity decoding")
struct ActivityTests {
    @Test func savedEntriesWithUnknownActivitiesStillDecode() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","activity":"Kayak","distanceKm":3}"#
        let session = try JSONDecoder().decode(CardioEntry.self, from: Data(json.utf8))
        #expect(session.activity == .other)
    }

    @Test func knownActivitiesRoundTrip() throws {
        let data = try JSONEncoder().encode(CardioEntry(activity: .run, distanceKm: 5))
        #expect(String(decoding: data, as: UTF8.self).contains(#""activity":"Run""#))
        #expect(try JSONDecoder().decode(CardioEntry.self, from: data).activity == .run)
    }
}
