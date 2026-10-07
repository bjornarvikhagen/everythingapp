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

    /// Fixed goals, not persisted. For previews.
    init(preview goals: Goals) {
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.goals = goals
    }
}
