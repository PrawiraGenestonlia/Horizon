import CoreVideo
import Foundation
import Testing

@testable import HorizonKit

/// Pre-render a scrolling test pattern to time the encoder independently
/// of drawing, screen capture, transport and viewer performance.
@Test func maximumVideoRoundTrip() throws {
    for fast in [false, true] {
        for format in [kCVPixelFormatType_32BGRA, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] {
            let quality = StreamQuality.uhd
            let encoder = try Encoder(quality: quality, lowLatency: fast)
            let decoder = Decoder()
            encoder.setTarget(StreamPolicy.localLimit)
            #expect(encoder.lastTarget == 120_000_000)
            let planar = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            let frames = try (0..<3).map { index in
                var output: CVPixelBuffer?
                try check(
                    CVPixelBufferCreate(
                        nil, quality.width, quality.height, format,
                        [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &output),
                    "Video test")
                let buffer = try #require(output)
                try check(CVPixelBufferLockBaseAddress(buffer, []), "Lock")
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                if planar {
                    let chroma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
                    memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * (quality.height / 2))
                }
                let base = try #require(
                    planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer))
                let stride =
                    planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
                for row in 0..<quality.height {
                    let bright = (row + index * 4) % 40 < 20
                    memset(base.advanced(by: row * stride), bright ? 220 : 32, stride)
                }
                return buffer
            }
            var times = [Double]()
            for frame in 1...30 {
                try autoreleasepool {
                    let id = UInt64(frame)
                    let start = now()
                    let packet = try encoder.compress(
                        frames[frame % 3], id: id, stamp: start, force: frame == 1, audio: Tone.samples(id))
                    if frame > 3 { times.append(ms(start)) }
                    let checked = try Packet.parse(packet.framed().dropFirst(4))
                    let decoded = try #require(try decoder.decode(checked))
                    #expect(decoded.id == id)
                    #expect(CVPixelBufferGetWidth(decoded.buffer) == quality.width)
                    #expect(CVPixelBufferGetHeight(decoded.buffer) == quality.height)
                }
            }
            let label = (planar ? "420v" : "BGRA") + (fast ? " realtime" : " standard")
            print(String(format: "4K %@ encode median %.2f ms", label, times.sorted()[times.count / 2]))
        }
    }
}

@Test func nativeCaptureFollowsTheNegotiatedLocalPolicy() throws {
    let backing = try #require(StreamQuality.format(width: 3024, height: 1964))
    let hd = StreamQuality.bestLocal(width: 1920, height: 1080, logical: CGSize(width: 1920, height: 1080))
    #expect(hd == .hd)
    let maximum = StreamPolicy(.maximum)
    #expect(maximum.captureQuality(local: true, supported: true, native: hd) == hd)
    #expect(maximum.captureQuality(local: false, supported: true, native: backing) == .uhd)
    #expect(maximum.captureQuality(local: true, supported: false, native: backing) == .uhd)
    for fixed in [StreamProfile.responsive, .balanced, .fidelity] {
        #expect(StreamPolicy(fixed).captureQuality(local: true, supported: true, native: backing) == fixed.initial)
    }
    var automatic = StreamPolicy(.automatic)
    for _ in 0..<8 {
        #expect(automatic.captureQuality(local: true, supported: true, native: backing) == .hd)
        automatic.observe(delay: 10, framesPerSecond: 55)
    }
    #expect(automatic.captureQuality(local: true, supported: true, native: backing) == backing)
    #expect(automatic.captureQuality(local: false, supported: true, native: backing) == .uhd)
    #expect(automatic.captureQuality(local: true, supported: false, native: backing) == .uhd)
    for _ in 0..<2 { automatic.observe(delay: 72, framesPerSecond: 10) }
    #expect(automatic.captureQuality(local: true, supported: true, native: backing) == .hd)
}

private func picture(_ id: UInt64, key: Bool = false, bytes: Int = 32) -> Packet {
    Packet(
        id: id, stamp: id, key: key, sps: Data([1]), pps: Data([2]),
        video: Data(repeating: 7, count: bytes), audio: Data(count: Packet.audioBytes))
}

@Test func captureGapRetiresOutstandingFramesAndResumesWithAKeyFrame() throws {
    var output = VideoOutput()
    let first = output.reserve(cap: 120)
    let sent = try output.finish(.success(picture(first.id, key: true)), id: first.id)
    #expect(sent.map(\.id) == [1])
    let second = output.reserve(cap: 120)
    let third = output.reserve(cap: 120)
    _ = try output.finish(.success(picture(third.id)), id: third.id)
    output.interruptCapture()
    let stale = try output.finish(.success(picture(second.id)), id: second.id)
    #expect(stale.isEmpty && output.encoding == 0)
    let next = output.reserve(cap: 12)
    #expect(next.restart && next.cap == 12)
    let resumed = try output.finish(.success(picture(next.id, key: true)), id: next.id)
    #expect(resumed.count == 1 && resumed.first?.key == true && resumed.first?.id == 2)
}

@Test func oversizedPictureDiscardsItsDependantsAndRestartsWithBoundedBudget() throws {
    var output = VideoOutput()
    let first = output.reserve(cap: 120)
    let second = output.reserve(cap: 120)
    #expect(output.encoding == 2)
    let queued = try output.finish(.success(picture(second.id)), id: second.id)
    #expect(queued.isEmpty && output.encoding == 2)
    // A video block can fit alone yet overflow once headers and audio are present.
    let oversized = picture(first.id, key: true, bytes: Packet.maximum - 1)
    let discard = try output.finish(.success(oversized), id: first.id)
    #expect(discard.isEmpty && output.encoding == 0)
    let key = output.reserve(cap: 120)
    #expect(key.restart && key.cap == 24)
    let fresh = try output.finish(.success(picture(key.id, key: true)), id: key.id)
    let parsed = try Packet.parse(try #require(fresh.first).framed().dropFirst(4))
    #expect(parsed.key && parsed.id == 1 && parsed.stamp == key.id)
    for (cap, expected) in [(5, 5), (120, 48), (40, 40), (120, 72), (6, 6), (120, 96), (120, 96)] {
        let t = output.reserve(cap: cap)
        #expect(!t.restart && t.cap == expected)
        _ = try output.finish(.success(picture(t.id)), id: t.id)
    }
    let resumed = output.reserve(cap: 120)
    #expect(!resumed.restart && resumed.cap == 120)
}

@Test func droppedPicturesPreserveDecoderSequenceAndUnexpectedErrorsFail() throws {
    var output = VideoOutput()
    let first = output.reserve(cap: 40)
    _ = try output.finish(.success(picture(first.id, key: true)), id: first.id)
    let drop = output.reserve(cap: 40)
    let last = output.reserve(cap: 40)
    _ = try output.finish(.success(picture(last.id)), id: last.id)
    let batch = try output.finish(.failure(VideoMiss.dropped), id: drop.id)
    #expect(batch.map(\.id) == [2] && batch.first?.stamp == last.id)
    #expect(output.encoding == 0)
    #expect(throws: Failure.self) { try output.finish(.success(picture(last.id)), id: last.id) }
    let next = output.reserve(cap: 40)
    #expect(!next.restart && next.cap == 40)
    #expect(throws: Failure.self) { try output.finish(.failure(Failure.invalid("Codec error")), id: next.id) }
}

@Test func lostKeyFrameRecoveryIsBounded() throws {
    var output = VideoOutput()
    let first = output.reserve(cap: 120)
    _ = try output.finish(.failure(VideoMiss.oversize), id: first.id)
    for budget in [24, 12, 6] {
        let retry = output.reserve(cap: 120)
        #expect(retry.restart && retry.cap == budget)
        if budget > 6 {
            _ = try output.finish(.failure(VideoMiss.oversize), id: retry.id)
        } else {
            #expect(throws: Failure.self) { try output.finish(.failure(VideoMiss.oversize), id: retry.id) }
        }
    }
}
