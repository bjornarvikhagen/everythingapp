import Foundation

/// Structures free text with an OpenAI model via the Responses API and a strict JSON
/// schema, so the reply always decodes into `[EntryPayload]`.
struct OpenAIStructuringService: StructuringService {
    let client: OpenAIClient

    var name: String { "OpenAI · \(client.model)" }

    static func fromBundle(_ bundle: Bundle = .main) -> OpenAIStructuringService? {
        OpenAIClient.fromBundle(bundle).map(OpenAIStructuringService.init)
    }

    func structure(_ text: String, images: [Data], as kind: EntryKind) async throws -> [StructuredEntry] {
        let reply = try await client.json(
            StructuredReply.self,
            system: Self.instructions,
            user: userMessage(text: text, kind: kind, photos: images.count),
            images: images,
            schemaName: "log_entries",
            schema: Self.schema
        )
        return reply.entries.compactMap { entry in
            entry.payload.map { StructuredEntry(payload: $0, date: entry.occurred_at.flatMap(LocalDateTime.parse)) }
        }
    }

    private func userMessage(text: String, kind: EntryKind, photos: Int) -> String {
        let hint = kind == .auto
            ? "Decide the entry kinds yourself."
            : "The user marked this as: \(kind.label.lowercased()). Prefer that kind."
        return """
        Now: \(LocalDateTime.describe(.now)) (local time, \(TimeZone.current.identifier))
        \(hint)

        \(photos > 0 ? "Photos attached: \(photos)." : "")
        Log text:
        \(text.isEmpty ? "(none, use the photo)" : text)
        """
    }

    private static let instructions = """
    You turn a person's quick, messy log text into structured entries for a personal tracking app.

    Entry kinds:
    - workout: strength exercises and/or cardio from one session. Put ALL exercises and cardio \
    mentioned in one message into a SINGLE workout entry. "2x10 34kg seated rows" means 2 sets \
    of 10 reps at 34 kg. Use weight_kg null for bodyweight moves. Convert lbs to kg. Give the \
    workout a short title like "Pull + run" or "Leg day". Exercise names are concise and in \
    sentence case, e.g. "Lat pulldowns". For runs, also capture run_type (easy, long, tempo, \
    intervals, race, recovery) when the text says or clearly implies it ("easy jog", "parkrun" \
    = race, "4x1km" = intervals), average and max heart rate in bpm, and elevation gain in \
    metres; null when not mentioned. "10k in 48:30" means 10 km in 48.5 minutes. Also \
    capture how a run felt: effort as RPE 1–10 ("easy" ≈ 3, "hard" ≈ 7, "all out" = 10) and \
    pain_level 0–10 with pain_area (short, like "left ankle") when the text mentions pain, \
    niggles or soreness ("small ankle pain" ≈ 2, "could barely walk after" ≈ 7). Use null \
    when not mentioned; "no pain" is pain_level 0.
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

    Photos: a photo is usually a meal. Identify each food you can see, estimate realistic \
    portions, and fill in kcal and macros per item; use the text to correct or add details \
    (e.g. "half of this"). A photo of a scale display is a weigh-in; a gym machine display or a \
    workout summary screen is a workout. Never invent foods you can't see or that the text \
    doesn't mention.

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
            "activity": ["type": "string", "enum": Activity.allCases.map(\.rawValue)],
            "distance_km": nullableNumber,
            "duration_minutes": nullableNumber,
            "run_type": ["type": ["string", "null"], "enum": RunType.allCases.map(\.rawValue) + [NSNull()]],
            "avg_heart_rate": ["type": ["integer", "null"]],
            "max_heart_rate": ["type": ["integer", "null"]],
            "elevation_gain_m": nullableNumber,
            "effort": ["type": ["integer", "null"]],
            "pain_level": ["type": ["integer", "null"]],
            "pain_area": nullableString,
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
            let run_type: String?
            let avg_heart_rate: Int?
            let max_heart_rate: Int?
            let elevation_gain_m: Double?
            let effort: Int?
            let pain_level: Int?
            let pain_area: String?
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
                        CardioEntry(
                            activity: Activity(rawValue: $0.activity) ?? .other,
                            distanceKm: $0.distance_km,
                            duration: $0.duration_minutes.map { $0 * 60 },
                            runType: $0.run_type.flatMap(RunType.init(rawValue:)),
                            avgHeartRate: $0.avg_heart_rate,
                            maxHeartRate: $0.max_heart_rate,
                            elevationGainM: $0.elevation_gain_m,
                            effort: $0.effort.map { min(max($0, 1), 10) },
                            painLevel: $0.pain_level.map { min(max($0, 0), 10) },
                            painArea: $0.pain_area
                        )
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
