import Foundation
import Observation

/// Which modules are on the dashboard, in which section and in what order. Persisted to
/// UserDefaults.
@Observable
final class DashboardLayout {
    private struct Stored: Codable {
        var order: [String]
        var hidden: [String]
        /// Module id → section, only for modules moved away from their default section.
        var sections: [String: DashboardSection]
        /// Optional so layouts saved before sections could be reordered still decode.
        var sectionOrder: [DashboardSection]?
    }

    /// v2 introduced sections; layouts saved before that start from the new defaults.
    private static let storageKey = "dashboard.layout.v2"

    private let registry: [DashboardModule]
    private let defaults: UserDefaults

    private(set) var order: [String]
    private(set) var hidden: Set<String>
    private(set) var sectionOverrides: [String: DashboardSection]
    /// Every section exactly once, in display order.
    private(set) var sectionOrder: [DashboardSection]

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
        sectionOverrides = (stored?.sections ?? [:]).filter { knownIDs.contains($0.key) }
        let savedOrder = stored?.sectionOrder ?? []
        sectionOrder = savedOrder + DashboardSection.allCases.filter { !savedOrder.contains($0) }
    }

    /// All modules in the user's order, including hidden ones.
    var modules: [DashboardModule] {
        order.compactMap { id in registry.first { $0.id == id } }
    }

    func section(of module: DashboardModule) -> DashboardSection {
        sectionOverrides[module.id] ?? module.section
    }

    /// Modules in one section, in order, including hidden ones.
    func modules(in section: DashboardSection) -> [DashboardModule] {
        modules.filter { self.section(of: $0) == section }
    }

    /// Non-empty sections with their visible modules, in display order.
    var visibleSections: [(section: DashboardSection, modules: [DashboardModule])] {
        sectionOrder.compactMap { section in
            let visible = modules(in: section).filter { !hidden.contains($0.id) }
            return visible.isEmpty ? nil : (section, visible)
        }
    }

    func isVisible(_ id: String) -> Bool {
        !hidden.contains(id)
    }

    func setVisible(_ visible: Bool, for id: String) {
        if visible { hidden.remove(id) } else { hidden.insert(id) }
        persist()
    }

    func setSection(_ section: DashboardSection, for module: DashboardModule) {
        sectionOverrides[module.id] = section == module.section ? nil : section
        persist()
    }

    /// Reorders within one section; other sections keep their positions in `order`.
    func move(in section: DashboardSection, fromOffsets source: IndexSet, toOffset destination: Int) {
        var ids = modules(in: section).map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        var replacements = ids.makeIterator()
        order = order.map { id in
            guard let module = registry.first(where: { $0.id == id }), self.section(of: module) == section else { return id }
            return replacements.next() ?? id
        }
        persist()
    }

    func moveSections(fromOffsets source: IndexSet, toOffset destination: Int) {
        sectionOrder.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func reset() {
        order = registry.map(\.id)
        hidden = Set(registry.filter { !$0.enabledByDefault }.map(\.id))
        sectionOverrides = [:]
        sectionOrder = DashboardSection.allCases
        persist()
    }

    private func persist() {
        let stored = Stored(order: order, hidden: hidden.sorted(), sections: sectionOverrides, sectionOrder: sectionOrder)
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
