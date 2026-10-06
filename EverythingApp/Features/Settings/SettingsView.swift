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

private struct RemindersSection: View {
    @AppStorage("weeklyReview.reminder") private var weeklyReminder = false
    @State private var denied = false

    var body: some View {
        Section {
            Toggle("Weekly review on Sundays", isOn: $weeklyReminder)
                .tint(Theme.glow)
                .onChange(of: weeklyReminder) {
                    Task {
                        let allowed = await WeeklyReviewStore.setReminder(weeklyReminder)
                        if !allowed {
                            weeklyReminder = false
                            denied = true
                        }
                    }
                }
        } header: {
            Text("Reminders")
        } footer: {
            Text(denied
                ? "Notifications are off for this app. Turn them on in iOS Settings."
                : "A nudge at 19:00 every Sunday. Luna writes the review when you open the app.")
        }
        .listRowBackground(Theme.surface)
    }
}

/// Backup export / import, and whether iCloud sync is on.
private struct DataSection: View {
    @Environment(EntryStore.self) private var store
    @Environment(ProfileStore.self) private var profile
    @State private var exporting = false
    @State private var importing = false
    @State private var document: BackupDocument?
    @State private var status: String?

    private var iCloudSync: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "ICloudSync") as? String) == "YES"
    }

    var body: some View {
        Section {
            LabeledContent("Logged entries", value: Fmt.number(store.entries.count))
            LabeledContent("iCloud sync", value: iCloudSync ? "On" : "Off")
            Button("Export backup…") {
                document = BackupDocument(backup: Backup(exportedAt: .now, entries: store.entries, profile: profile.profile))
                exporting = true
            }
            Button("Import backup…") { importing = true }
        } header: {
            Text("Data")
        } footer: {
            if let status {
                Text(status)
            } else if iCloudSync {
                Text("Entries sync through your iCloud account. Backups are a JSON file you can keep in iCloud Drive.")
            } else {
                Text("Entries are stored on this iPhone only. Export a backup to iCloud Drive now and then; importing adds entries you don't already have. iCloud sync needs a paid developer account (ICLOUD_SYNC in App.xcconfig).")
            }
        }
        .listRowBackground(Theme.surface)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: BackupDocument.defaultFilename) { result in
            switch result {
            case .success: status = "Backup saved."
            case .failure(let error): status = "Export failed: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let backup = try BackupDocument.read(from: try result.get())
                let added = store.merge(backup.entries)
                if let restored = backup.profile, profile.profile == ProfileStore.Profile() {
                    profile.profile = restored
                }
                status = "Imported \(added) new \(added == 1 ? "entry" : "entries")."
            } catch {
                status = "Import failed: \(error.localizedDescription)"
            }
        }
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

#Preview {
    SettingsView()
        .previewEnvironment()
}
