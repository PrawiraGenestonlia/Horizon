#if os(iOS)
    import AVKit
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    @MainActor @Observable
    final class DesktopPicture: NSObject, @MainActor AVPictureInPictureControllerDelegate,
        AVPictureInPictureSampleBufferPlaybackDelegate
    {
        nonisolated let frames: LiveVideo
        override init() {
            frames = LiveVideo()
            super.init()
        }
        private var controller: AVPictureInPictureController?
        private weak var audio: SessionAudio?
        private(set) var floating = false
        private(set) var starting = false
        var supported: Bool { controller != nil }
        var active: Bool { controller?.isPictureInPictureActive == true || floating }
        private var shielded = false
        var automatic = true {
            didSet { controller?.canStartPictureInPictureAutomaticallyFromInline = automatic && !shielded }
        }

        func attach(audio: SessionAudio, automatic: Bool) {
            guard controller == nil else { return }
            let layer = frames.layer
            self.audio = audio
            guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: layer, playbackDelegate: self)
            let player = AVPictureInPictureController(contentSource: source)
            player.delegate = self
            player.requiresLinearPlayback = true
            controller = player
            self.automatic = automatic
            if automatic { try? audio.prepareVideo() }
        }
        func protectDisplay(_ value: Bool) {
            shielded = value
            frames.protectDisplay(value)
            controller?.canStartPictureInPictureAutomaticallyFromInline = automatic && !value
            if value { restore() }
        }
        func start() {
            guard let controller, !shielded, !active, !starting else { return }
            audio?.mute()
            do { try audio?.prepareVideo() } catch {
                audio?.error = "Picture in Picture can’t start while audio is unavailable."
                return
            }
            guard controller.isPictureInPicturePossible else {
                audio?.error = "Picture in Picture isn’t available right now. Keep the desktop open and try again."
                return
            }
            controller.startPictureInPicture()
        }
        func restore() {
            if active || starting { controller?.stopPictureInPicture() }
        }
        func finish() {
            controller?.canStartPictureInPictureAutomaticallyFromInline = false
            controller?.delegate = nil
            controller?.stopPictureInPicture()
            controller?.contentSource = nil
            controller = nil
            audio = nil
            floating = false
            starting = false
            frames.clear()
        }
        func pictureInPictureControllerWillStartPictureInPicture(_ player: AVPictureInPictureController) {
            guard player === controller else { return }
            starting = true
            audio?.mute()
        }
        func pictureInPictureControllerDidStartPictureInPicture(_ player: AVPictureInPictureController) {
            guard player === controller else { return }
            starting = false
            guard !shielded else {
                player.stopPictureInPicture()
                return
            }
            floating = true
        }
        func pictureInPictureController(
            _ player: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
        ) {
            guard player === controller else { return }
            starting = false
            floating = false
            if UIApplication.shared.applicationState == .active {
                audio?.error = "iOS couldn’t open Picture in Picture. Try again from the session menu."
            }
        }
        func pictureInPictureControllerDidStopPictureInPicture(_ player: AVPictureInPictureController) {
            guard player === controller else { return }
            starting = false
            floating = false
            frames.paused = false
            audio?.pauseOutput(false)
        }
        func pictureInPictureController(
            _ player: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
                @escaping (Bool) -> Void
        ) {
            // The original desktop stays mounted, including its zoom and pan.
            completionHandler(player === controller)
        }
        nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ player: AVPictureInPictureController)
            -> CMTimeRange
        {
            CMTimeRange(start: .zero, duration: .positiveInfinity)
        }
        nonisolated func pictureInPictureControllerIsPlaybackPaused(_ player: AVPictureInPictureController) -> Bool
        {
            frames.paused
        }
        nonisolated func pictureInPictureController(
            _ player: AVPictureInPictureController, setPlaying playing: Bool
        ) {
            frames.paused = !playing
            Task { @MainActor [weak self] in
                guard let self else { return }
                audio?.pauseOutput(frames.paused)
                controller?.invalidatePlaybackState()
            }
        }
        nonisolated func pictureInPictureController(
            _ player: AVPictureInPictureController,
            didTransitionToRenderSize newRenderSize: CMVideoDimensions
        ) {}
        nonisolated func pictureInPictureController(
            _ player: AVPictureInPictureController, skipByInterval interval: CMTime,
            completion completionHandler: @escaping () -> Void
        ) { completionHandler() }
    }

    struct LiveDesktopView: UIViewRepresentable {
        let picture: DesktopPicture
        let audio: SessionAudio
        let automatic: Bool
        final class Screen: UIView {
            override func layoutSubviews() {
                super.layoutSubviews()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.sublayers?.first?.frame = bounds
                CATransaction.commit()
            }
        }
        func makeUIView(context: Context) -> Screen {
            let view = Screen()
            view.layer.addSublayer(picture.frames.layer)
            picture.attach(audio: audio, automatic: automatic)
            return view
        }
        func updateUIView(_ view: Screen, context: Context) {
            if picture.automatic != automatic {
                picture.automatic = automatic
                if automatic { try? audio.prepareVideo() }
            }
        }
    }
#endif
