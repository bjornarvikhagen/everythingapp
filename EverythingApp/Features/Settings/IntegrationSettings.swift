import SwiftUI

/// Which AI provider structures logs.
struct AISettingsSection: View {
    @Environment(\.structuringService) private var service

    var body: some View {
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
    }
}

/// Apple Health connection (and, in debug builds, sample data for the simulator).
struct HealthSettingsSection: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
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
                Text("Steps, sleep, energy and runs are read from Health. The sample-data button is debug-only, for the empty simulator.")
                #else
                Text("Steps, sleep, energy and runs are read from Health.")
                #endif
            }
        }
        .listRowBackground(Theme.surface)
    }
}
