import AVFoundation
import os

/// One system decoder for the lifetime of the viewer, including PiP. AVKit
/// retains ownership when the app moves out of the foreground. The transport
/// supplies one authenticated access unit at a time, so no queue can grow here.
@MainActor public final class LiveVideo {
    public let layer = AVSampleBufferDisplayLayer()
    private var format: CMVideoFormatDescription?
    private var parameters: [Data] = []
    private var needsKey = true
    private nonisolated let waitingForSync = OSAllocatedUnfairLock(initialState: false)
    nonisolated var needsRefresh: Bool { waitingForSync.withLock { $0 } && !paused }
    private var stopped = false
    private var shielded = false
    /// Discard queued and displayed pixels on a phone lock. This is separate
    /// from the AVKit pause flag, which the system can change during teardown.
    public func protectDisplay(_ protected: Bool) {
        guard !stopped, shielded != protected else { return }
        shielded = protected
        needsKey = true
        if protected {
            layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        }
    }
    private nonisolated let frozen = OSAllocatedUnfairLock(initialState: false)
    public nonisolated var paused: Bool {
        get { frozen.withLock { $0 } }
        set { frozen.withLock { $0 = newValue } }
    }
    public init() {
        layer.videoGravity = .resizeAspect
    }

    func enqueue(_ packet: Packet) throws -> Bool {
        guard !stopped, !shielded else { return false }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
            needsKey = true
        }
        if paused {
            needsKey = true
            return false
        }
        if parameters != [packet.sps, packet.pps] {
            guard packet.key else { throw Failure.invalid("Missing video configuration") }
            format = try packet.videoFormat()
            parameters = [packet.sps, packet.pps]
            needsKey = true
        }
        guard let format, format.dimensions.width == packet.quality.width,
            format.dimensions.height == packet.quality.height
        else {
            throw Failure.invalid("Unexpected video dimensions")
        }
        if needsKey && !packet.key {
            waitingForSync.withLock { $0 = true }
            return false
        }
        guard renderer.isReadyForMoreMediaData else {
            waitingForSync.withLock { $0 = true }
            // Discard dependent frames rather than feeding a broken reference chain.
            needsKey = true
            return false
        }
        let sample = try packet.sample(format: format, timestamp: CMClockGetTime(CMClockGetHostTimeClock()))
        sample.sampleAttachments[0][.displayImmediately] = true
        renderer.enqueue(sample)
        if needsKey { waitingForSync.withLock { $0 = false } }
        needsKey = false
        return true
    }

    public func clear() {
        stopped = true
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        format = nil
        parameters.removeAll()
    }
}
