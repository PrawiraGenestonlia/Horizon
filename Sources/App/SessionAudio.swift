import AVFoundation
import Combine
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

@MainActor @Observable final class SessionAudio {
    private let microphone = Talkback()
    private var playback: Playback?
    private weak var link: PrivateSession?
    var listening = false
    var speaking = false
    var held = false
    var error: String?
    var voiceAllowed = false
    var soundAvailable = false
    var micPermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

    func attach(_ link: PrivateSession) { self.link = link }
    func refresh() {
        guard let link else { return }
        voiceAllowed = link.voiceEnabled
        soundAvailable = link.soundEnabled
        if speaking && (!voiceAllowed || !microphone.isCurrent) { mute() }
        #if os(macOS)
            if let route, !route.running {
                routeVoice(false)
                error = "Horizon Microphone stopped. Turn Viewer microphone on to retry."
            }
        #endif
    }
    #if os(iOS)
        func prepareVideo() throws {
            let audio = AVAudioSession.sharedInstance()
            if audio.category != .playback || audio.mode != .moviePlayback {
                try audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            }
            try audio.setActive(true)
        }

        func pauseOutput(_ paused: Bool) {
            guard listening, let playback else { return }
            if paused {
                link?.receiveSound(nil)
                playback.play(nil)
            } else {
                link?.receiveSound { [weak playback] in playback?.play($0) }
            }
        }
    #endif
    private func setupRoute() throws {
        #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            if session.category != .playAndRecord {
                try session.setCategory(
                    .playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .defaultToSpeaker])
            }
            try session.setPreferredSampleRate(48000)
            try session.setActive(true)
        #endif
    }
    func listen() {
        guard let link else { return }
        if listening {
            link.receiveSound(nil)
            playback?.stop()
            playback = nil
            listening = false
        } else {
            do {
                #if os(iOS)
                    if !speaking { try prepareVideo() }
                #endif
                let output = try Playback()
                playback = output
                link.receiveSound { [weak output] in output?.play($0) }
                listening = true
            } catch { self.error = String(describing: error) }
        }
    }
    #if os(macOS)
        private var route: VoiceRoute?
        private(set) var startingVoice = false
        private var voiceAttempt = UUID()
        func routeVoice(_ allow: Bool) {
            guard let link else { return }
            if !allow {
                voiceAttempt = UUID()
                startingVoice = false
                link.receiveVoice(nil)
                route?.stop()
                route = nil
                voiceAllowed = false
                return
            }
            #if !HORIZON_APP_STORE
                guard !startingVoice, route == nil, link.showingDisplay else { return }
                let token = UUID()
                voiceAttempt = token
                startingVoice = true
                Task {
                    defer { if voiceAttempt == token { startingVoice = false } }
                    do {
                        let device = try await Task.detached {
                            let device = VoiceRoute()
                            try device.start()
                            return device
                        }.value
                        guard token == voiceAttempt, link.phase == .active, link.showingDisplay else {
                            device.stop()
                            return
                        }
                        route = device
                        link.receiveVoice { [weak device] in device?.play($0) }
                        voiceAllowed = true
                    } catch {
                        if token == voiceAttempt { self.error = error.localizedDescription }
                    }
                }
            #endif
        }
    #endif
    func authorize() async {
        micPermission = await AVCaptureDevice.requestAccess(for: .audio)
        if !micPermission { error = "Microphone access is off. Allow Horizon in Privacy & Security." }
    }
    func talk() {
        #if os(iOS)
            guard UIApplication.shared.applicationState == .active else { return }
        #endif
        guard !held, let link, micPermission, voiceAllowed else { return }
        held = true
        do {
            try setupRoute()
            try microphone.start(link)
            speaking = true
        } catch {
            mute()
            self.error = String(describing: error)
        }
    }
    func mute() {
        held = false
        speaking = false
        microphone.stop()
    }
    // A route change can stop talkback and the PCM engine. Only session
    // teardown may deactivate the audio session used by AVKit for live PiP.
    func stopMedia() {
        mute()
        link?.receiveSound(nil)
        #if os(macOS)
            if startingVoice || route != nil || voiceAllowed { routeVoice(false) }
        #endif
        playback?.stop()
        playback = nil
        listening = false
    }
    func stop() {
        stopMedia()
        #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

struct AudioControls: View {
    let audio: SessionAudio
    @GestureState private var pressed = false
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        if audio.soundAvailable {
            Button {
                audio.listen()
            } label: {
                Label(
                    audio.listening ? "Mute Mac" : "Hear Mac",
                    systemImage: audio.listening ? "speaker.wave.2.fill" : "speaker.slash"
                )
                .frame(minWidth: 44, minHeight: 44)
            }
        }
        if audio.voiceAllowed {
            if audio.micPermission {
                Label(audio.speaking ? "Live" : "Hold to talk", systemImage: audio.speaking ? "mic.fill" : "mic")
                    .frame(minWidth: 44, minHeight: 44).padding(.horizontal, 6)
                    .foregroundStyle(audio.speaking ? .white : Color.primary)
                    .background(audio.speaking ? Color.red : Color.secondary.opacity(0.12), in: Capsule())
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).updating($pressed) { _, value, _ in value = true }
                    )
                    .onChange(of: pressed) { if pressed { audio.talk() } else { audio.mute() } }
                    .onDisappear { audio.mute() }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(audio.speaking ? "Mic live. Stop talking" : "Start talking")
                    .onReceive(
                        NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification)
                            .receive(on: DispatchQueue.main)
                    ) { _ in
                        audio.mute()
                    }
                    #if os(iOS)
                        .onReceive(
                            NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
                                .receive(on: DispatchQueue.main)
                        ) { _ in
                            audio.mute()
                        }
                    #endif
                    .accessibilityHint("Activate to start or stop. Leaving the app mutes the microphone.")
                    .accessibilityAction {
                        if audio.speaking { audio.mute() } else if scenePhase == .active { audio.talk() }
                    }
                    .onChange(of: scenePhase) { if scenePhase != .active { audio.mute() } }
                    .onChange(of: audio.speaking) {
                        AccessibilityNotification.Announcement(audio.speaking ? "Mic live" : "Microphone muted")
                            .post()
                    }
            } else {
                Button("Enable Microphone", systemImage: "mic.badge.plus") { Task { await audio.authorize() } }
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
    }
}
