import SwiftUI

/// Settings: each area lives in its own file in this folder.
struct SettingsView: View {
    @Environment(DashboardLayout.self) private var layout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ProfileSection()
                GoalsSection()
                DashboardSettingsSections()
                AISettingsSection()
                HealthSettingsSection()
                DataSection()
                RemindersSection()

                Section {
                    Button("Reset dashboard layout", role: .destructive) {
                        withAnimation { layout.reset() }
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    LabeledContent("Version", value: Self.version)
                }
                .listRowBackground(Theme.surface)
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationBackground(Theme.background)
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(short) (\(build))"
    }
}

#Preview {
    SettingsView()
        .previewEnvironment()
}
