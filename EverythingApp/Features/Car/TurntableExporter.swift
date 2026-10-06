#if DEBUG
import RealityKit
import SwiftUI

/// Dev tool: renders the 3D car with RealityKit at every angle of one full turn and
/// writes the frames to Documents/turntable, then quits. Launch the app with
/// `-exportTurntable` (e.g. `xcrun simctl launch <device> <bundle id> -exportTurntable`),
/// then encode the frames into Resources/Video/car-turntable.mp4. The header plays that
/// video instead of running RealityKit live, which cost ~60 % of the main thread.
struct TurntableExporter: UIViewRepresentable {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-exportTurntable") }

    /// 18 s per turn at 24 fps, matching the old live spin (0.35 rad/s).
    static let frameCount = 432

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 280, height: 112), cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.black)
        Task { await export(from: view) }
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {}

    @MainActor
    private func export(from view: ARView) async {
        guard let car = await CarModelCache.car() else { return }
        let pivot = Entity()
        pivot.addChild(car)
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(pivot)

        let key = DirectionalLight()
        key.light.intensity = 2_500
        key.look(at: .zero, from: [0.6, 1.2, 1], relativeTo: nil)
        anchor.addChild(key)

        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 30
        camera.look(at: [0, -0.02, 0], from: [0, 0.26, 1.12], relativeTo: nil)
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)

        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appending(path: "turntable")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(1))  // let shaders compile

        let start: Float = -.pi / 5
        for index in 0..<Self.frameCount {
            pivot.orientation = simd_quatf(angle: start + 2 * .pi * Float(index) / Float(Self.frameCount), axis: [0, 1, 0])
            try? await Task.sleep(for: .milliseconds(50))
            let image: UIImage? = await withCheckedContinuation { continuation in
                view.snapshot(saveToHDR: false) { continuation.resume(returning: $0) }
            }
            if let data = image?.jpegData(compressionQuality: 0.95) {
                try? data.write(to: folder.appending(path: String(format: "car-%03d.jpg", index)))
            }
        }
        print("TURNTABLE EXPORTED \(Self.frameCount) frames to \(folder.path)")
        exit(0)
    }
}
#endif
