import Foundation

/// Offline stand-in for the LLM. It uses a few regexes so the capture flow can be
/// demoed end to end. It's deliberately simple and doesn't understand dates, so every
/// entry defaults to "now"; adjust it in the review step.
struct MockStructuringService: StructuringService {
    var name: String { "Mock (offline)" }
    var latency: Duration = .milliseconds(900)

    /// Can't see photos; a photo-only log becomes a note.
    func structure(_ text: String, images: [Data], as kind: EntryKind) async throws -> [StructuredEntry] {
        try await Task.sleep(for: latency)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return images.isEmpty ? [] : [StructuredEntry(payload: .note("Photo (the offline mock can't read photos)"))]
        }
        return payloads(from: text, as: kind).map { StructuredEntry(payload: $0) }
    }

    /// Can only add: exercises and cardio it recognises in the instruction are appended.
    /// Offline there's nothing better than the title the session already has.
    func title(for workout: Workout) async throws -> String? { nil }

    func revise(_ workout: Workout, instruction: String) async throws -> Workout {
        try await Task.sleep(for: latency)
        var revised = workout
        for fragment in Self.fragments(of: instruction.replacing(#/^add\s+/#.ignoresCase(), with: "")) {
            if let exercise = Self.parseExercise(fragment) {
                revised.exercises.append(exercise)
            } else if let session = Self.parseCardio(fragment) {
                revised.cardio.append(session)
            }
        }
        guard revised != workout else { throw MockError.cantRevise }
        return revised
    }

    enum MockError: LocalizedError {
        case cantRevise

        var errorDescription: String? {
            "The offline mock can only add exercises, like \"add 3x8 dips\". Add an OpenAI key for other changes."
        }
    }

    private func payloads(from text: String, as kind: EntryKind) -> [EntryPayload] {
        if kind == .note {
            return [.note(text)]
        }

        var exercises: [ExerciseEntry] = []
        var cardio: [CardioEntry] = []
        var food: [FoodItem] = []
        var weights: [Double] = []
        var notes: [String] = []

        for fragment in Self.fragments(of: text) {
            switch kind {
            case .food:
                food.append(Self.estimateFood(fragment))
            case .weight:
                if let kg = Self.parseWeight(fragment, loose: true) { weights.append(kg) } else { notes.append(fragment) }
            default:
                if let exercise = Self.parseExercise(fragment) {
                    exercises.append(exercise)
                } else if let session = Self.parseCardio(fragment) {
                    cardio.append(session)
                } else if let kg = Self.parseWeight(fragment, loose: false) {
                    weights.append(kg)
                } else if kind == .auto && Self.looksLikeFood(fragment) {
                    food.append(Self.estimateFood(fragment))
                } else if kind == .workout {
                    // Unrecognised line while logging a workout: keep it as a bodyweight exercise.
                    exercises.append(ExerciseEntry(name: Self.capitalized(fragment), sets: 1, reps: 1))
                } else {
                    notes.append(fragment)
                }
            }
        }

        var result: [EntryPayload] = []
        if !exercises.isEmpty || !cardio.isEmpty {
            result.append(.workout(Workout(exercises: exercises, cardio: cardio)))
        }
        if !food.isEmpty {
            result.append(.meal(Meal(name: Self.mealName(for: text), items: food)))
        }
        result += weights.map { .weight(kg: $0) }
        if !notes.isEmpty {
            result.append(.note(notes.joined(separator: "\n")))
        }
        return result
    }

    // MARK: - Splitting

    /// Splits on newlines, commas, semicolons and "and"/"then", and drops filler like "i".
    /// A comma followed by a digit is a decimal separator ("25,5 km"), not a split.
    static func fragments(of text: String) -> [String] {
        text.split(separator: #/\n|,(?!\d)|;|\s+and\s+|\s+then\s+/#.ignoresCase())
            .map { fragment in
                String(fragment)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacing(#/^(?:and|also|then)\s+/#.ignoresCase(), with: "")
                    .replacing(#/^i\s+/#.ignoresCase(), with: "")
            }
            .filter { !$0.isEmpty }
    }

    // MARK: - Strength: "2x10 34kg seated rows"

    static func parseExercise(_ s: String) -> ExerciseEntry? {
        let pattern = #/^(\d+)\s*[x×]\s*(\d+)\s*(?:(\d+(?:[.,]\d+)?)\s*kg)?\s+(.+)$/#.ignoresCase()
        guard let match = s.wholeMatch(of: pattern),
              let sets = Int(match.1),
              let reps = Int(match.2) else { return nil }
        return ExerciseEntry(
            name: capitalized(String(match.4)),
            sets: sets,
            reps: reps,
            weightKg: match.3.flatMap(number)
        )
    }

    // MARK: - Cardio: "ran 10km in 1h", "cycled 25 km in 1h 10min"

    private static let activities: [(keys: [String], activity: Activity)] = [
        (["ran", "run", "jog"], .run),
        (["cycl", "bike", "rode"], .ride),
        (["swam", "swim"], .swim),
        (["walk", "hike"], .walk),
        (["rowed", "rowing"], .row),
    ]

    static func parseCardio(_ s: String) -> CardioEntry? {
        let lower = s.lowercased()
        guard let activity = activities.first(where: { $0.keys.contains(where: lower.contains) })?.activity else {
            return nil
        }

        let distance = s.firstMatch(of: #/(\d+(?:[.,]\d+)?)\s*km/#.ignoresCase()).flatMap { number($0.1) }

        var duration: TimeInterval?
        let durationPattern = #/(?:in|for)\s+(?:(\d+(?:[.,]\d+)?)\s*h(?:ours?|rs?)?)?\s*(?:(\d+)\s*m(?:in(?:utes?)?)?)?/#.ignoresCase()
        for match in s.matches(of: durationPattern) where match.1 != nil || match.2 != nil {
            let hours = match.1.flatMap(number) ?? 0
            let minutes = match.2.flatMap(number) ?? 0
            duration = hours * 3600 + minutes * 60
            break
        }

        guard distance != nil || duration != nil else { return nil }
        return CardioEntry(activity: activity, distanceKm: distance, duration: duration)
    }

    // MARK: - Body weight: "weighed 82.1 kg"

    static func parseWeight(_ s: String, loose: Bool) -> Double? {
        if let match = s.firstMatch(of: #/(?:weigh(?:ed|t|ing)?|bw|body\s?weight)\D{0,12}?(\d+(?:[.,]\d+)?)/#.ignoresCase()) {
            return number(match.1)
        }
        guard loose, let match = s.firstMatch(of: #/(\d+(?:[.,]\d+)?)/#) else { return nil }
        return number(match.1)
    }

    // MARK: - Food

    private static let foodWords = [
        "ate", "eat", "had", "breakfast", "lunch", "dinner", "snack", "drank",
        "oat", "banana", "egg", "chicken", "rice", "salmon", "coffee", "pizza", "salad", "bread", "yogurt", "apple",
    ]

    private static let foodTable: [(keyword: String, kcal: Int, protein: Double, carbs: Double, fat: Double)] = [
        ("oat", 350, 12, 58, 7),
        ("banana", 105, 1.3, 27, 0.4),
        ("egg", 78, 6, 0.6, 5),
        ("chicken", 330, 62, 0, 7),
        ("rice", 260, 5, 57, 0.5),
        ("salmon", 410, 40, 0, 27),
        ("coffee", 5, 0.3, 0, 0),
        ("pizza", 800, 32, 90, 32),
        ("salad", 180, 4, 12, 13),
        ("protein", 120, 24, 3, 1.5),
        ("bread", 160, 6, 28, 2),
        ("yogurt", 150, 15, 12, 4),
        ("apple", 95, 0.5, 25, 0.3),
    ]

    static func looksLikeFood(_ s: String) -> Bool {
        let lower = s.lowercased()
        return foodWords.contains(where: lower.contains)
    }

    static func estimateFood(_ s: String) -> FoodItem {
        var name = s
            .replacing(#/^(?:ate|had|eaten|drank)\s+/#.ignoresCase(), with: "")
            .replacing(#/\s+for\s+(?:breakfast|lunch|dinner|a\s+snack|snack)$/#.ignoresCase(), with: "")
            .replacing(#/^(?:a|an|some)\s+/#.ignoresCase(), with: "")

        var multiplier = 1.0
        var quantity: String?
        if let match = name.firstMatch(of: #/^(\d+)\s*x?\s+/#.ignoresCase()), let count = Double(match.1) {
            multiplier = count
            quantity = "\(Int(count))×"
            name.removeSubrange(match.range)
        }

        let lower = name.lowercased()
        let base = foodTable.first { lower.contains($0.keyword) } ?? (keyword: "", kcal: 300, protein: 15, carbs: 30, fat: 10)
        return FoodItem(
            name: capitalized(name),
            quantity: quantity,
            kcal: Int(Double(base.kcal) * multiplier),
            proteinG: base.protein * multiplier,
            carbsG: base.carbs * multiplier,
            fatG: base.fat * multiplier
        )
    }

    static func mealName(for text: String) -> String? {
        let lower = text.lowercased()
        for meal in ["breakfast", "lunch", "dinner", "snack"] where lower.contains(meal) {
            return meal.capitalized
        }
        return nil
    }

    // MARK: - Helpers

    nonisolated private static func number(_ s: Substring) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private static func capitalized(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }
}
