import RealityKit
import SwiftUI

/// The 3D sports car (`Resources/Models/sports-car.usdz`), normalised to a 1 m length and
/// centred. `spins` turns it slowly; `interactive` adds drag-to-orbit and pinch-to-zoom.
/// Falls back to the 2D logo if the model can't be loaded.
struct CarModelView: View {
    var spins = true
    var interactive = false
    /// Initial yaw, so the car starts in a front three-quarter view.
    var startAngle: Float = -.pi / 5

    @State private var failed = false
    @State private var spinSubscription: EventSubscription?

    private static let modelName = "sports-car"
    /// Radians per second.
    private static let spinSpeed: Float = 0.35

    var body: some View {
        if failed {
            Image("CarLogo").resizable().scaledToFit()
        } else if interactive {
            scene.realityViewCameraControls(.orbit)
        } else {
            scene
        }
    }

    private var scene: some View {
        RealityView { content in
            content.camera = .virtual

            guard let car = try? await Entity(named: Self.modelName) else {
                failed = true
                return
            }

            // Normalise: longest side 1 m, centred on the origin.
            let bounds = car.visualBounds(relativeTo: nil)
            let scale = 1 / max(bounds.extents.x, bounds.extents.y, bounds.extents.z, 0.001)
            car.scale = .init(repeating: scale)
            car.position = -bounds.center * scale

            // Spin a pivot rather than the car so the centring offset stays put.
            let pivot = Entity()
            pivot.addChild(car)
            pivot.orientation = simd_quatf(angle: startAngle, axis: [0, 1, 0])
            content.add(pivot)
            content.cameraTarget = pivot

            // Soft key light from above-front for highlights on the lacquer.
            let key = DirectionalLight()
            key.light.intensity = 2_500
            key.look(at: .zero, from: [0.6, 1.2, 1], relativeTo: nil)
            content.add(key)

            if !interactive {
                let camera = PerspectiveCamera()
                camera.camera.fieldOfViewInDegrees = 30
                camera.look(at: [0, -0.02, 0], from: [0, 0.26, 1.12], relativeTo: nil)
                content.add(camera)
            }

            if spins {
                spinSubscription = content.subscribe(to: SceneEvents.Update.self) { event in
                    pivot.orientation *= simd_quatf(angle: Self.spinSpeed * Float(event.deltaTime), axis: [0, 1, 0])
                }
            }
        }
    }
}

/// Full-screen viewer: drag to spin, pinch to zoom.
struct CarShowroomView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            CarModelView(spins: false, interactive: true)
                .ignoresSafeArea()

            HStack {
                Text("Drag to spin · pinch to zoom")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 40, height: 40)
                        .background(Theme.surface, in: Circle())
                }
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 8)
        }
    }
}
