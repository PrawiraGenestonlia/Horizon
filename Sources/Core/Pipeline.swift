import CoreVideo
import Foundation
import os

private let log = OSLog(subsystem: "local.horizon", category: .pointsOfInterest)
func event(_ name: StaticString, _ id: UInt64) {
    os_signpost(.event, log: log, name: name, "%{public}llu", id)
}
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ start: UInt64) -> Double { Double(now() - start) / 1e6 }

public struct Statistics: Sendable {
    public internal(set) var encoder = "Preparing H.264…"
    public internal(set) var produced = 0, decoded = 0, submitted = 0, tones = 0, highWater = 0
    public internal(set) var skipped = 0, stale = 0, lost = 0, resyncs = 0, rejected = 0
    public internal(set) var level = 0.0, failure: String?
    public internal(set) var bytes = 0, checksumChanges = 0
    fileprivate var previous: UInt64?
    fileprivate var timings: [String: [Double]] = [:]
    fileprivate mutating func record(_ name: String, _ duration: Double) {
        if timings[name, default: []].count >= 7200 { timings[name]?.removeFirst(3600) }
        timings[name, default: []].append(duration)
    }
    public var summary: String {
        var rows = [
            encoder,
            "produced \(produced) decoded \(decoded) layerSubmissions \(submitted) PCM \(tones) changed \(checksumChanges)",
            "inFlightMax \(highWater) skippedTicks \(skipped) stale \(stale) lost \(lost) resync \(resyncs) layerRejected \(rejected) videoBytes \(bytes)",
        ]
        for name in timings.keys.sorted() {
            let a = timings[name]!.sorted()
            rows.append(
                String(
                    format: "%@ n=%d p50=%.3f p95=%.3f ms", name, a.count, a[a.count / 2],
                    a[Int(Double(a.count) * 0.95)]))
        }
        if let failure { rows.append(failure) }
        return rows.joined(separator: "\n")
    }
}

public final class Pipeline: Sendable {
    public enum Mode: Sendable { case normal, faultTest }
    public typealias Sink = @Sendable (Frame) -> Bool
    private struct State {
        var running = true, force = true, speed = 2, inFlight = 0
        var stats = Statistics()
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let link: Loopback
    private let mode: Mode
    private let verify: Bool
    private let source, sink: Sink?
    public var stats: Statistics { state.withLock { $0.stats } }
    public func setSpeed(_ speed: Int) { state.withLock { $0.speed = min(20, max(speed, 0)) } }

    public init(mode: Mode = .normal, verify: Bool = false, source: Sink? = nil, sink: Sink? = nil) throws {
        self.mode = mode
        self.verify = verify
        self.source = source
        self.sink = sink
        link = try Loopback()
        DispatchQueue(label: "Horizon.encoder", qos: .userInteractive).async { [weak self] in
            self?.produce()
        }
        DispatchQueue(label: "Horizon.decoder", qos: .userInteractive).async { [weak self] in
            self?.consume()
        }
    }

    public func stop() {
        state.withLock { $0.running = false }
        link.stop()
    }
    public func interrupt() { link.stop() }
    private func fail(_ error: Error) {
        state.withLock {
            if $0.running { $0.stats.failure = String(describing: error) }
            $0.running = false
        }
        link.stop()
    }
    private func produce() {
        do {
            let scene = try Scene()
            let codec = try Encoder()
            let name = codec.name
            state.withLock { $0.stats.encoder = name }
            let interval: UInt64 = 1_000_000_000 / 60
            var deadline = now()
            var id: UInt64 = 0
            while state.withLock({ $0.running }) {
                let instant = now()
                if deadline > instant { Thread.sleep(forTimeInterval: Double(deadline - instant) / 1e9) }
                let stamp = now()
                let missed = stamp > deadline ? (stamp - deadline) / interval : 0
                deadline += (missed + 1) * interval
                let request: (Int, Bool)? = state.withLock {
                    $0.stats.skipped += Int(missed)
                    guard $0.running, $0.inFlight < 2 else {
                        $0.stats.skipped += 1
                        return nil
                    }
                    $0.inFlight += 1
                    $0.stats.highWater = max($0.stats.highWater, $0.inFlight)
                    defer { $0.force = false }
                    return ($0.speed, $0.force)
                }
                guard let (speed, force) = request else { continue }
                id += 1
                try autoreleasepool {
                    event("Capture", id)
                    let frame = try scene.draw(id: id, stamp: stamp, speed: speed)
                    let draw = ms(stamp)
                    _ = source?(frame)
                    event("Encode", id)
                    let start = now()
                    let packet = try codec.compress(
                        frame.buffer, id: id, stamp: stamp, force: force, audio: Tone.samples(id))
                    let encode = ms(start)
                    state.withLock {
                        $0.stats.produced += 1
                        $0.stats.record("draw", draw)
                        $0.stats.record("encode", encode)
                        $0.stats.bytes += packet.video.count
                    }
                    if mode == .faultTest && id == 20 {
                        state.withLock {
                            $0.inFlight -= 1
                            $0.stats.lost += 1
                        }
                        return
                    }
                    event("Send", id)
                    let sent = now()
                    try link.sendPacket(packet)
                    state.withLock { $0.stats.record("send", ms(sent)) }
                }
            }
        } catch { fail(error) }
    }

    private func consume() {
        let decoder = Decoder()
        do {
            while state.withLock({ $0.running }) {
                try autoreleasepool {
                    let packet = try link.receive()
                    defer { state.withLock { $0.inFlight -= 1 } }
                    event("Receive", packet.id)
                    if mode == .faultTest && packet.id == 10 { Thread.sleep(forTimeInterval: 0.35) }
                    let rms = Tone.rms(packet.audio)
                    if verify && packet.audio != Tone.samples(packet.id) {
                        throw Failure.invalid("Unexpected PCM")
                    }
                    state.withLock {
                        $0.stats.tones += 1
                        $0.stats.level = rms
                    }
                    guard ms(packet.stamp) < 100 else {
                        decoder.reset()
                        state.withLock {
                            $0.force = true
                            $0.stats.stale += 1
                        }
                        return
                    }
                    event("Decode", packet.id)
                    let start = now()
                    let frame: Frame?
                    do { frame = try decoder.decode(packet) } catch {
                        decoder.reset()
                        if !packet.key {
                            state.withLock {
                                $0.force = true
                                $0.stats.lost += 1
                            }
                            return
                        }
                        throw error
                    }
                    guard let frame else {
                        state.withLock {
                            $0.force = true
                            $0.stats.lost += 1
                        }
                        return
                    }
                    let decode = ms(start)
                    let age = ms(packet.stamp)
                    let hash = verify ? checksum(frame.buffer) : nil
                    state.withLock {
                        $0.stats.decoded += 1
                        if packet.key && packet.id > 1 && mode == .faultTest { $0.stats.resyncs += 1 }
                        $0.stats.record("decode", decode)
                        $0.stats.record("sourceToDecode", age)
                        if let hash, let previous = $0.stats.previous, hash != previous {
                            $0.stats.checksumChanges += 1
                        }
                        $0.stats.previous = hash
                    }
                    guard ms(packet.stamp) < 100, state.withLock({ $0.running }) else {
                        state.withLock { $0.stats.stale += 1 }
                        return
                    }
                    if let sink {
                        event("Present", packet.id)
                        let accepted = sink(frame)
                        state.withLock {
                            if accepted {
                                $0.stats.submitted += 1
                                $0.stats.record("sourceToLayer", ms(packet.stamp))
                            } else {
                                $0.stats.rejected += 1
                            }
                        }
                    }
                }
            }
        } catch { fail(error) }
    }

    private func checksum(_ buffer: CVPixelBuffer) -> UInt64 {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == 0 else { return 0 }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let p = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        var result: UInt64 = 0
        for y in stride(from: 70, to: 1000, by: 17) {
            for x in stride(from: 105, to: 1870, by: 19) { result = result &* 31 &+ UInt64(p[y * row + x]) }
        }
        return result
    }
}
