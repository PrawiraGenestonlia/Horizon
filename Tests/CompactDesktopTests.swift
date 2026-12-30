import Foundation
import Testing

@testable import HorizonKit

private func picture(display: Bool, audio: Data = Packet.silence) -> Packet {
    Packet(
        id: 9, stamp: 23, key: true, sps: Data([1, 2]), pps: Data([3, 4]),
        video: Data([1, 2, 3, 4, 5, 6]), audio: audio, display: display)
}

@Test func compactFramesRequireViewerSupportAndOnlyRemoveSilentPadding() throws {
    let screen = picture(display: true)
    let old = try screen.framed()
    let new = try screen.framed(compactDesktop: true)
    #expect(old.count - new.count == 1600)
    #expect(try new.read(0) as UInt32 == new.count - 4)
    let parsed = try Packet.parse(new.dropFirst(4), compactDesktop: true)
    #expect(try parsed.framed() == old)
    #expect(try Packet.parse(old.dropFirst(4), compactDesktop: true).framed() == old)
    #expect(throws: Failure.self) { try Packet.parse(new.dropFirst(4)) }
    for p in [picture(display: false), picture(display: true, audio: Tone.samples(2))] {
        let normal = try p.framed()
        #expect(try p.framed(compactDesktop: true) == normal)
    }
}

@Test func compactFramesKeepStrictVersionFlagsAndLengths() throws {
    let frame = try picture(display: true).framed(compactDesktop: true)
    for (index, value) in [(6, 0), (6, 1), (6, 3), (7, 1), (7, 6), (28, 255), (32, 255)] {
        var altered = frame
        altered[index] = UInt8(value)
        #expect(throws: Failure.self) { try Packet.parse(altered.dropFirst(4), compactDesktop: true) }
    }
    for cut in 0..<frame.count {
        #expect(throws: Failure.self) { try Packet.parse(frame.prefix(cut).dropFirst(4), compactDesktop: true) }
    }
    #expect(throws: Failure.self) { try Packet.parse((frame + Packet.silence).dropFirst(4), compactDesktop: true) }
}

@Test func legacyVideoStatusAndBudgetRemainCompatible() throws {
    struct OldStatus: Codable { var native: Bool }
    let previous = try JSONEncoder().encode(OldStatus(native: true))
    #expect(try JSONDecoder().decode(VideoStatus.self, from: previous).compactDesktop == nil)
    let status = try JSONEncoder().encode(VideoStatus(native: true, compactDesktop: true))
    #expect(try JSONDecoder().decode(OldStatus.self, from: status).native)
    let cap = FallbackUsage()
    #expect(cap.videoKilobits(sound: false, at: cap.began) == 1800)
    #expect(cap.videoKilobits(sound: true, at: cap.began) == 700)
    #expect(cap.videoKilobits(sound: false, compactDesktop: true, at: cap.began) == 2200)
    #expect(cap.videoKilobits(sound: true, compactDesktop: true, at: cap.began) == 1100)
}

@Test func compactDesktopSavesPaddingOnThirtyRealEncodedFrames() throws {
    let scene = try Scene(quality: .hd)
    let encoder = try Encoder(quality: .hd, framesPerSecond: 30)
    encoder.setTarget(2, fallbackKilobits: 1800)
    let decoder = Decoder()
    var previous = 0
    var compact = 0
    for index in 1...30 {
        try autoreleasepool {
            let stamp = now()
            let id = UInt64(index)
            let sample = try scene.draw(id: id, stamp: stamp, speed: 2)
            var packet = try encoder.compress(
                sample.buffer, id: id, stamp: stamp, force: index == 1, audio: Packet.silence)
            packet.display = true
            let old = try packet.framed()
            let new = try packet.framed(compactDesktop: true)
            let decoded = try Packet.parse(new.dropFirst(4), compactDesktop: true)
            #expect(decoded.video == packet.video)
            #expect(try decoder.decode(decoded) != nil)
            previous += old.count
            compact += new.count
        }
    }
    print("30 generated desktop frames, legacy bytes \(previous), compact bytes \(compact)")
    #expect(previous - compact == 48_000)
}
