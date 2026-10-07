import Foundation

/// A lifting target for one exercise: a weight for a number of reps (85 kg × 5), or reps
/// alone for bodyweight moves. Set in Workouts, stored with the other goals.
nonisolated struct StrengthGoal: Codable, Identifiable, Hashable {
    var id = UUID()
    var exerciseKey: String
    var exercise: String
    /// Nil for bodyweight: a reps goal.
    var targetKg: Double?
    var targetReps: Int
    var deadline: Date?
    var createdAt: Date = .now
    /// Where the lifter stood when the goal was set: est. 1RM, or best reps for bodyweight.
    /// Progress is measured from here.
    var baseline: Double

    /// "85 kg × 5", "15 reps"
    var target: String {
        targetKg.map { "\(Fmt.kg($0)) × \(targetReps)" } ?? "\(targetReps) reps"
    }

    /// What progress is measured on: est. 1RM of the target, or its reps.
    var targetScore: Double {
        targetKg.map { StrengthCoach.estimatedMax($0, reps: targetReps) } ?? Double(targetReps)
    }
}

/// Progressive-overload advice worked out from the lifting log: what to aim for next
/// session, which goals are realistic, and how goals are going. Rules, not an LLM, so it
/// works offline and the numbers are predictable.
enum StrengthCoach {
    nonisolated static func estimatedMax(_ kg: Double, reps: Int) -> Double {
        kg * (1 + Double(reps) / 30)
    }

    /// Double progression: add reps within a range, then add weight and drop to its bottom.
    static func repRange(for reps: Int) -> ClosedRange<Int> {
        switch reps {
        case ...5: 3...5
        case 6...8: 6...8
        case 9...12: 8...12
        default: 12...20
        }
    }

    /// The smallest sensible jump: 5 kg on heavy lower-body lifts, 2.5 kg on most others,
    /// 1 kg on light dumbbell work.
    static func increment(for key: String, at kg: Double) -> Double {
        let lowerBody = ["squat", "deadlift", "leg press", "hip thrust", "lunge", "rdl", "romanian", "calf"]
        if lowerBody.contains(where: key.contains), kg >= 40 { return 5 }
        return kg >= 20 ? 2.5 : 1
    }

    // MARK: Next session

    struct NextSession: Identifiable, Hashable {
        enum Step: Hashable { case addReps, addWeight, deload, addLoad }

        let exerciseKey: String
        let exercise: String
        let sets: Int
        let reps: Int
        let weightKg: Double?
        let step: Step
        /// Why, in a few words: "Hit 10 reps last time".
        let reason: String

        var id: String { exerciseKey }

        /// "3 × 10 @ 36 kg"
        var target: String {
            "\(sets) × \(reps)" + (weightKg.map { " @ \(Fmt.kg($0))" } ?? "")
        }

        /// "+2.5 kg", "+1 rep", "Deload"
        func change(from last: ExerciseHistory.Session) -> String {
            switch step {
            case .addWeight, .addLoad: "+\(Fmt.kg((weightKg ?? 0) - (last.weightKg ?? 0)))"
            case .addReps: "+\(reps - last.reps) rep\(reps - last.reps == 1 ? "" : "s")"
            case .deload: "Deload"
            }
        }
    }

    /// What to aim for next time on this exercise.
    static func nextSession(for history: ExerciseHistory) -> NextSession? {
        guard let last = history.latest else { return nil }
        let sets = max(last.sets, 1)
        func next(reps: Int, kg: Double?, _ step: NextSession.Step, _ reason: String) -> NextSession {
            NextSession(exerciseKey: history.key, exercise: history.name, sets: sets, reps: reps, weightKg: kg, step: step, reason: reason)
        }

        guard let kg = last.weightKg else {
            if last.reps >= 15 {
                return next(reps: 8, kg: 5, .addLoad, "\(last.reps) reps last time: add weight or a harder variation")
            }
            return next(reps: last.reps + 1, kg: nil, .addReps, "One more rep than last time")
        }

        if isStalled(history) {
            let lighter = (kg * 0.9 / 0.5).rounded() * 0.5
            return next(reps: repRange(for: last.reps).upperBound, kg: lighter, .deload, "No progress in 3 sessions: drop 10 %, then build back")
        }
        let range = repRange(for: last.reps)
        let heavier = kg + increment(for: history.key, at: kg)
        // Heavy, low-rep work progresses linearly: same reps, more weight.
        if last.reps <= 5 {
            return next(reps: last.reps, kg: heavier, .addWeight, "Same reps, a little heavier")
        }
        if last.reps >= range.upperBound {
            return next(reps: range.lowerBound, kg: heavier, .addWeight, "Hit \(last.reps) reps: go heavier")
        }
        return next(reps: last.reps + 1, kg: kg, .addReps, "Add a rep, aim for \(range.upperBound)")
    }

    /// Exercises trained in the last six weeks, most recent first, with a next target.
    static func nextSessions(_ exercises: [ExerciseHistory], now: Date = .now) -> [NextSession] {
        let since = now.addingTimeInterval(-42 * 86_400)
        return exercises
            .filter { ($0.latest?.date ?? .distantPast) >= since }
            .compactMap(nextSession)
    }

    /// The last three sessions didn't beat the best before them.
    static func isStalled(_ history: ExerciseHistory) -> Bool {
        let sessions = history.sessions
        guard sessions.count >= 4 else { return false }
        let recent = sessions.suffix(3).compactMap(\.estimatedMax).max() ?? 0
        let before = sessions.dropLast(3).compactMap(\.estimatedMax).max() ?? 0
        return recent > 0 && recent <= before
    }

    // MARK: Goal suggestions

    struct Suggestion: Identifiable, Hashable {
        let exerciseKey: String
        let exercise: String
        let targetKg: Double?
        let targetReps: Int
        let deadline: Date
        let reason: String

        var id: String { exerciseKey }
        var target: String {
            targetKg.map { "\(Fmt.kg($0)) × \(targetReps)" } ?? "\(targetReps) reps"
        }
    }

    /// Weekly change in est. 1RM over the last 12 weeks (least squares), if there's enough
    /// history to tell: three sessions over at least two weeks.
    static func weeklyTrend(_ history: ExerciseHistory, now: Date = .now) -> Double? {
        let since = now.addingTimeInterval(-84 * 86_400)
        let points = history.sessions.compactMap { session -> (Double, Double)? in
            guard session.date >= since, let max = session.estimatedMax else { return nil }
            return (session.date.timeIntervalSince(since) / (7 * 86_400), max)
        }
        guard points.count >= 3,
              let first = points.first?.0, let last = points.last?.0, last - first >= 2 else { return nil }
        let meanX = points.map(\.0).reduce(0, +) / Double(points.count)
        let meanY = points.map(\.1).reduce(0, +) / Double(points.count)
        let covariance = points.reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        let variance = points.reduce(0) { $0 + ($1.0 - meanX) * ($1.0 - meanX) }
        return variance > 0 ? covariance / variance : nil
    }

    /// A realistic goal `weeks` out: the lifter's own est. 1RM trend, kept between 0.5 %
    /// and 2 % a week (1 % without enough history for a trend), at the reps they usually do. Snaps to the next plate milestone on
    /// barbell lifts when it's within reach.
    static func suggestGoal(for history: ExerciseHistory, weeks: Int = 8, now: Date = .now) -> Suggestion? {
        guard let last = history.latest else { return nil }
        let deadline = Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: now) ?? now

        guard last.weightKg != nil, let current = history.bestEstimatedMax else {
            let best = history.sessions.map(\.reps).max() ?? last.reps
            let target = best + max(2, Int((Double(best) * 0.25).rounded()))
            return Suggestion(exerciseKey: history.key, exercise: history.name, targetKg: nil, targetReps: target,
                              deadline: deadline, reason: "About 25 % more than your best \(best) reps")
        }

        let trend = weeklyTrend(history, now: now)
        let rate = trend.map { min(max($0 / current, 0.005), 0.02) } ?? 0.01
        let goalMax = current * (1 + rate * Double(weeks))
        let reps = min(max(last.reps, 1), 12)
        let step = increment(for: history.key, at: last.weightKg ?? 0)
        let bestAtReps = history.sessions.filter { $0.reps >= reps }.compactMap(\.weightKg).max() ?? 0
        var kg = max((goalMax / (1 + Double(reps) / 30) / step).rounded(.down) * step, bestAtReps + step)

        var note = ""
        if LiftWin.usesPlates(history.key) {
            let nextPlate = 20 + 40 * Double(LiftWin.plates(bestAtReps) + 1)
            if nextPlate > kg, estimatedMax(nextPlate, reps: reps) <= goalMax * 1.03 {
                kg = nextPlate
                note = " That's \(LiftWin.plates(nextPlate)) plates."
            }
        }

        let pace = trend.map { $0 > 0 ? "Est. 1RM is up about \(Fmt.kg(($0 * 10).rounded() / 10)) a week" : "Est. 1RM has levelled off" }
            ?? "Not enough history for a trend yet"
        let reason = "\(pace). Planned at \(rate.formatted(.percent.precision(.fractionLength(0...1)))) a week.\(note)"
        return Suggestion(exerciseKey: history.key, exercise: history.name, targetKg: kg, targetReps: reps,
                          deadline: deadline, reason: reason)
    }

    /// Goals worth suggesting: recently trained exercises without one, most sessions first.
    static func suggestions(_ exercises: [ExerciseHistory], goals: [StrengthGoal], limit: Int = 3, now: Date = .now) -> [Suggestion] {
        let taken = Set(goals.map(\.exerciseKey))
        let since = now.addingTimeInterval(-42 * 86_400)
        return exercises
            .filter { !taken.contains($0.key) && ($0.latest?.date ?? .distantPast) >= since }
            .sorted { $0.sessions.count > $1.sessions.count }
            .prefix(limit)
            .compactMap { suggestGoal(for: $0, now: now) }
    }

    /// The goal for a suggestion, starting from where the lifter is now.
    static func goal(from suggestion: Suggestion, history: ExerciseHistory?, now: Date = .now) -> StrengthGoal {
        StrengthGoal(
            exerciseKey: suggestion.exerciseKey, exercise: suggestion.exercise,
            targetKg: suggestion.targetKg, targetReps: suggestion.targetReps,
            deadline: suggestion.deadline, createdAt: now,
            baseline: history.map { score($0, bodyweight: suggestion.targetKg == nil) } ?? 0
        )
    }

    /// Best est. 1RM, or best reps for bodyweight.
    static func score(_ history: ExerciseHistory, bodyweight: Bool, since: Date = .distantPast) -> Double {
        let sessions = history.sessions.filter { $0.date >= since }
        return bodyweight
            ? Double(sessions.map(\.reps).max() ?? 0)
            : sessions.compactMap(\.estimatedMax).max() ?? 0
    }

    // MARK: Goal progress

    struct Progress {
        /// 0…1, from the baseline to the target.
        let fraction: Double
        /// The first session that met the target, if any.
        let achievedAt: Date?
        /// Compared with steady progress to the deadline; nil without a deadline or once met.
        let onTrack: Bool?
        /// Best since the goal was set: "80 kg × 5"
        let best: String?
    }

    static func progress(of goal: StrengthGoal, history: ExerciseHistory?, now: Date = .now) -> Progress {
        let start = Calendar.current.startOfDay(for: goal.createdAt)
        let sessions = history?.sessions.filter { $0.date >= start } ?? []
        let achieved = sessions.first { session in
            session.reps >= goal.targetReps && (goal.targetKg.map { (session.weightKg ?? 0) >= $0 } ?? true)
        }

        let current = max(goal.baseline, history.map { score($0, bodyweight: goal.targetKg == nil, since: start) } ?? 0)
        let span = goal.targetScore - goal.baseline
        let fraction = achieved != nil ? 1 : span > 0 ? min(max((current - goal.baseline) / span, 0), 0.99) : 0

        var onTrack: Bool?
        if achieved == nil, let deadline = goal.deadline, deadline > goal.createdAt {
            let elapsed = now.timeIntervalSince(goal.createdAt) / deadline.timeIntervalSince(goal.createdAt)
            onTrack = fraction >= min(elapsed, 1) - 0.1
        }

        let top = sessions.max { ($0.weightKg ?? 0, $0.reps) < ($1.weightKg ?? 0, $1.reps) }
        let best = top.map { session in session.weightKg.map { "\(Fmt.kg($0)) × \(session.reps)" } ?? "\(session.reps) reps" }
        return Progress(fraction: fraction, achievedAt: achieved?.date, onTrack: onTrack, best: best)
    }
}
