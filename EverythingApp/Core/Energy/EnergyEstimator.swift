import Foundation

nonisolated enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female, unspecified

    var id: String { rawValue }

    var label: String {
        switch self {
        case .male: "Male"
        case .female: "Female"
        case .unspecified: "Prefer not to say"
        }
    }
}

/// Rough energy estimates from a body profile. Estimates, not measurements:
/// - Resting energy: Mifflin–St Jeor.
/// - Exercise: METs from the Compendium of Physical Activities (kcal = MET × kg × hours),
///   scaled by speed for runs, walks and rides.
/// - Steps: ~0.5 kcal per kg per km walked, on top of resting energy.
nonisolated struct EnergyEstimator {
    let sex: Sex
    let age: Int
    let heightCm: Double
    let weightKg: Double

    /// Resting energy per day.
    var bmr: Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(age)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        case .unspecified: return base - 78  // midpoint of the two
        }
    }

    var strideMeters: Double { heightCm / 100 * (sex == .female ? 0.413 : 0.415) }

    // MARK: Workouts

    struct WorkoutEstimate {
        /// Active energy: on top of what resting would have burned in those minutes, like
        /// a watch's active calories. The day's resting energy covers the rest.
        var kcal: Double
        var minutes: Double
    }

    func estimate(_ workout: Workout) -> WorkoutEstimate {
        var kcal = 0.0
        var minutes = 0.0

        // Strength: ~3 s per rep plus ~90 s rest per set, at a moderate–vigorous 5 METs.
        for exercise in workout.exercises {
            let setMinutes = (Double(exercise.reps) * 3 + 90) / 60
            let sessionMinutes = Double(exercise.sets) * setMinutes
            minutes += sessionMinutes
            kcal += 5 * weightKg * sessionMinutes / 60
        }

        for session in workout.cardio {
            let profile = Self.cardioProfile(session.activity)
            let hours = session.duration.map { $0 / 3600 }
                ?? session.distanceKm.map { $0 / profile.typicalKmh }
                ?? 0.5
            let kmh = session.distanceKm.flatMap { hours > 0 ? $0 / hours : nil } ?? profile.typicalKmh
            minutes += hours * 60
            kcal += profile.met(kmh) * weightKg * hours
        }
        return WorkoutEstimate(kcal: max(kcal - bmr / 1440 * minutes, 0), minutes: minutes)
    }

    /// Distance covered on foot. Excluded from steps so a logged run isn't counted twice.
    static func onFootKm(_ workout: Workout) -> Double {
        workout.cardio
            .filter(\.activity.isOnFoot)
            .compactMap(\.distanceKm)
            .reduce(0, +)
    }

    /// The part of a logged run or walk the phone also counted as steps. That depends on
    /// whether it was carried (pocket, or on the treadmill console), so this looks at the
    /// steps recorded around the time it was logged, capped at its distance. Without that
    /// detail, assumes the phone was carried.
    private func onFootKmInSteps(_ entry: LogEntry, _ workout: Workout, stepsDuring: ((DateInterval) -> Int?)?) -> Double {
        let km = Self.onFootKm(workout)
        guard km > 0 else { return 0 }
        // The logged time can be the start or the end, so look both ways, plus some slack.
        let seconds = workout.cardio
            .filter(\.activity.isOnFoot)
            .map { $0.duration ?? ($0.distanceKm ?? 0) / Self.cardioProfile($0.activity).typicalKmh * 3600 }
            .reduce(0, +) + 20 * 60
        let window = DateInterval(start: entry.date.addingTimeInterval(-seconds), end: entry.date.addingTimeInterval(seconds))
        guard let steps = stepsDuring?(window) else { return km }
        return min(Double(steps) * strideMeters / 1000, km)
    }

    private struct CardioProfile {
        let typicalKmh: Double
        let met: (Double) -> Double
    }

    private static func cardioProfile(_ activity: Activity) -> CardioProfile {
        switch activity {
        case .run: CardioProfile(typicalKmh: 10) { min(max($0, 6), 19) }  // ≈ 1 MET per km/h
        case .walk: CardioProfile(typicalKmh: 5) { min(max(0.85 * $0 - 0.75, 2.5), 8) }
        case .ride: CardioProfile(typicalKmh: 22) { min(max(0.36 * $0, 4), 16) }
        case .swim: CardioProfile(typicalKmh: 2.5) { _ in 7 }
        case .row: CardioProfile(typicalKmh: 12) { _ in 7 }
        case .other: CardioProfile(typicalKmh: 8) { _ in 6 }
        }
    }

    // MARK: Days

    struct DayEnergy: Identifiable {
        var date: Date
        var resting: Double
        var steps: Double
        /// Workouts' active energy, matching what each shows in the log.
        var training: Double
        var eaten: Int
        /// Active energy measured by Apple Watch. When present it replaces the steps +
        /// training estimates, and `resting` is the Watch's basal reading.
        var measuredActive: Double?

        var id: Date { date }
        var isMeasured: Bool { measuredActive != nil }
        var active: Double { measuredActive ?? steps + training }
        var burned: Double { resting + active }
        /// Negative is a deficit.
        var balance: Double { Double(eaten) - burned }
    }

    /// Energy for one day. Uses Apple Watch measurements when given; otherwise estimates,
    /// where today's resting energy only counts the hours elapsed so far. `stepsDuring`
    /// gives the steps recorded in a stretch of time, to tell whether a logged run is
    /// already in the step count.
    func day(
        _ date: Date, entries: [LogEntry], steps: Int?, stepsDuring: ((DateInterval) -> Int?)? = nil,
        measured: MeasuredEnergy? = nil, now: Date = .now
    ) -> DayEnergy {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let sameDay = entries.filter { $0.date >= start && $0.date < end }

        var workouts: [Workout] = []
        var footKm = 0.0
        var eaten = 0
        for entry in sameDay {
            switch entry.payload {
            case .workout(let workout):
                workouts.append(workout)
                footKm += onFootKmInSteps(entry, workout, stepsDuring: stepsDuring)
            case .meal(let meal): eaten += meal.kcal
            default: break
            }
        }

        let elapsed = calendar.isDate(date, inSameDayAs: now) ? min(now.timeIntervalSince(start) / 86_400, 1) : 1
        let walkedKm = max(Double(steps ?? 0) * strideMeters / 1000 - footKm, 0)

        return DayEnergy(
            date: start,
            resting: measured?.basal ?? bmr * elapsed,
            steps: 0.5 * weightKg * walkedKm,
            training: workouts.map { estimate($0).kcal }.reduce(0, +),
            eaten: eaten,
            measuredActive: measured?.active
        )
    }
}
