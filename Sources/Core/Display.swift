#if os(macOS)
    import AppKit
    import ScreenCaptureKit
    import os
    import ColorSync

    // First selection always uses the system picker. Restore only an explicitly saved display.
    public final class DisplayPicker: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate,
        @unchecked Sendable
    {
        private weak var session: PrivateSession?
        private let converter = PCMEncoder()
        @MainActor private var shareSound = false
        private let output = DispatchQueue(label: "Horizon.capture", qos: .userInteractive)
        @MainActor private var stream: SCStream?
        @MainActor private var installed = false

        @MainActor public private(set) var selectedID: UUID?
        @MainActor private var configuration: SCStreamConfiguration?
        @MainActor private var changingSound = false
        @MainActor public func updateSound(_ enabled: Bool) async throws {
            guard let stream, let configuration, !changingSound, session?.showingDisplay == true else {
                throw Failure.invalid("Wait for display sharing to start.")
            }
            changingSound = true
            defer { changingSound = false }
            if enabled && !shareSound {
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: output)
            }
            configuration.capturesAudio = enabled
            if !enabled { session?.shareAudio(false) }
            do {
                try await stream.updateConfiguration(configuration)
                if !enabled && shareSound { try stream.removeStreamOutput(self, type: .audio) }
                shareSound = enabled
                session?.shareAudio(enabled)
            } catch {
                end()
                throw error
            }
        }
        private static func identifier(_ id: CGDirectDisplayID) -> UUID? {
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
            return UUID(uuidString: CFUUIDCreateString(nil, uuid) as String)
        }
        @MainActor public func resume(_ id: UUID, sound: Bool) async -> Bool {
            guard session?.canChooseDisplay == true, !installed, CGPreflightScreenCaptureAccess(),
                let content = try? await SCShareableContent.excludingDesktopWindows(
                    true, onScreenWindowsOnly: true)
            else { return false }
            let displays = content.displays.filter { Self.identifier($0.displayID) == id }
            guard !Task.isCancelled, session?.canChooseDisplay == true, !installed,
                displays.count == 1, let screen = displays.first
            else { return false }
            install(sound: sound)
            contentSharingPicker(
                .shared, didUpdateWith: SCContentFilter(display: screen, excludingWindows: []), for: nil)
            return true
        }
        private let quality: StreamQuality
        @MainActor public init(session: PrivateSession) {
            self.session = session
            self.quality = session.quality
        }

        @MainActor public func choose(sound: Bool = false) {
            if let stream, session?.showingDisplay == true {
                session?.allowControl(false)
                SCContentSharingPicker.shared.present(for: stream, using: .display)
                return
            }
            guard session?.canChooseDisplay == true, !installed else { return }
            install(sound: sound)
            SCContentSharingPicker.shared.present(using: .display)
        }
        @MainActor private func install(sound: Bool) {
            shareSound = sound
            let picker = SCContentSharingPicker.shared
            var config = SCContentSharingPickerConfiguration()
            config.allowedPickerModes = [.singleDisplay]
            config.allowsChangingSelectedContent = true
            picker.defaultConfiguration = config
            picker.add(self)
            picker.isActive = true
            installed = true
            let center = NSWorkspace.shared.notificationCenter
            for name in [
                NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.sessionDidResignActiveNotification,
            ] {
                center.addObserver(self, selector: #selector(end), name: name, object: nil)
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(end),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)

        }

        @objc private func end() { session?.stop() }

        @MainActor public func stop() {
            guard installed else { return }
            installed = false
            NSWorkspace.shared.notificationCenter.removeObserver(self)
            NotificationCenter.default.removeObserver(self)
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            stream?.stopCapture(completionHandler: nil)
            stream = nil
        }

        public func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
            Task { @MainActor in if self.stream == nil { self.stop() } }
        }
        public func contentSharingPickerStartDidFailWithError(_ error: Error) { end() }

        // Pass the picker-provided filter to the main actor exactly once. The
        // delegate does not access it again and the app never mutates it.
        private struct Selection: @unchecked Sendable {
            let value: SCContentFilter
            let target: SCStream?
        }
        public func contentSharingPicker(
            _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
        ) {
            let selection = Selection(value: filter, target: stream)
            Task { @MainActor in
                let filter = selection.value
                guard self.installed, self.session?.phase == .active, filter.style == .display,
                    filter.includedDisplays.count == 1, let display = filter.includedDisplays.first
                else { return }
                if let active = self.stream {
                    guard selection.target === active, self.session?.showingDisplay == true else { return }
                    self.session?.allowControl(false)
                    do {
                        try await active.updateContentFilter(filter)
                        guard self.installed, self.stream === active else { return }
                        self.selectedID = Self.identifier(display.displayID)
                        self.session?.selectDisplay(display.displayID, sound: self.shareSound)
                    } catch { self.end() }
                    return
                }
                guard selection.target == nil, self.session?.canChooseDisplay == true else { return }
                let config = SCStreamConfiguration()
                config.width = quality.width
                config.height = quality.height
                config.scalesToFit = true
                config.preservesAspectRatio = true
                config.backgroundColor = .black
                config.showsCursor = true
                config.queueDepth = 4
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.capturesAudio = self.shareSound
                config.excludesCurrentProcessAudio = true
                config.sampleRate = 48000
                config.channelCount = 2
                config.captureMicrophone = false
                config.streamName = "Horizon"
                let capture = SCStream(filter: filter, configuration: config, delegate: self)
                self.configuration = config
                self.stream = capture
                do {
                    self.selectedID = Self.identifier(display.displayID)
                    self.session?.selectDisplay(display.displayID, sound: self.shareSound)
                    if self.shareSound {
                        try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.output)
                    }
                    try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.output)
                    try await capture.startCapture()
                    if !self.installed || self.session?.phase != .active { try? await capture.stopCapture() }
                } catch { self.end() }
            }
        }

        public func stream(_ stream: SCStream, didStopWithError error: Error) { end() }
        public func streamDidBecomeInactive(_ stream: SCStream) { end() }
        public func stream(
            _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
        ) {
            if type == .audio {
                guard var description = sampleBuffer.formatDescription?.audioStreamBasicDescription,
                    let format = AVAudioFormat(streamDescription: &description)
                else { return }
                try? sampleBuffer.withAudioBufferList { list, _ in
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer)
                    else { return }
                    converter.encode(buffer) { session?.sendSound($0) }
                }
                return
            }
            guard type == .screen, sampleBuffer.isValid,
                let entries = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                let raw = entries.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
            else {
                end()
                return
            }
            if status == .idle || status == .started { return }
            guard status == .complete, let buffer = sampleBuffer.imageBuffer,
                CVPixelBufferGetWidth(buffer) == quality.width, CVPixelBufferGetHeight(buffer) == quality.height
            else {
                end()
                return
            }
            session?.updateDisplay(Frame(buffer: buffer, id: 0, stamp: now()))
        }
    }
#endif
