import AVFoundation
import Foundation
import Testing

@testable import HorizonKit

// Exercise AVAudioPlayerNode with the production scheduler, without a
// hardware route, microphone or user content.
@Test func audioRendersAcrossPacketBoundariesAndClearsOnPause() async throws {
    let engine = AVAudioEngine()
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 480)
    let output = try Playback(engine: engine)
    defer { output.stop() }
    let player = try #require(engine.attachedNodes.compactMap { $0 as? AVAudioPlayerNode }.first)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
    func waitForPlayer(_ playing: Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while player.isPlaying != playing && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(player.isPlaying == playing)
    }
    func render() throws -> [Float] {
        let result = try engine.renderOffline(480, to: buffer)
        try #require(result == .success)
        try #require(buffer.frameLength == 480)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 480))
    }
    for packet in [480, 1920] {
        let samples = Array(repeating: Int16(8192).littleEndian, count: packet)
        for _ in 0..<(5760 / packet) { output.play(samples.withUnsafeBytes { Data($0) }) }
        try await waitForPlayer(true)
        for _ in 0..<8 {
            let frames = try render()
            #expect(frames.allSatisfy { abs($0 - 0.25) < 0.001 })
        }
        // A host revocation or PiP pause discards sound still on the queue.
        output.play(nil)
        try await waitForPlayer(false)
        let silence = try render()
        #expect(silence.allSatisfy { $0 == 0 })
    }
}

@Test func audioPrimesBothPacketSizesAndSurvivesJitter() {
    for frames in [480, 1920] {
        var window = PCMPlayout()
        let token = window.generation
        var starts = 0
        // Model a ten second stream, with periodic delayed packets arriving
        // alongside their successor. Tick in 10 ms output intervals.
        let ticks = frames / 480
        for tick in 0..<1000 {
            if tick.isMultiple(of: ticks) {
                let batch = (tick / ticks) % 11
                let packets = batch == 8 ? 0 : batch == 9 ? 2 : 1
                for _ in 0..<packets {
                    let accepted = window.enqueue(frames)
                    #expect(accepted)
                    if window.begin(generation: token) {
                        #expect(window.frames >= PCMPlayout.startFrames)
                        starts += 1
                    }
                }
            }
            if window.playing {
                let empty = window.rendered(480, generation: token)
                #expect(!empty)
            }
        }
        #expect(starts == 1)
        #expect(window.generation == token)
        #expect(window.frames < PCMPlayout.maximumFrames)
    }
}

@Test func audioDrainReprimesAndMuteInvalidatesTimersAndCallbacks() {
    var window = PCMPlayout()
    let first = window.generation
    #expect(window.enqueue(240) == true)
    #expect(window.begin(generation: first) == false)
    #expect(window.begin(generation: first, timedOut: true) == true)
    #expect(window.rendered(240, generation: first) == true)
    #expect(!window.playing)
    let second = window.generation
    #expect(window.enqueue(480) == true)
    #expect(window.begin(generation: first, timedOut: true) == false)
    #expect(window.begin(generation: second) == false)
    window.reset()
    #expect(window.frames == 0)
    #expect(window.enqueue(1920) == true)
    #expect(window.begin(generation: second, timedOut: true) == false)
    #expect(window.enqueue(1920) == true)
    #expect(window.enqueue(480) == true)
    #expect(window.begin(generation: window.generation) == true)
    #expect(window.rendered(1920, generation: second) == false)
    #expect(window.frames == 4320)
    #expect(window.rendered(1920, generation: window.generation) == false)
    #expect(window.rendered(1920, generation: window.generation) == false)
    #expect(window.rendered(480, generation: window.generation) == true)
}

@Test func audioQueueBoundsAreMeasuredInSamples() {
    var output = PCMPlayout()
    #expect(output.enqueue(0) == false)
    #expect(output.enqueue(1921) == false)
    for _ in 0..<18 { #expect(output.enqueue(480) == true) }
    #expect(output.enqueue(1) == false)
    #expect(output.frames == PCMPlayout.maximumFrames)
    var sender = AudioSendWindow()
    for bytes in [0, 1, 3839, 3842] { #expect(sender.reserve(bytes) == false) }
    // ScreenCaptureKit can send 512-frame callbacks. Each one ends in
    // a short tail. Six such callbacks should fit even as a single burst.
    for _ in 0..<6 {
        #expect(sender.reserve(960) == true)
        #expect(sender.reserve(64) == true)
    }
    for _ in 0..<6 {
        sender.complete(960)
        sender.complete(64)
    }
    #expect(sender.pendingBytes == 0)
    for _ in 0..<3 { #expect(sender.reserve(3840) == true) }
    #expect(sender.reserve(2) == false)
    sender.complete(3840)
    #expect(sender.reserve(3840) == true)
    var tiny = AudioSendWindow()
    for _ in 0..<16 { #expect(tiny.reserve(2) == true) }
    #expect(tiny.reserve(2) == false)
}
