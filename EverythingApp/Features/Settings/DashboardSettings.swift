import SwiftUI

/// Section order, then each section's modules: show/hide, drag to reorder, long-press to
/// move to another section.
struct DashboardSettingsSections: View {
    @Environment(DashboardLayout.self) private var layout

    var body: some View {
        Section {
            ForEach(layout.sectionOrder) { section in
                Label(section.title, systemImage: section.icon)
                    .foregroundStyle(Theme.textPrimary)
            }
            .onMove { layout.moveSections(fromOffsets: $0, toOffset: $1) }
        } header: {
            Text("Section order")
        } footer: {
            Text("Drag to choose which section comes first on the dashboard.")
        }
        .listRowBackground(Theme.surface)

        ForEach(layout.sectionOrder) { section in
            let modules = layout.modules(in: section)
            if !modules.isEmpty {
                Section {
                    ForEach(modules) { module in
                        ModuleToggleRow(module: module)
                    }
                    .onMove { layout.move(in: section, fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Dashboard · \(section.title)")
                } footer: {
                    if section == layout.sectionOrder.last {
                        Text("Choose what shows on your home screen. Drag to reorder; long-press a module to move it to another section.")
                    }
                }
                .listRowBackground(Theme.surface)
            }
        }
    }
}

private struct ModuleToggleRow: View {
    @Environment(DashboardLayout.self) private var layout
    let module: DashboardModule

    var body: some View {
        Toggle(isOn: Binding(
            get: { layout.isVisible(module.id) },
            set: { visible in withAnimation { layout.setVisible(visible, for: module.id) } }
        )) {
            HStack(spacing: 12) {
                IconTile(systemName: module.icon, tint: module.tint, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(module.title).foregroundStyle(Theme.textPrimary)
                    Text(module.subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .tint(module.tint)
        .contextMenu {
            ForEach(DashboardSection.allCases) { section in
                Button {
                    withAnimation { layout.setSection(section, for: module) }
                } label: {
                    if layout.section(of: module) == section {
                        Label("In \(section.title)", systemImage: "checkmark")
                    } else {
                        Text("Move to \(section.title)")
                    }
                }
            }
        }
    }
}
