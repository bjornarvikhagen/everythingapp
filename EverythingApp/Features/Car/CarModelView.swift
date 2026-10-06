import RealityKit
import SwiftUI

/// The live 3D sports car (`Resources/Models/sports-car.usdz`) for the full-screen viewer:
/// drag to orbit, pinch to zoom. Falls back to the 2D logo if the model can't be loaded.
/// The dashboard header uses `CarTurntableView` instead: running RealityKit there all the
/// time made the dashboard stutter.
struct CarModelView: View {
    /// Initial yaw, so the car starts in a front three-quarter view.
    var startAngle: Float = -.pi / 5

    @State private var failed = false

    var body: some View {
        if failed {
            Image("CarLogo").resizable().scaledToFit()
        } else {
            RealityView { content in
                content.camera = .virtual

                guard let car = await CarModelCache.car() else {
                    failed = true
                    return
                }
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
            }
            .realityViewCameraControls(.orbit)
        }
    }
}

/// Loads and normalises the 9 MB model once (longest side 1 m, centred); every view gets
/// a cheap clone instead of reloading it.
@MainActor
enum CarModelCache {
    private static var template: Entity?
    private static var loading: Task<Entity?, Never>?

    static func car() async -> Entity? {
        if let template { return template.clone(recursive: true) }
        if loading == nil {
            loading = Task {
                guard let model = try? await Entity(named: "sports-car") else { return nil }
                let bounds = model.visualBounds(relativeTo: nil)
                let scale = 1 / max(bounds.extents.x, bounds.extents.y, bounds.extents.z, 0.001)
                model.scale = .init(repeating: scale)
                model.position = -bounds.center * scale
                let normalised = Entity()
                normalised.addChild(model)
                return normalised
            }
        }
        template = await loading?.value
        return template?.clone(recursive: true)
    }
}

/// Full-screen viewer: drag to spin, pinch to zoom.
struct CarShowroomView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            CarModelView()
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
