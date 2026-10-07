import SwiftUI

/// Backup export / import, and whether iCloud sync is on.
struct DataSection: View {
    @Environment(EntryStore.self) private var store
    @Environment(ProfileStore.self) private var profile
    @Environment(GoalsStore.self) private var goals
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
                document = BackupDocument(backup: Backup(exportedAt: .now, entries: store.entries, profile: profile.profile, goals: goals.goals))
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
                // Settings are only restored where they're still at their defaults.
                if let restored = backup.profile, profile.profile == ProfileStore.Profile() {
                    profile.profile = restored
                }
                if let restored = backup.goals, goals.goals == GoalsStore.Goals() {
                    goals.goals = restored
                }
                status = "Imported \(added) new \(added == 1 ? "entry" : "entries")."
            } catch {
                status = "Import failed: \(error.localizedDescription)"
            }
        }
    }
}

struct RemindersSection: View {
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
