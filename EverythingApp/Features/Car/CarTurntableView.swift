import AVFoundation
import SwiftUI

/// The spinning car in the dashboard header: a looping, pre-rendered clip of the 3D model
/// (see `TurntableExporter`). Video decodes in hardware, so this costs almost nothing,
/// where running RealityKit live took ~60 % of the main thread on device.
/// Holds still with Reduce Motion; falls back to the 2D logo if the clip is missing.
struct CarTurntableView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let clip = Bundle.main.url(forResource: "car-turntable", withExtension: "mp4")

    var body: some View {
        if let clip = Self.clip {
            LoopingVideo(url: clip, playing: !reduceMotion && scenePhase == .active)
        } else {
            Image("CarLogo").resizable().scaledToFit()
        }
    }
}

private struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let playing: Bool

    func makeUIView(context: Context) -> PlayerView {
        // The clip is silent; never interrupt the user's music or podcasts.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        let view = PlayerView(url: url)
        view.setPlaying(playing)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.setPlaying(playing)
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.setPlaying(false)
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?

        init(url: URL) {
            super.init(frame: .zero)
            backgroundColor = .black
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            let layer = layer as! AVPlayerLayer
            layer.player = player
            layer.videoGravity = .resizeAspect
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func setPlaying(_ playing: Bool) {
            if playing, player.timeControlStatus != .playing {
                player.play()
            } else if !playing {
                player.pause()
            }
        }
    }
}
