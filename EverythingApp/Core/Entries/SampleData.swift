import Foundation

/// Example entries for SwiftUI previews. The app itself starts empty and persists to disk.
extension EntryStore {
    static func sample(now: Date = .now) -> EntryStore {
        let calendar = Calendar.current
        func ago(days: Int, hours: Double = 0) -> Date {
            calendar.date(byAdding: .day, value: -days, to: now)!.addingTimeInterval(-hours * 3600)
        }

        var entries: [LogEntry] = []

        // Weight: a gentle downward trend over four weeks.
        let wobble: [Double] = [0.2, -0.1, 0.3, 0.0, -0.2, 0.1, 0.25, -0.15, 0.05, 0.1, -0.05, 0.15, 0.0, -0.1, 0.0]
        for (i, day) in stride(from: 28, through: 0, by: -2).enumerated() {
            let kg = 84.1 - Double(28 - day) * 0.06 + wobble[i % wobble.count]
            entries.append(LogEntry(date: ago(days: day, hours: 1), payload: .weight(kg: (kg * 10).rounded() / 10)))
        }

        // Workouts.
        entries.append(LogEntry(
            date: ago(days: 1, hours: 3),
            rawText: "2x10 34kg seated rows\n2x12 20kg lat pulldowns, and i ran 10km in 1h",
            payload: .workout(Workout(
                title: "Pull + run",
                exercises: [
                    ExerciseEntry(name: "Seated rows", sets: 2, reps: 10, weightKg: 34),
                    ExerciseEntry(name: "Lat pulldowns", sets: 2, reps: 12, weightKg: 20),
                ],
                cardio: [CardioEntry(activity: .run, distanceKm: 10, duration: 3600)]
            ))
        ))
        entries.append(LogEntry(
            date: ago(days: 3, hours: 2),
            payload: .workout(Workout(
                title: "Push",
                exercises: [
                    ExerciseEntry(name: "Bench press", sets: 4, reps: 8, weightKg: 70),
                    ExerciseEntry(name: "Overhead press", sets: 3, reps: 10, weightKg: 35),
                    ExerciseEntry(name: "Dips", sets: 3, reps: 12),
                ]
            ))
        ))
        entries.append(LogEntry(
            date: ago(days: 5, hours: 2),
            payload: .workout(Workout(
                title: "Easy run",
                cardio: [CardioEntry(activity: .run, distanceKm: 6.2, duration: 2040)]
            ))
        ))

        // Earlier lifting, so progress, wins and suggestions have history to work from.
        for (days, step) in [(24, 0.0), (17, 2.5), (10, 5.0)] {
            entries.append(LogEntry(date: ago(days: days, hours: 2), payload: .workout(Workout(
                title: "Push",
                exercises: [ExerciseEntry(name: "Bench press", sets: 4, reps: 8, weightKg: 62.5 + step)]
            ))))
        }
        for (days, kg) in [(20, 90.0), (13, 95.0), (6, 100.0)] {
            entries.append(LogEntry(date: ago(days: days, hours: 2), payload: .workout(Workout(
                title: "Legs",
                exercises: [ExerciseEntry(name: "Squat", sets: 3, reps: 5, weightKg: kg)]
            ))))
        }
        for (days, kg) in [(15, 30.0), (8, 32.0)] {
            entries.append(LogEntry(date: ago(days: days, hours: 2), payload: .workout(Workout(
                title: "Pull",
                exercises: [ExerciseEntry(name: "Seated rows", sets: 2, reps: 10, weightKg: kg)]
            ))))
        }

        // Meals today.
        entries.append(LogEntry(
            date: ago(days: 0, hours: 2),
            rawText: "chicken, rice and a salad for lunch",
            payload: .meal(Meal(name: "Lunch", items: [
                FoodItem(name: "Chicken breast", quantity: "200 g", kcal: 330, proteinG: 62, carbsG: 0, fatG: 7),
                FoodItem(name: "Rice", quantity: "1 cup", kcal: 260, proteinG: 5, carbsG: 57, fatG: 0.5),
                FoodItem(name: "Salad", kcal: 180, proteinG: 4, carbsG: 12, fatG: 13),
            ]))
        ))
        entries.append(LogEntry(
            date: ago(days: 0, hours: 5),
            rawText: "oatmeal with a banana and coffee",
            payload: .meal(Meal(name: "Breakfast", items: [
                FoodItem(name: "Oatmeal", quantity: "1 bowl", kcal: 350, proteinG: 12, carbsG: 58, fatG: 7),
                FoodItem(name: "Banana", kcal: 105, proteinG: 1.3, carbsG: 27, fatG: 0.4),
                FoodItem(name: "Coffee", kcal: 5, proteinG: 0.3, carbsG: 0, fatG: 0),
            ]))
        ))

        entries.append(LogEntry(
            date: ago(days: 0, hours: 4),
            payload: .note("Shoulder felt a bit tight on overhead press — go lighter next week.")
        ))

        return EntryStore(entries: entries)
    }
}
