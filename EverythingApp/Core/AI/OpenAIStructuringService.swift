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

    func revise(_ workout: Workout, instruction: String) async throws -> Workout {
        let current = String(decoding: try JSONEncoder().encode(WireWorkout(workout)), as: UTF8.self)
        let reply = try await client.json(
            WireWorkout.self,
            system: Self.reviseInstructions,
            user: """
            Current workout:
            \(current)

            Change:
            \(instruction)
            """,
            schemaName: "workout",
            schema: Self.workoutSchema
        )
        return reply.workout
    }

    func title(for workout: Workout) async throws -> String? {
        let current = String(decoding: try JSONEncoder().encode(WireWorkout(workout)), as: UTF8.self)
        let reply = try await client.json(
            TitleReply.self,
            system: Self.titleInstructions,
            user: current,
            schemaName: "workout_title",
            schema: OpenAIClient.object(["title": ["type": "string"]])
        )
        let title = reply.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private struct TitleReply: Decodable {
        let title: String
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

    private static let reviseInstructions = """
    You edit one logged workout in a personal tracking app. You get the workout as JSON and \
    a change the person describes in their own words. Return the whole workout with the \
    change applied, in the same format.

    Change only what the person asks for and keep every other exercise, cardio session and \
    value exactly as it was, in the same order. They may fix numbers ("rows were 36 kg", \
    "it was 3 sets, not 2"), add things ("add 3x8 dips", "also 20 min on the bike"), remove \
    things ("drop the plank"), rename, or retitle the session. "2x10 34kg seated rows" \
    means 2 sets of 10 reps at 34 kg; use weight_kg null for bodyweight moves; convert lbs \
    to kg. New exercise names are concise and in sentence case. For cardio, durations are \
    in minutes; effort is RPE 1–10 and pain_level 0–10, null when unknown.
    """

    private static let titleInstructions = """
    You name one logged workout in a personal tracking app. You get the whole session as \
    JSON, often logged a few exercises at a time. Reply with a short title that covers all \
    of it, not just the first exercise: two to four words in sentence case, like "Pull + \
    run", "Push day", "Chest + shoulders" or "Leg day".
    """

    // MARK: - Schema (strict mode: every property required, nullables via type unions)

    private static let nullableNumber: [String: Any] = ["type": ["number", "null"]]
    private static let nullableString: [String: Any] = ["type": ["string", "null"]]

    private static let exerciseSchema = OpenAIClient.object([
        "name": ["type": "string"],
        "sets": ["type": "integer"],
        "reps": ["type": "integer"],
        "weight_kg": nullableNumber,
    ])

    private static let cardioSchema = OpenAIClient.object([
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

    private static let workoutSchema = OpenAIClient.object([
        "title": nullableString,
        "exercises": ["type": "array", "items": exerciseSchema],
        "cardio": ["type": "array", "items": cardioSchema],
    ])

    private static let schema: [String: Any] = {
        let object = OpenAIClient.object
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
            "exercises": ["type": "array", "items": exerciseSchema],
            "cardio": ["type": "array", "items": cardioSchema],
            "food_items": ["type": "array", "items": food],
            "weight_kg": nullableNumber,
            "note": nullableString,
        ])
        return object(["entries": ["type": "array", "items": entry]])
    }()
}

// MARK: - Wire types

/// A workout as the model reads and writes it. Encodable too, so a logged workout can be
/// sent back for revising.
private struct WireWorkout: Codable {
    struct Exercise: Codable {
        let name: String
        let sets: Int
        let reps: Int
        let weight_kg: Double?
    }
    struct Cardio: Codable {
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

    let title: String?
    let exercises: [Exercise]
    let cardio: [Cardio]

    init(title: String?, exercises: [Exercise], cardio: [Cardio]) {
        self.title = title
        self.exercises = exercises
        self.cardio = cardio
    }

    init(_ workout: Workout) {
        title = workout.title
        exercises = workout.exercises.map {
            Exercise(name: $0.name, sets: $0.sets, reps: $0.reps, weight_kg: $0.weightKg)
        }
        cardio = workout.cardio.map {
            Cardio(
                activity: $0.activity.rawValue,
                distance_km: $0.distanceKm,
                duration_minutes: $0.duration.map { $0 / 60 },
                run_type: $0.runType?.rawValue,
                avg_heart_rate: $0.avgHeartRate,
                max_heart_rate: $0.maxHeartRate,
                elevation_gain_m: $0.elevationGainM,
                effort: $0.effort,
                pain_level: $0.painLevel,
                pain_area: $0.painArea
            )
        }
    }

    var workout: Workout {
        Workout(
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
    }
}

private struct StructuredReply: Decodable {
    struct Entry: Decodable {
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
        let exercises: [WireWorkout.Exercise]
        let cardio: [WireWorkout.Cardio]
        let food_items: [Food]
        let weight_kg: Double?
        let note: String?

        var payload: EntryPayload? {
            switch kind {
            case "workout":
                let workout = WireWorkout(title: title, exercises: exercises, cardio: cardio).workout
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
