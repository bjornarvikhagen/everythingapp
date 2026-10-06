import Foundation
import Observation

/// Which modules are on the dashboard, and in what order. Persisted to UserDefaults.
@Observable
final class DashboardLayout {
    private struct Stored: Codable {
        var order: [String]
        var hidden: [String]
    }

    private static let storageKey = "dashboard.layout.v1"

    private let registry: [DashboardModule]
    private let defaults: UserDefaults

    private(set) var order: [String]
    private(set) var hidden: Set<String>

    init(registry: [DashboardModule] = ModuleRegistry.all, defaults: UserDefaults = .standard) {
        self.registry = registry
        self.defaults = defaults

        let stored = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        let knownIDs = Set(registry.map(\.id))
        let storedOrder = (stored?.order ?? []).filter(knownIDs.contains)

        // Modules added in an app update get appended, respecting their default visibility.
        let newModules = registry.filter { !storedOrder.contains($0.id) }
        order = storedOrder + newModules.map(\.id)
        hidden = Set(stored?.hidden ?? []).intersection(knownIDs)
            .union(newModules.filter { !$0.enabledByDefault }.map(\.id))
    }

    /// All modules in the user's order, including hidden ones.
    var modules: [DashboardModule] {
        order.compactMap { id in registry.first { $0.id == id } }
    }

    var visibleModules: [DashboardModule] {
        modules.filter { !hidden.contains($0.id) }
    }

    func isVisible(_ id: String) -> Bool {
        !hidden.contains(id)
    }

    func setVisible(_ visible: Bool, for id: String) {
        if visible { hidden.remove(id) } else { hidden.insert(id) }
        persist()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        order.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func reset() {
        order = registry.map(\.id)
        hidden = Set(registry.filter { !$0.enabledByDefault }.map(\.id))
        persist()
    }

    private func persist() {
        let stored = Stored(order: order, hidden: hidden.sorted())
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
