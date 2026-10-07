import Foundation

/// The stores keep their small state (goals, profile, layout, Luna's memory…) in
/// UserDefaults as JSON.
extension UserDefaults {
    /// Shared by previews, so they never touch the app's real settings.
    static let previews = UserDefaults(suiteName: "previews") ?? .standard

    func decoded<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    func setEncoded(_ value: some Encodable, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) { set(data, forKey: key) }
    }
}
