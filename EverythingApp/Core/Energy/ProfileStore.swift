import Foundation
import Observation

/// The user's body profile, used for energy estimates. Persisted to UserDefaults.
@Observable
final class ProfileStore {
    nonisolated struct Profile: Codable, Equatable {
        var sex: Sex?
        var birthYear: Int?
        var heightCm: Int?
        /// Used only when no weigh-in has been logged.
        var weightKg: Int?
    }

    private static let storageKey = "profile.v1"
    @ObservationIgnored private let defaults: UserDefaults

    var profile: Profile {
        didSet {
            if let data = try? JSONEncoder().encode(profile) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        profile = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } ?? Profile()
    }

    /// Fixed profile, not persisted. For previews.
    init(preview profile: Profile) {
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.profile = profile
    }

    var age: Int? {
        get { profile.birthYear.map { Calendar.current.component(.year, from: .now) - $0 } }
        set { profile.birthYear = newValue.map { Calendar.current.component(.year, from: .now) - $0 } }
    }

    /// Nil until sex, age, height and some weight are known. The latest weigh-in wins
    /// over the profile's fallback weight.
    func estimator(latestWeighIn: Double?) -> EnergyEstimator? {
        guard let sex = profile.sex, let age, let height = profile.heightCm,
              let weight = latestWeighIn ?? profile.weightKg.map(Double.init) else { return nil }
        return EnergyEstimator(sex: sex, age: age, heightCm: Double(height), weightKg: weight)
    }

    func estimator(using store: EntryStore) -> EnergyEstimator? {
        estimator(latestWeighIn: store.weights.first?.kg)
    }
}
