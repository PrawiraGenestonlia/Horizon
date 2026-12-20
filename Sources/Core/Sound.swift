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

// All player mutations are serialized. No more than six 10 ms blocks are
// scheduled. A slow route drops audio instead of accumulating latency.
public final class Playback: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private let queue = DispatchQueue(label: "Horizon.output", qos: .userInitiated)
    private let slots = DispatchSemaphore(value: 6)
    private var stopped = false
    public init() throws {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.play()
    }
    public func play(_ data: Data?) {
        guard let data else {
            queue.async { [self] in
                guard !stopped else { return }
                player.stop()
                if engine.isRunning { player.play() }
            }
            return
        }
        guard data.count >= 2, data.count <= 3840, data.count.isMultiple(of: 2),
            slots.wait(timeout: .now()) == .success
        else { return }
        queue.async { [self] in
            let n = AVAudioFrameCount(data.count / 2)
            guard !stopped, engine.isRunning, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else {
                slots.signal()
                return
            }
            b.frameLength = n
            data.withUnsafeBytes { raw in
                for i in 0..<Int(n) {
                    b.floatChannelData![0][i] =
                        Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)))
                        / 32768
                }
            }
            player.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { [slots] _ in slots.signal() }
        }
    }
    public func stop() {
        queue.sync {
            stopped = true
            player.stop()
            engine.stop()
        }
    }
}

@MainActor public final class Talkback {
    private var engine: AVAudioEngine?
    private var capture: Capture?
    private weak var link: PrivateSession?
    public init() {}
    public func start(_ session: PrivateSession) throws {
        guard engine == nil, session.voiceEnabled, session.phase == .active else {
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
        let capture = Capture(session)
        input.installTap(onBus: 0, bufferSize: 480, format: format) { buffer, _ in capture.submit(buffer) }
        do { try audio.start() } catch {
            input.removeTap(onBus: 0)
            throw error
        }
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
        link?.sendVoice(nil)
        self.engine = nil
        link = nil
    }
    // The audio tap supplies buffers serially. No sample data is retained.
    private final class Capture: @unchecked Sendable {
        let converter = PCMEncoder()
        let gate: OSAllocatedUnfairLock<PrivateSession?>
        init(_ session: PrivateSession) { gate = OSAllocatedUnfairLock(initialState: session) }
        func close() { gate.withLock { $0 = nil } }
        func submit(_ b: AVAudioPCMBuffer) {
            converter.encode(b) { samples in gate.withLock { $0?.sendVoice(samples) } }
        }
    }
}
