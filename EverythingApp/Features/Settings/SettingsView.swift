import SwiftUI

struct SettingsView: View {
    @Environment(DashboardLayout.self) private var layout
    @Environment(HealthStore.self) private var health
    @Environment(\.structuringService) private var service
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ProfileSection()

                Section {
                    ForEach(layout.modules) { module in
                        ModuleToggleRow(module: module)
                    }
                    .onMove { layout.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Dashboard")
                } footer: {
                    Text("Choose what shows on your home screen. Drag to reorder.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    LabeledContent("Provider", value: service.name)
                } header: {
                    Text("AI structuring")
                } footer: {
                    if service is MockStructuringService {
                        Text("Offline mock. Add OPENAI_API_KEY to Config/Secrets.xcconfig to use a real model.")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    LabeledContent("Status", value: health.statusText)
                    if health.status == .notConnected {
                        Button("Connect Apple Health") {
                            Task { await health.connect() }
                        }
                    }
                    #if DEBUG
                    Button("Add sample Health data") {
                        Task { await health.addSampleData() }
                    }
                    #endif
                } header: {
                    Text("Apple Health")
                } footer: {
                    if case .failed(let reason) = health.status {
                        Text(reason)
                    } else {
                        #if DEBUG
                        Text("Steps and sleep are read from Health. The sample-data button is debug-only, for the empty simulator.")
                        #else
                        Text("Steps and sleep are read from Health.")
                        #endif
                    }
                }
                .listRowBackground(Theme.surface)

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

/// Sex, age, height (and a fallback weight) for calorie estimates.
private struct ProfileSection: View {
    @Environment(ProfileStore.self) private var profileStore
    @Environment(EntryStore.self) private var store

    var body: some View {
        @Bindable var profileStore = profileStore
        Section {
            Picker("Sex", selection: $profileStore.profile.sex) {
                Text("Not set").tag(Sex?.none)
                ForEach(Sex.allCases) { Text($0.label).tag(Sex?.some($0)) }
            }
            Picker("Age", selection: $profileStore.age) {
                Text("Not set").tag(Int?.none)
                ForEach(13...100, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
            }
            Picker("Height", selection: $profileStore.profile.heightCm) {
                Text("Not set").tag(Int?.none)
                ForEach(120...230, id: \.self) { Text("\($0) cm").tag(Int?.some($0)) }
            }
            if let latest = store.weights.first {
                LabeledContent("Weight", value: "\(Fmt.kg(latest.kg)) · latest weigh-in")
            } else {
                Picker("Weight", selection: $profileStore.profile.weightKg) {
                    Text("Not set").tag(Int?.none)
                    ForEach(35...250, id: \.self) { Text("\($0) kg").tag(Int?.some($0)) }
                }
            }
            if let estimator = profileStore.estimator(using: store) {
                LabeledContent("Resting burn", value: "≈ \(Fmt.number(Int(estimator.bmr))) kcal/day")
            }
        } header: {
            Text("Profile")
        } footer: {
            Text("Used to estimate calories burned at rest, from steps and in workouts. Weight comes from your latest weigh-in when there is one. Stays on this device.")
        }
        .listRowBackground(Theme.surface)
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
    }
}

#Preview {
    SettingsView()
        .previewEnvironment()
}
