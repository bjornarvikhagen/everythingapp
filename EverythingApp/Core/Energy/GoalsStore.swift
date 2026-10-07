import Foundation
import Observation

/// Daily and weekly targets, set in Settings → Goals. Persisted to UserDefaults.
@Observable
final class GoalsStore {
    nonisolated struct Goals: Codable, Equatable {
        var kcal = 2_400
        var proteinG = 160
        var carbsG = 260
        var fatG = 80
        var steps = 10_000
        /// Weekly running distance; 0 means no goal.
        var weeklyRunKm = 0
        /// Lifting targets per exercise, set in Workouts.
        var strength: [StrengthGoal] = []
    }

    private static let storageKey = "goals.v1"
    @ObservationIgnored private let defaults: UserDefaults

    var goals: Goals {
        didSet {
            if let data = try? JSONEncoder().encode(goals) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        goals = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Goals.self, from: $0) } ?? Goals()
    }

    func setStrengthGoal(_ goal: StrengthGoal) {
        goals.strength.removeAll { $0.id == goal.id || $0.exerciseKey == goal.exerciseKey }
        goals.strength.append(goal)
    }

    func removeStrengthGoal(_ goal: StrengthGoal) {
        goals.strength.removeAll { $0.id == goal.id }
    }

    /// Fixed goals, not persisted. For previews.
    init(preview goals: Goals) {
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.goals = goals
    }
}

/// Missing keys fall back to defaults, so goals saved before a field existed (or an older
/// backup) still load instead of resetting everything.
extension GoalsStore.Goals {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self()
        kcal = try c.decodeIfPresent(Int.self, forKey: .kcal) ?? d.kcal
        proteinG = try c.decodeIfPresent(Int.self, forKey: .proteinG) ?? d.proteinG
        carbsG = try c.decodeIfPresent(Int.self, forKey: .carbsG) ?? d.carbsG
        fatG = try c.decodeIfPresent(Int.self, forKey: .fatG) ?? d.fatG
        steps = try c.decodeIfPresent(Int.self, forKey: .steps) ?? d.steps
        weeklyRunKm = try c.decodeIfPresent(Int.self, forKey: .weeklyRunKm) ?? d.weeklyRunKm
        strength = try c.decodeIfPresent([StrengthGoal].self, forKey: .strength) ?? d.strength
    }
}
