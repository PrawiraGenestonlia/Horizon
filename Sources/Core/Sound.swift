import AVFoundation
import os

// Signed little-endian mono PCM on the wire. Resample real device formats
// using AVAudioConverter before splitting into bounded network blocks.
final class PCMEncoder {
    private var converter: AVAudioConverter?
    private let wire = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 48000, channels: 1, interleaved: false)!
    func encode(_ input: AVAudioPCMBuffer, deliver: (Data) -> Void) {
        guard input.frameLength > 0, input.format.sampleRate > 0 else { return }
        if converter?.inputFormat != input.format {
            converter = AVAudioConverter(from: input.format, to: wire)
            converter?.primeMethod = .none
        }
        let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * 48000 / input.format.sampleRate)) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: capacity) else { return }
        var error: NSError?
        let source = SampleSource(input)
        let result = converter.convert(to: out, error: &error) { _, status in source.read(status) }
        guard result != .error, let samples = out.int16ChannelData?[0] else { return }
        for start in stride(from: 0, to: Int(out.frameLength), by: 480) {
            deliver(Data(bytes: samples + start, count: min(480, Int(out.frameLength) - start) * 2))
        }
    }
    private final class SampleSource: @unchecked Sendable {
        private var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func read(_ state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            state.pointee = buffer == nil ? .noDataNow : .haveData
            defer { buffer = nil }
            return buffer
        }
    }
}

// Network.framework may complete several sends together. Bound by PCM time
// as well as count so short capture tails don't consume the entire window.
// At 48 kHz mono Int16 this is 120 ms (still three full fallback messages).
struct AudioSendWindow {
    private(set) var pendingBytes = 0
    private var packets = 0

    mutating func reserve(_ bytes: Int) -> Bool {
        guard (2...3840).contains(bytes), bytes.isMultiple(of: 2),
            packets < 16, pendingBytes + bytes <= 11_520
        else { return false }
        pendingBytes += bytes
        packets += 1
        return true
    }

    mutating func complete(_ bytes: Int) {
        pendingBytes -= bytes
        packets -= 1
    }
}

/// Scheduling policy in 48 kHz frames. Buffer 50 ms for small packets.
/// For larger batches, keep two packets plus one render quantum so one
/// delayed batch can arrive alongside the next. Mute and session changes
/// invalidate both outstanding render callbacks and the short-clip timer.
struct PCMPlayout {
    static let startFrames = 2_400
    static let maximumFrames = 8_640
    private(set) var target = startFrames
    private(set) var frames = 0
    private(set) var playing = false
    private(set) var generation: UInt64 = 0

    mutating func enqueue(_ count: Int) -> Bool {
        guard (1...1920).contains(count), frames + count <= Self.maximumFrames else { return false }
        if !playing { target = max(target, count * 2 + 480) }
        frames += count
        return true
    }

    mutating func begin(generation token: UInt64, timedOut: Bool = false) -> Bool {
        guard generation == token, !playing, frames > 0, timedOut || frames >= target else {
            return false
        }
        playing = true
        return true
    }

    mutating func rendered(_ count: Int, generation token: UInt64) -> Bool {
        guard generation == token, playing, count > 0, count <= frames else { return false }
        frames -= count
        guard frames == 0 else { return false }
        reset()
        return true
    }

    mutating func reset() {
        generation &+= 1
        frames = 0
        target = Self.startFrames
        playing = false
    }
}

public final class Playback: @unchecked Sendable {
    private let engine: AVAudioEngine
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private let queue = DispatchQueue(label: "Horizon.output", qos: .userInitiated)
    // Bound work awaiting conversion as well as audio scheduled in the engine.
    private let slots = DispatchSemaphore(value: 32)
    private var playout = PCMPlayout()
    private var stopped = false

    public convenience init() throws {
        try self.init(engine: AVAudioEngine())
    }

    init(engine: AVAudioEngine) throws {
        self.engine = engine
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
    }

    public func play(_ data: Data?) {
        guard let data else {
            queue.async { [self] in
                guard !stopped else { return }
                playout.reset()
                player.stop()
            }
            return
        }
        guard (2...3840).contains(data.count), data.count.isMultiple(of: 2),
            slots.wait(timeout: .now()) == .success
        else { return }
        queue.async { [self] in
            let count = data.count / 2
            let length = AVAudioFrameCount(count)
            guard !stopped, engine.isRunning,
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
                let output = buffer.floatChannelData?[0], playout.enqueue(count)
            else {
                slots.signal()
                return
            }
            buffer.frameLength = length
            data.withUnsafeBytes { raw in
                for i in 0..<count {
                    let sample = raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)
                    output[i] = Float(Int16(littleEndian: sample)) / 32768
                }
            }
            let token = playout.generation
            // Release capacity at render time. Waiting for a Bluetooth device
            // to finish playback incorrectly counts its output latency as backlog.
            player.scheduleBuffer(buffer, completionCallbackType: .dataRendered) { [weak self, slots] _ in
                slots.signal()
                self?.queue.async { [weak self] in
                    guard let self, self.playout.rendered(count, generation: token) else { return }
                    self.player.pause()
                }
            }
            if playout.begin(generation: token) {
                player.play()
            } else if playout.frames == count {
                // A notification or a short talkback utterance might be the
                // only sound. It must not wait indefinitely for another block.
                queue.asyncAfter(deadline: .now() + .milliseconds(110)) { [weak self] in
                    guard let self, !self.stopped, self.engine.isRunning,
                        self.playout.begin(generation: token, timedOut: true)
                    else { return }
                    self.player.play()
                }
            }
        }
    }

    public func stop() {
        queue.sync {
            stopped = true
            playout.reset()
            player.stop()
            engine.stop()
        }
    }
}

// AVAudioEngine invokes this block on its own audio thread. A closure made
// inside @MainActor start() can inherit main-actor isolation and trap on
// the first buffer. Keep both the block factory and conversion off that actor.
nonisolated final class MicrophoneTap: Sendable {
    private struct State {
        let encoder = PCMEncoder()
        let deliver: @Sendable (Data) -> Void
    }
    // Each press owns a fresh converter. Closing also fences in-flight
    // submission before Talkback queues the final mute for this grant.
    private let state: OSAllocatedUnfairLock<State?>
    init(deliver: @escaping @Sendable (Data) -> Void) {
        state = OSAllocatedUnfairLock(uncheckedState: State(deliver: deliver))
    }
    var callback: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { @Sendable [self] buffer, _ in
            // The borrowed buffer never leaves this synchronous callback.
            state.withLockUnchecked { current in
                guard let current else { return }
                current.encoder.encode(buffer, deliver: current.deliver)
            }
        }
    }
    func close() { state.withLock { $0 = nil } }
}

@MainActor public final class Talkback {
    private var engine: AVAudioEngine?
    private var capture: MicrophoneTap?
    private var grant: UUID?
    public var isCurrent: Bool { grant != nil && link?.voiceGrant == grant && link?.phase == .active }
    private weak var link: PrivateSession?
    public init() {}
    public func start(_ session: PrivateSession) throws {
        guard engine == nil, let grant = session.voiceGrant, session.phase == .active else {
            throw Failure.invalid("Microphone is not enabled by the Mac.")
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw Failure.invalid("Allow microphone access first.")
        }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw Failure.invalid("No microphone available.")
        }
        let capture = MicrophoneTap { [weak session] samples in
            session?.sendVoice(samples, grant: grant)
        }
        // Let the input node select the native format for the current route.
        // The encoder normalizes each buffer to the wire format.
        input.installTap(onBus: 0, bufferSize: 480, format: nil, block: capture.callback)
        do { try audio.start() } catch {
            capture.close()
            input.removeTap(onBus: 0)
            audio.stop()
            session.sendVoice(nil, grant: grant)
            throw error
        }
        self.grant = grant
        self.capture = capture
        link = session
        engine = audio
    }
    public func stop() {
        guard let engine else { return }
        capture?.close()
        capture = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let grant { link?.sendVoice(nil, grant: grant) }
        grant = nil
        self.engine = nil
        link = nil
    }
}
