import CoreVideo
import Foundation
import Testing

@testable import HorizonKit

@Test func independentDeviceAccounts() throws {
    let a = String(repeating: "A", count: 64)
    let b = String(repeating: "B", count: 64)
    let accounts = [true, false].flatMap { host in
        [nil, a, b].map { PairSecret.account(host: host, peer: $0) }
    }
    #expect(Set(accounts).count == 6)
    #expect(accounts.contains("viewer"))
    #expect(accounts.contains("mac"))
    let fresh = PairSecret()
    var grant = ViewerSettings()
    grant.fastConnect = true
    grant.control = true
    grant.display = UUID()
    let data = try fresh.data(peer: b, record: HostRecord(owner: a, settings: grant))
    let stored = try PairSecret.decode(data, host: true).1
    #expect(stored.settings(for: a) == grant)
    #expect(stored.settings(for: b) == ViewerSettings())
    #expect(!stored.canRescan(peer: b))
}

@Test func adaptiveVideoRespondsToSustainedChanges() {
    var mode = StreamPolicy(.automatic)
    for _ in 0..<7 { mode.observe(delay: 8, framesPerSecond: 57) }
    #expect(mode.resolution == .hd)
    mode.observe(delay: nil, framesPerSecond: 0)
    mode.observe(delay: 8, framesPerSecond: 57)
    #expect(mode.resolution == .hd)
    for _ in 0..<7 { mode.observe(delay: 8, framesPerSecond: 57) }
    #expect(mode.resolution == .uhd)
    mode.observe(delay: 80, framesPerSecond: 10)
    #expect(mode.resolution == .uhd)
    mode.observe(delay: 72, framesPerSecond: 12)
    #expect(mode.resolution == .hd)
    #expect(mode.targetMbps <= 10)
    for _ in 0..<25 { mode.observe(delay: 7, framesPerSecond: 48) }
    #expect(mode.resolution == .hd)
    for _ in 0..<60 { mode.observe(delay: 7, framesPerSecond: 48, cap: 8) }
    #expect(mode.resolution == .hd)
    for _ in 0..<60 { mode.observe(delay: 100, framesPerSecond: 4) }
    #expect(mode.targetMbps == 4)
}

@Test func fixedQualityStaysFixed() {
    for preset in [StreamProfile.responsive, .balanced, .fidelity, .maximum] {
        var mode = StreamPolicy(preset)
        for _ in 0..<90 { mode.observe(delay: 5, framesPerSecond: 60) }
        for _ in 0..<30 { mode.observe(delay: 135, framesPerSecond: 4) }
        #expect(mode.resolution == preset.initial)
    }
}

@Test func scanProgressExpiresAndResets() throws {
    let code = OpticalCode()
    let pin = String(repeating: "B", count: 64)
    let now = ContinuousClock.now
    var reader = OpticalReader()
    #expect(!reader.waitingForSecondPart(at: now))
    #expect(reader.read(code.frame(pin: pin, second: true), now: now) == nil)
    #expect(reader.waitingForSecondPart(at: now))
    #expect(!reader.waitingForSecondPart(at: now.advanced(by: .seconds(5))))
    #expect(reader.read(code.frame(pin: pin, second: false), now: now.advanced(by: .seconds(6))) == nil)
    #expect(reader.read(code.frame(pin: pin, second: true), now: now.advanced(by: .seconds(7))) != nil)
    #expect(!reader.waitingForSecondPart(at: now.advanced(by: .seconds(7))))
}

@Test func liveQualityChangeDecodesOnOneViewer() throws {
    let decoder = Decoder()
    for (index, quality) in [StreamQuality.hd, .uhd, .hd].enumerated() {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil, quality.width, quality.height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &buffer)
        try #require(status == 0)
        let image = try #require(buffer)
        CVPixelBufferLockBaseAddress(image, [])
        memset(CVPixelBufferGetBaseAddress(image), 0, CVPixelBufferGetBytesPerRow(image) * quality.height)
        CVPixelBufferUnlockBaseAddress(image, [])
        let encoder = try Encoder(quality: quality)
        encoder.setTarget(6)
        let id = UInt64(index + 1)
        let packet = try encoder.compress(image, id: id, stamp: id, force: true, audio: Tone.samples(id))
        let parsed = try Packet.parse(packet.framed().dropFirst(4))
        let decoded = try #require(try decoder.decode(parsed))
        #expect(CVPixelBufferGetWidth(decoded.buffer) == quality.width)
        #expect(CVPixelBufferGetHeight(decoded.buffer) == quality.height)
    }
}

@Test func oneThousandRecoveryTransitions() {
    struct Link: Identifiable { let id = UUID() }
    for _ in 0..<1000 {
        let first = Link()
        let pending = Link()
        let resumed = Link()
        var state = ConnectionFlow.session(first)
        let interrupted = state.interrupt(from: first, retry: pending)
        #expect(interrupted)
        let reconnected = state.resume(from: pending, next: resumed)
        #expect(reconnected)
        let staleFinished = state.finish(from: first)
        #expect(!staleFinished)
        let lateResumed = state.resume(from: pending, next: first)
        #expect(!lateResumed)
        let ended = state.finish(from: resumed)
        #expect(ended)
        let idle = state.current == nil && state.recovery == nil
        #expect(idle)
    }
}
