import Foundation
import Testing
@testable import EverythingApp

@Suite("Dashboard layout")
struct DashboardLayoutTests {
    @Test func defaultsFollowTheRegistry() {
        let layout = DashboardLayout(defaults: TestData.defaults())
        #expect(layout.sectionOrder == DashboardSection.allCases)
        #expect(layout.visibleSections.first?.section == .training)
        #expect(layout.visibleSections.first?.modules.first?.id == "running")
        #expect(!layout.isVisible("recent-log"))  // off by default
    }

    @Test func sectionOrderSurvivesARestart() {
        let defaults = TestData.defaults()
        let layout = DashboardLayout(defaults: defaults)
        layout.moveSections(fromOffsets: IndexSet(integer: 2), toOffset: 0)  // Money first
        #expect(DashboardLayout(defaults: defaults).visibleSections.first?.section == .money)
    }

    @Test func modulesCanMoveBetweenSections() throws {
        let defaults = TestData.defaults()
        let layout = DashboardLayout(defaults: defaults)
        let portfolio = try #require(ModuleRegistry.module(id: "portfolio"))
        layout.setSection(.training, for: portfolio)

        let reloaded = DashboardLayout(defaults: defaults)
        #expect(reloaded.modules(in: .training).map(\.id).contains("portfolio"))
        #expect(reloaded.modules(in: .money).isEmpty)
    }

    @Test func reorderingWithinASectionLeavesOthersAlone() {
        let layout = DashboardLayout(defaults: TestData.defaults())
        let todayBefore = layout.modules(in: .today).map(\.id)
        var expected = layout.modules(in: .training).map(\.id)
        expected.swapAt(0, 1)
        layout.move(in: .training, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(layout.modules(in: .training).map(\.id) == expected)
        #expect(layout.modules(in: .today).map(\.id) == todayBefore)
    }

    @Test func layoutsSavedBeforeSectionOrderStillLoad() throws {
        let defaults = TestData.defaults()
        let saved = try JSONSerialization.data(withJSONObject: ["order": ["portfolio", "running"], "hidden": [], "sections": [:]])
        defaults.set(saved, forKey: "dashboard.layout.v2")
        let layout = DashboardLayout(defaults: defaults)
        #expect(layout.sectionOrder == DashboardSection.allCases)
        #expect(layout.modules.count == ModuleRegistry.all.count)  // unknown-to-save modules appended
    }

    @Test func resetRestoresDefaults() throws {
        let layout = DashboardLayout(defaults: TestData.defaults())
        layout.moveSections(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        layout.setVisible(false, for: "running")
        layout.reset()
        #expect(layout.sectionOrder == DashboardSection.allCases)
        #expect(layout.isVisible("running"))
    }
}
