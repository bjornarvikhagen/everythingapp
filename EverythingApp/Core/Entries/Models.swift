import Foundation

// Typed shapes the LLM turns free text into. Codable because the database stores each
// entry's payload as JSON (see EntryRecord).

nonisolated struct ExerciseEntry: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var sets: Int
    var reps: Int
    var weightKg: Double?

    var volumeKg: Double { Double(sets * reps) * (weightKg ?? 0) }
    /// "34 kg", or "BW" for bodyweight.
    var loadText: String { weightKg.map(Fmt.kg) ?? "BW" }
}

nonisolated enum Activity: String, Codable, CaseIterable, Identifiable {
    case run = "Run", ride = "Ride", swim = "Swim", walk = "Walk", row = "Row", other = "Other"

    var id: String { rawValue }
    var label: String { rawValue }

    var icon: String {
        switch self {
        case .run: "figure.run"
        case .ride: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .row: "figure.rower"
        case .walk: "figure.walk"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Covered on foot, so it also shows up as steps.
    var isOnFoot: Bool { self == .run || self == .walk }

    /// Saved entries store the raw text; anything unknown becomes `.other` rather than
    /// failing to decode the whole entry.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Activity(rawValue: raw) ?? .other
    }
}

nonisolated struct CardioEntry: Identifiable, Hashable, Codable {
    var id = UUID()
    var activity: Activity
    var distanceKm: Double?
    var duration: TimeInterval?
    // Optional detail, mostly for runs. Optional so entries saved before these existed
    // still decode.
    var runType: RunType?
    var avgHeartRate: Int?
    var maxHeartRate: Int?
    var elevationGainM: Double?
    /// How it felt: effort as RPE 1–10, and any pain afterwards (0–10, plus where).
    var effort: Int?
    var painLevel: Int?
    var painArea: String?

    var paceSecondsPerKm: Double? {
        guard let distanceKm, let duration, distanceKm > 0 else { return nil }
        return duration / distanceKm
    }

    /// "Tempo · 4:48 /km · avg 158 bpm · ↑ 85 m · RPE 6"
    var detailText: String {
        var parts: [String] = []
        if let runType { parts.append(runType.label) }
        if let pace = paceSecondsPerKm { parts.append(Fmt.pace(pace)) }
        if let avgHeartRate { parts.append("avg \(avgHeartRate) bpm") }
        if let maxHeartRate { parts.append("max \(maxHeartRate)") }
        if let elevationGainM { parts.append("↑ \(Int(elevationGainM)) m") }
        if let feel = Fmt.feel(effort: effort, painLevel: painLevel, painArea: painArea) { parts.append(feel) }
        return parts.joined(separator: " · ")
    }
}

nonisolated enum RunType: String, Codable, CaseIterable, Identifiable {
    case easy, long, tempo, intervals, race, recovery

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

nonisolated struct Workout: Hashable, Codable {
    var title: String?
    /// The person named it (in the editor or a prompt edit). Otherwise the title is the
    /// AI's, and is rewritten when the session grows.
    var titleIsCustom: Bool?
    var exercises: [ExerciseEntry] = []
    var cardio: [CardioEntry] = []

    var totalVolumeKg: Double { exercises.reduce(0) { $0 + $1.volumeKg } }

    /// Only runs: shown under Running, not Workouts.
    var isRunOnly: Bool {
        exercises.isEmpty && !cardio.isEmpty && cardio.allSatisfy { $0.activity == .run }
    }

    /// "2 exercises · 10 km run"
    var summary: String {
        var parts: [String] = []
        if !exercises.isEmpty {
            parts.append(exercises.count == 1 ? exercises[0].name : "\(exercises.count) exercises")
        }
        for c in cardio {
            if let d = c.distanceKm {
                parts.append("\(Fmt.km(d)) \(c.activity.label.lowercased())")
            } else if let t = c.duration {
                parts.append("\(Fmt.duration(t)) \(c.activity.label.lowercased())")
            } else {
                parts.append(c.activity.label)
            }
        }
        return parts.joined(separator: " · ")
    }

    /// This session with another one's exercises and cardio added after its own. Keeps
    /// this title, if it has one, unless only the other's was named by the person.
    func appending(_ other: Workout) -> Workout {
        let otherNamed = other.titleIsCustom == true && titleIsCustom != true
        return Workout(
            title: otherNamed ? other.title : title ?? other.title,
            titleIsCustom: otherNamed ? true : titleIsCustom,
            exercises: exercises + other.exercises,
            cardio: cardio + other.cardio
        )
    }

    /// A revision of this workout (e.g. from the LLM, which hands back fresh ids) with the
    /// ids of the rows it kept, so exercise history and run records still line up. Rows
    /// are matched by exercise name or activity, in order. A changed title was asked for,
    /// so it counts as the person's own.
    func keepingIDs(of original: Workout) -> Workout {
        var revised = self
        revised.titleIsCustom = title != original.title ? true : original.titleIsCustom
        var exerciseIDs = original.exercises
        for index in revised.exercises.indices {
            let key = ExerciseHistory.key(for: revised.exercises[index].name)
            if let match = exerciseIDs.firstIndex(where: { ExerciseHistory.key(for: $0.name) == key }) {
                revised.exercises[index].id = exerciseIDs.remove(at: match).id
            }
        }
        var cardioIDs = original.cardio
        for index in revised.cardio.indices {
            if let match = cardioIDs.firstIndex(where: { $0.activity == revised.cardio[index].activity }) {
                revised.cardio[index].id = cardioIDs.remove(at: match).id
            }
        }
        return revised
    }
}

nonisolated struct FoodItem: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var quantity: String?
    var kcal: Int
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
}

nonisolated struct Meal: Hashable, Codable {
    var name: String?
    var items: [FoodItem]

    var kcal: Int { items.reduce(0) { $0 + $1.kcal } }
    var proteinG: Double { items.reduce(0) { $0 + $1.proteinG } }
    var carbsG: Double { items.reduce(0) { $0 + $1.carbsG } }
    var fatG: Double { items.reduce(0) { $0 + $1.fatG } }
}

nonisolated enum EntryPayload: Hashable, Codable {
    case workout(Workout)
    case meal(Meal)
    case weight(kg: Double)
    case note(String)

    var kind: EntryKind {
        switch self {
        case .workout: .workout
        case .meal: .food
        case .weight: .weight
        case .note: .note
        }
    }
}

/// What the user says they're logging. `.auto` lets the structurer decide.
nonisolated enum EntryKind: String, CaseIterable, Identifiable {
    case auto, workout, food, weight, note

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Auto"
        case .workout: "Workout"
        case .food: "Food"
        case .weight: "Weight"
        case .note: "Note"
        }
    }

    var icon: String {
        switch self {
        case .auto: "sparkles"
        case .workout: "figure.strengthtraining.traditional"
        case .food: "fork.knife"
        case .weight: "scalemass"
        case .note: "note.text"
        }
    }
}

nonisolated struct LogEntry: Identifiable, Hashable, Codable {
    var id = UUID()
    var date: Date
    /// The original text the user typed, kept so entries can be re-structured later.
    var rawText: String?
    var payload: EntryPayload
}
