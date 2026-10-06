import SwiftUI

/// Lays modules out in rows: wide modules take a full row, small ones pair up, tiles go
/// three to a row. A short row keeps its items' widths (empty slots are left blank).
struct ModuleGrid: View {
    let modules: [DashboardModule]

    private struct Row: Identifiable {
        var size: ModuleSize
        var modules: [DashboardModule]
        var id: String { modules.map(\.id).joined(separator: "+") }
    }

    var body: some View {
        VStack(spacing: Theme.spacing) {
            ForEach(rows) { row in
                HStack(spacing: Theme.spacing) {
                    ForEach(row.modules) { module in
                        NavigationLink(value: module.id) {
                            ModuleCard(title: module.title, icon: module.icon, tint: module.tint, compact: module.size == .tile) {
                                module.card()
                            }
                            .frame(minHeight: minHeight(module.size))
                        }
                        .buttonStyle(PressableStyle())
                    }
                    ForEach(row.modules.count..<row.size.perRow, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    private func minHeight(_ size: ModuleSize) -> CGFloat? {
        switch size {
        case .tile: 92
        case .small: 150
        case .wide: nil
        }
    }

    /// Consecutive modules of the same size share rows, up to `perRow`.
    private var rows: [Row] {
        var rows: [Row] = []
        for module in modules {
            if let last = rows.last, last.size == module.size, last.modules.count < module.size.perRow {
                rows[rows.count - 1].modules.append(module)
            } else {
                rows.append(Row(size: module.size, modules: [module]))
            }
        }
        return rows
    }
}
