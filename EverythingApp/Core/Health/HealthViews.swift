import SwiftUI

/// What a Health-backed card shows before data is available. Tapping the card opens
/// the module's detail screen, which hosts `HealthConnectPanel`.
struct HealthCardPrompt: View {
    let status: HealthStore.Status

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private var message: String {
        switch status {
        case .unavailable: "Apple Health isn't available on this device."
        case .failed: "Couldn't read Apple Health. Tap for details."
        default: "Tap to connect Apple Health."
        }
    }
}

/// Explains the integration and asks for Health access.
struct HealthConnectPanel: View {
    @Environment(HealthStore.self) private var health
    let icon: String
    let tint: Color

    var body: some View {
        VStack(spacing: 16) {
            IntegrationPlaceholder(icon: icon, title: title, message: message, tint: tint)

            if health.status != .unavailable {
                Button {
                    Task { await health.connect() }
                } label: {
                    Label("Connect Apple Health", systemImage: "heart.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var title: String {
        switch health.status {
        case .unavailable: "Apple Health unavailable"
        case .failed: "Couldn't read Apple Health"
        default: "Connect Apple Health"
        }
    }

    private var message: String {
        switch health.status {
        case .unavailable: "This device doesn't support HealthKit."
        case .failed(let reason): reason
        default: "Everything App reads your steps and sleep. Nothing is written or shared."
        }
    }
}
