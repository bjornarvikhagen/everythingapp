import Foundation

/// A lifting victory, tied to the logged workout that earned it: a personal record on an
/// exercise, a plate or rep milestone, or a workout-wide record.
///
/// Records need an earlier session to beat, so the first time an exercise is logged sets
/// the baseline rather than a record.
struct LiftWin: Identifiable, Hashable {
    enum Kind: Hashable {
        /// Heaviest weight on the exercise.
        case heaviest
        /// Best estimated one-rep max (Epley), e.g. more reps at the same weight.
        case estimatedMax
        /// More reps than ever at this weight or heavier; bodyweight: most reps.
        case reps
        /// Most volume on the exercise in one session.
        case volume
        /// First lift with this many 20 kg plates a side on a 20 kg bar: 1 = 60 kg, 2 = 100 kg.
        case plates(Int)
        /// Bodyweight: first set of this many reps.
        case repMilestone(Int)
        /// Most volume lifted in one workout.
        case sessionVolume
        /// All-time volume passed this many tonnes.
        case tonnage(Int)
    }

    let kind: Kind
    let date: Date
    let entryID: LogEntry.ID
    /// The exercise, for per-exercise wins.
    var exercise: String? = nil
    var exerciseKey: String? = nil
    /// What was lifted: "100 kg × 5", "12 reps", "4 320 kg".
    let value: String

    var id: String { "\(entryID)|\(exerciseKey ?? "")|\(kind)" }

    /// "Weight PR", "2 plates"
    var label: String {
        switch kind {
        case .heaviest: "Weight PR"
        case .estimatedMax: "Est. 1RM PR"
        case .reps: "Rep PR"
        case .volume: "Volume PR"
        case .plates(let n): n == 1 ? "1 plate" : "\(n) plates"
        case .repMilestone(let n): "\(n) reps"
        case .sessionVolume: "Biggest session"
        case .tonnage(let t): "\(Fmt.number(t)) t lifted"
        }
    }

    /// For badges and lists: "Bench press · Weight PR", or the label alone.
    var title: String {
        exercise.map { "\($0) · \(label)" } ?? label
    }

    /// Short, for chips: "Bench press PR", "Squat 2 plates", "50 t lifted".
    var badge: String {
        guard let exercise else { return label }
        switch kind {
        case .heaviest: return "\(exercise) PR"
        case .estimatedMax: return "\(exercise) 1RM PR"
        case .reps: return "\(exercise) rep PR"
        case .volume: return "\(exercise) volume PR"
        default: return "\(exercise) \(label)"
        }
    }

    /// Which win to show when there's room for one: milestones over records.
    var rank: Int {
        switch kind {
        case .plates(let n): 100 + n
        case .tonnage: 90
        case .heaviest: 80
        case .repMilestone: 75
        case .estimatedMax: 70
        case .reps: 60
        case .sessionVolume: 50
        case .volume: 40
        }
    }

    var icon: String {
        switch kind {
        case .plates, .tonnage, .repMilestone: "medal.fill"
        default: "trophy.fill"
        }
    }
}

extension LiftWin {
    static let tonnageMilestones = [10, 25, 50, 100, 250, 500, 1_000, 2_500, 5_000, 10_000]
    static let repMilestones = [10, 15, 20, 25, 30, 40, 50]

    /// Every win in the log, newest first.
    static func all(from entries: [LogEntry], exercises: [ExerciseHistory]) -> [LiftWin] {
        let wins = exercises.flatMap(exerciseWins) + workoutWins(entries)
        return wins.sorted { ($0.date, $0.rank) > ($1.date, $1.rank) }
    }

    /// The best win per exercise per workout (a weight PR that's also a plate milestone
    /// shows once, as the milestone), newest first.
    static func headlines(_ wins: [LiftWin]) -> [LiftWin] {
        var seen: Set<String> = []
        return wins
            .sorted { ($0.date, $0.rank) > ($1.date, $1.rank) }
            .filter { seen.insert("\($0.entryID)|\($0.exerciseKey ?? "\($0.kind)")").inserted }
    }

    private static func exerciseWins(_ history: ExerciseHistory) -> [LiftWin] {
        var wins: [LiftWin] = []
        let platesApply = usesPlates(history.key)
        for (index, session) in history.sessions.enumerated() where index > 0 {
            guard let entryID = session.entryID else { continue }
            let earlier = history.sessions[..<index]
            func win(_ kind: Kind, _ value: String) {
                wins.append(LiftWin(kind: kind, date: session.date, entryID: entryID, exercise: history.name, exerciseKey: history.key, value: value))
            }

            if let kg = session.weightKg {
                let lifted = Fmt.lift(kg, reps: session.reps)
                let heaviestBefore = earlier.compactMap(\.weightKg).max() ?? 0
                if kg > heaviestBefore {
                    win(.heaviest, lifted)
                }
                if let max = session.estimatedMax, max > (earlier.compactMap(\.estimatedMax).max() ?? 0) {
                    win(.estimatedMax, "\(lifted) · est. 1RM \(Fmt.kg(max.rounded()))")
                }
                // Reps at this weight or heavier, once there's an earlier set to compare with.
                let repsBefore = earlier.filter { ($0.weightKg ?? 0) >= kg }.map(\.reps).max()
                if let repsBefore, session.reps > repsBefore {
                    win(.reps, lifted)
                }
                if platesApply, plates(kg) > plates(heaviestBefore) {
                    win(.plates(plates(kg)), Fmt.kg(kg))
                }
            } else {
                let repsBefore = earlier.filter { $0.weightKg == nil }.map(\.reps).max() ?? 0
                if session.reps > repsBefore {
                    win(.reps, "\(session.reps) reps")
                }
                if let milestone = repMilestones.last(where: { session.reps >= $0 && repsBefore < $0 }) {
                    win(.repMilestone(milestone), "\(session.reps) reps")
                }
            }
            if session.volumeKg > 0, session.volumeKg > (earlier.map(\.volumeKg).max() ?? 0) {
                win(.volume, Fmt.kg(session.volumeKg))
            }
        }
        return wins
    }

    private static func workoutWins(_ entries: [LogEntry]) -> [LiftWin] {
        var wins: [LiftWin] = []
        var biggest = 0.0
        var total = 0.0
        let workouts = entries.compactMap { entry -> (LogEntry, Double)? in
            guard case .workout(let workout) = entry.payload, workout.totalVolumeKg > 0 else { return nil }
            return (entry, workout.totalVolumeKg)
        }
        for (entry, volume) in workouts.sorted(by: { $0.0.date < $1.0.date }) {
            if biggest > 0, volume > biggest {
                wins.append(LiftWin(kind: .sessionVolume, date: entry.date, entryID: entry.id, value: Fmt.kg(volume)))
            }
            biggest = max(biggest, volume)
            let before = total
            total += volume
            if let tonnes = tonnageMilestones.last(where: { before < Double($0) * 1000 && total >= Double($0) * 1000 }) {
                wins.append(LiftWin(kind: .tonnage(tonnes), date: entry.date, entryID: entry.id, value: Fmt.kg(total)))
            }
        }
        return wins
    }

    /// 20 kg plates a side on a 20 kg bar.
    static func plates(_ kg: Double) -> Int {
        max(0, Int(((kg - 20) / 40).rounded(.down)))
    }

    /// The bar loaded with this many 20 kg plates a side.
    static func weight(plates: Int) -> Double {
        20 + 40 * Double(plates)
    }

    /// Plate milestones only mean something on barbell lifts.
    static func usesPlates(_ key: String) -> Bool {
        let barbell = ["bench", "squat", "deadlift", "overhead press", "ohp", "military press", "barbell", "clean", "snatch", "hip thrust"]
        let notBarbell = ["dumbbell", "db ", "machine", "leg press", "cable", "goblet"]
        return barbell.contains(where: key.contains) && !notBarbell.contains(where: key.contains)
    }
}
