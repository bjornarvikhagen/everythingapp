import Foundation

/// Structures free text with an OpenAI model via the Responses API and a strict JSON
/// schema, so the reply always decodes into `[EntryPayload]`.
struct OpenAIStructuringService: StructuringService {
    let client: OpenAIClient

    var name: String { "OpenAI · \(client.model)" }

    static func fromBundle(_ bundle: Bundle = .main) -> OpenAIStructuringService? {
        OpenAIClient.fromBundle(bundle).map(OpenAIStructuringService.init)
    }

    func structure(_ text: String, as kind: EntryKind) async throws -> [StructuredEntry] {
        let reply = try await client.json(
            StructuredReply.self,
            system: Self.instructions,
            user: userMessage(text: text, kind: kind),
            schemaName: "log_entries",
            schema: Self.schema
        )
        return reply.entries.compactMap { entry in
            entry.payload.map { StructuredEntry(payload: $0, date: entry.occurred_at.flatMap(LocalDateTime.parse)) }
        }
    }

    private func userMessage(text: String, kind: EntryKind) -> String {
        let hint = kind == .auto
            ? "Decide the entry kinds yourself."
            : "The user marked this as: \(kind.label.lowercased()). Prefer that kind."
        return """
        Now: \(LocalDateTime.describe(.now)) (local time, \(TimeZone.current.identifier))
        \(hint)

        Log text:
        \(text)
        """
    }

    private static let instructions = """
    You turn a person's quick, messy log text into structured entries for a personal tracking app.

    Entry kinds:
    - workout: strength exercises and/or cardio from one session. Put ALL exercises and cardio \
    mentioned in one message into a SINGLE workout entry. "2x10 34kg seated rows" means 2 sets \
    of 10 reps at 34 kg. Use weight_kg null for bodyweight moves. Convert lbs to kg. Give the \
    workout a short title like "Pull + run" or "Leg day". Exercise names are concise and in \
    sentence case, e.g. "Lat pulldowns".
    - meal: food or drink eaten. One entry per meal; each food is an item. Estimate kcal and \
    protein/carbs/fat in grams for realistic portions when not given. quantity is short, like \
    "2", "200 g" or "1 bowl", or null when not stated. Title is the meal name \
    (Breakfast, Lunch, Dinner, Snack) if stated or obvious from context, otherwise null.
    - weight: a body-weight measurement in kg.
    - note: anything that is none of the above. Keep the user's wording.

    Timing: occurred_at is when the entry happened, in local time as "YYYY-MM-DDTHH:MM" \
    (no seconds, no timezone), resolved against the current local time given below. Logs \
    describe the past, so a weekday name means its most recent occurrence: "tuesday" said on \
    a Thursday is two days ago, and "tuesday last week" is the Tuesday of the previous week. \
    "yesterday at 18:00" → yesterday's date with 18:00. If only a day is given, use 12:00 \
    (or a typical time for the meal, e.g. 08:00 for breakfast). If no time or day is \
    mentioned, occurred_at is null. Entries in one message usually share the same time.

    Fill only the fields for the entry's kind; use empty arrays and nulls for the rest. \
    Never invent activities that weren't mentioned.
    """

    // MARK: - Schema (strict mode: every property required, nullables via type unions)

    private static let schema: [String: Any] = {
        let object = OpenAIClient.object
        let nullableNumber: [String: Any] = ["type": ["number", "null"]]
        let nullableString: [String: Any] = ["type": ["string", "null"]]

        let exercise = object([
            "name": ["type": "string"],
            "sets": ["type": "integer"],
            "reps": ["type": "integer"],
            "weight_kg": nullableNumber,
        ])
        let cardio = object([
            "activity": ["type": "string", "enum": ["Run", "Ride", "Swim", "Walk", "Row", "Other"]],
            "distance_km": nullableNumber,
            "duration_minutes": nullableNumber,
        ])
        let food = object([
            "name": ["type": "string"],
            "quantity": nullableString,
            "kcal": ["type": "integer"],
            "protein_g": ["type": "number"],
            "carbs_g": ["type": "number"],
            "fat_g": ["type": "number"],
        ])
        let entry = object([
            "kind": ["type": "string", "enum": ["workout", "meal", "weight", "note"]],
            "occurred_at": nullableString,
            "title": nullableString,
            "exercises": ["type": "array", "items": exercise],
            "cardio": ["type": "array", "items": cardio],
            "food_items": ["type": "array", "items": food],
            "weight_kg": nullableNumber,
            "note": nullableString,
        ])
        return object(["entries": ["type": "array", "items": entry]])
    }()
}

// MARK: - Wire types

private struct StructuredReply: Decodable {
    struct Entry: Decodable {
        struct Exercise: Decodable {
            let name: String
            let sets: Int
            let reps: Int
            let weight_kg: Double?
        }
        struct Cardio: Decodable {
            let activity: String
            let distance_km: Double?
            let duration_minutes: Double?
        }
        struct Food: Decodable {
            let name: String
            let quantity: String?
            let kcal: Int
            let protein_g: Double
            let carbs_g: Double
            let fat_g: Double
        }

        let kind: String
        let occurred_at: String?
        let title: String?
        let exercises: [Exercise]
        let cardio: [Cardio]
        let food_items: [Food]
        let weight_kg: Double?
        let note: String?

        var payload: EntryPayload? {
            switch kind {
            case "workout":
                let workout = Workout(
                    title: title,
                    exercises: exercises.map {
                        ExerciseEntry(name: $0.name, sets: $0.sets, reps: $0.reps, weightKg: $0.weight_kg)
                    },
                    cardio: cardio.map {
                        CardioEntry(activity: $0.activity, distanceKm: $0.distance_km, duration: $0.duration_minutes.map { $0 * 60 })
                    }
                )
                return workout.exercises.isEmpty && workout.cardio.isEmpty ? nil : .workout(workout)
            case "meal":
                let items = food_items.map {
                    FoodItem(name: $0.name, quantity: $0.quantity, kcal: $0.kcal, proteinG: $0.protein_g, carbsG: $0.carbs_g, fatG: $0.fat_g)
                }
                return items.isEmpty ? nil : .meal(Meal(name: title, items: items))
            case "weight":
                return weight_kg.map { .weight(kg: $0) }
            default:
                return note.map { .note($0) }
            }
        }
    }

    let entries: [Entry]
}
