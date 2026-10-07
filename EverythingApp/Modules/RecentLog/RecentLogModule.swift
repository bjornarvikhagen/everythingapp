import SwiftUI

enum RecentLogModule {
    static let module = DashboardModule(
        id: "recent-log",
        title: "Recent log",
        subtitle: "The latest things you've logged",
        icon: "list.bullet.rectangle",
        tint: Theme.Tint.log,
        size: .wide,
        section: .today,
        enabledByDefault: false,
        briefing: RecentLogBriefing.module,
        card: { RecentLogCard() },
        detail: { RecentLogDetail() }
    )
}

struct RecentLogCard: View {
    @Environment(EntryStore.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            if store.entries.isEmpty {
                EmptyModuleText(text: "Nothing logged yet.")
            }
            ForEach(store.entries.prefix(3)) { entry in
                EntryRow(entry: entry)
            }
        }
    }
}

struct RecentLogDetail: View {
    @Environment(EntryStore.self) private var store

    var body: some View {
        let days = Dictionary(grouping: store.entries) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }

        VStack(alignment: .leading, spacing: 20) {
            ForEach(days, id: \.key) { day, entries in
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(title: Fmt.day(day))
                    VStack(spacing: 12) {
                        ForEach(entries) { EntryRow(entry: $0, timeOnly: true).editable($0) }
                    }
                    .card()
                }
            }
        }
    }
}
