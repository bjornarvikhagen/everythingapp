import SwiftUI

/// Picks up exactly where the static launch screen (car centred on black) leaves off:
/// the headlights flicker on, the title fades in, then the car pushes forward into the app.
struct SplashView: View {
    var onFinished: () -> Void

    @State private var lightsOn = false
    @State private var showTitle = false
    @State private var progress: CGFloat = 0
    @State private var leaving = false

    /// Headlight position relative to the image centre, at the 3x asset's 333 pt size.
    private let headlightOffset = CGSize(width: 23, height: -24)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Image("SplashCar")
                .overlay {
                    headlightGlow
                        .offset(headlightOffset)
                        .opacity(lightsOn ? 1 : 0)
                }
                .scaleEffect(leaving ? 1.35 : 1)
                .opacity(leaving ? 0 : 1)
                .blur(radius: leaving ? 6 : 0)

            VStack(spacing: 16) {
                Text("THE EVERYTHING APP")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(showTitle ? 6 : 1)
                    .foregroundStyle(.white.opacity(0.92))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(Theme.glow)
                        .frame(width: 140 * progress)
                        .shadow(color: Theme.glow, radius: 6)
                }
                .frame(width: 140, height: 2)
            }
            .offset(y: 220)
            .opacity(showTitle && !leaving ? 1 : 0)
        }
        .task { await play() }
    }

    private var headlightGlow: some View {
        ZStack {
            // A slim bloom following the headlight's slant, not a round blob.
            Ellipse()
                .fill(RadialGradient(
                    colors: [Theme.glow.opacity(0.9), Theme.glow.opacity(0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: 22
                ))
                .frame(width: 48, height: 12)
                .rotationEffect(.degrees(-24))
            Capsule()
                .fill(LinearGradient(
                    colors: [Theme.glow.opacity(0), Theme.glow.opacity(0.7), Theme.glow.opacity(0)],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .frame(width: 110, height: 1.5)
                .blur(radius: 0.5)
        }
        .blendMode(.screen)
        .allowsHitTesting(false)
    }

    private func play() async {
        try? await Task.sleep(for: .milliseconds(250))
        // Flicker, like the lights warming up.
        withAnimation(.easeOut(duration: 0.12)) { lightsOn = true }
        try? await Task.sleep(for: .milliseconds(140))
        withAnimation(.easeIn(duration: 0.08)) { lightsOn = false }
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.easeOut(duration: 0.5)) { lightsOn = true }

        withAnimation(.easeOut(duration: 0.9)) { showTitle = true }
        withAnimation(.easeInOut(duration: 1.5)) { progress = 1 }
        try? await Task.sleep(for: .milliseconds(1_700))

        withAnimation(.easeIn(duration: 0.45)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(420))
        onFinished()
    }
}

#Preview {
    SplashView {}
}
