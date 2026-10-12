import AppIntents

/// "Log anything" for Siri, Shortcuts and the Action Button: the same structuring as the
/// capture screen, saved straight to the database without opening the app.
struct LogAnythingIntent: AppIntent {
    nonisolated static let title: LocalizedStringResource = "Log anything"
    nonisolated static let description = IntentDescription("Describe a workout, a meal or a weigh-in. It's structured with AI and saved to the Everything App.")
    nonisolated static let openAppWhenRun = false

    @Parameter(title: "Log", requestValueDialog: "What do you want to log?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let service = StructuringServices.configured()
        let structured = try await service.structure(text, as: .auto)
        guard !structured.isEmpty else {
            return .result(dialog: "I couldn't find anything to log in that.")
        }

        let now = Date.now
        let entries = structured.map {
            LogEntry(date: min($0.date ?? now, now), rawText: text, payload: $0.payload)
        }
        // Writes to the same database the app reads; the app reloads when it next opens.
        let store = EntryStore.persistent()
        let saved = store.log(entries)
        let appended = await store.retitle(saved.appended, using: service)

        let summary = (saved.added.map { "\($0.payload.title): \($0.payload.detail)" }
            + appended.map { "Added to \($0.payload.title), now \($0.payload.detail)" })
            .joined(separator: ". ")
        return .result(dialog: "Logged. \(summary)")
    }
}

struct EverythingAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogAnythingIntent(),
            phrases: [
                "Log in \(.applicationName)",
                "Log a workout in \(.applicationName)",
                "Log food in \(.applicationName)",
            ],
            shortTitle: "Log anything",
            systemImageName: "sparkles"
        )
    }
}
