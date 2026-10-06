import SwiftUI

/// Lays modules out in rows: wide modules take a full row, consecutive small
/// modules pair up two-by-two. A lone small module keeps its half width.
struct ModuleGrid: View {
    let modules: [DashboardModule]

    private struct Row: Identifiable {
        var modules: [DashboardModule]
        var id: String { modules.map(\.id).joined(separator: "+") }
    }

    var body: some View {
        VStack(spacing: Theme.spacing) {
            ForEach(rows) { row in
                HStack(spacing: Theme.spacing) {
                    ForEach(row.modules) { module in
                        NavigationLink(value: module.id) {
                            ModuleCard(title: module.title, icon: module.icon, tint: module.tint) {
                                module.card()
                            }
                            .frame(minHeight: module.size == .small ? 150 : nil)
                        }
                        .buttonStyle(PressableStyle())
                    }
                    if row.modules.count == 1, row.modules[0].size == .small {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        var pending: DashboardModule?
        for module in modules {
            switch module.size {
            case .wide:
                if let small = pending { rows.append(Row(modules: [small])); pending = nil }
                rows.append(Row(modules: [module]))
            case .small:
                if let small = pending {
                    rows.append(Row(modules: [small, module]))
                    pending = nil
                } else {
                    pending = module
                }
            }
        }
        if let small = pending { rows.append(Row(modules: [small])) }
        return rows
    }
}
