import Foundation
import VideoToolbox
import os

func check(_ code: OSStatus, _ step: String) throws {
    if code != noErr { throw Failure.status(step, code) }
}

// Each codec belongs to one serial worker. CompleteFrames and synchronous
// decode bound the lifetime of work handed to VideoToolbox.
final class Encoder {
    let session: VTCompressionSession
    let name: String
    let quality: StreamQuality
    init(quality: StreamQuality = .hd) throws {
        self.quality = quality
        var handle: VTCompressionSession?
        let hardware = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
        func create(_ spec: CFDictionary?) -> OSStatus {
            VTCompressionSessionCreate(
                allocator: nil, width: Int32(quality.width), height: Int32(quality.height),
                codecType: kCMVideoCodecType_H264, encoderSpecification: spec,
                imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil,
                refcon: nil, compressionSessionOut: &handle)
        }
        let required = create(hardware) == 0
        if !required { try check(create(nil), "H.264 fallback unavailable") }
        guard let handle else { throw Failure.invalid("No encoder") }
        session = handle
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_ExpectedFrameRate: 60,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: 120,
            kVTCompressionPropertyKey_AverageBitRate: quality.bitrate,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
        ]
        try check(
            VTSessionSetProperties(handle, propertyDictionary: properties as CFDictionary), "Encoder settings")
        try check(VTCompressionSessionPrepareToEncodeFrames(handle), "Encoder setup")
        func property(_ key: CFString) -> CFTypeRef? {
            var result: CFTypeRef?
            _ = withUnsafeMutablePointer(to: &result) {
                VTSessionCopyProperty(handle, key: key, allocator: nil, valueOut: $0)
            }
            return result
        }
        let hw = property(kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder) as? Bool ?? required
        let identifier = property(kVTCompressionPropertyKey_EncoderID) as? String ?? "H.264"
        name = (hw ? "Hardware" : "Software fallback") + " · " + identifier
    }
    deinit { VTCompressionSessionInvalidate(session) }

    func compress(_ image: CVPixelBuffer, id: UInt64, stamp: UInt64, force: Bool, audio: Data) throws -> Packet {
        guard CVPixelBufferGetWidth(image) == quality.width, CVPixelBufferGetHeight(image) == quality.height else {
            throw Failure.invalid("Capture size changed")
        }
        let result = OSAllocatedUnfairLock<Result<Packet, Error>?>(initialState: nil)
        let options = force ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let time = CMTime(value: Int64(id), timescale: 60)
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: image, presentationTimeStamp: time,
            duration: CMTime(value: 1, timescale: 60), frameProperties: options, infoFlagsOut: nil
        ) { [quality] status, _, sample in
            let value = Result<Packet, Error> {
                try check(status, "H.264 encode")
                guard let sample, let format = sample.formatDescription, let block = sample.dataBuffer else {
                    throw Failure.invalid("Dropped encode")
                }
                func parameter(_ index: Int) throws -> Data {
                    var p: UnsafePointer<UInt8>?
                    var size = 0
                    try check(
                        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                            format, parameterSetIndex: index,
                            parameterSetPointerOut: &p, parameterSetSizeOut: &size,
                            parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil), "H.264 configuration")
                    return Data(bytes: p!, count: size)
                }
                let attachments =
                    CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]]
                let key = attachments?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool != true
                var data = Data(count: CMBlockBufferGetDataLength(block))
                try data.withUnsafeMutableBytes { bytes in
                    try check(
                        CMBlockBufferCopyDataBytes(
                            block, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!),
                        "AVCC copy")
                }
                return try Packet(
                    id: id, stamp: stamp, key: key, sps: parameter(0), pps: parameter(1), video: data,
                    audio: audio, quality: quality
                )
            }
            result.withLock { $0 = value }
        }
        try check(status, "Encoder submission")
        try check(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: time), "Encoder drain")
        guard let output = result.withLock({ $0 }) else { throw Failure.invalid("Missing access unit") }
        return try output.get()
    }
}

// VideoToolbox has finished writing when this object is published. Consumers
// only read the IOSurface, whose lifetime is retained by the buffer.
public struct Frame: @unchecked Sendable {
    public let buffer: CVPixelBuffer
    public let id, stamp: UInt64
}

final class Decoder {
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?
    private var parameters: [Data] = []
    private var expected: UInt64?
    deinit { reset() }
    func reset() {
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        expected = nil
        format = nil
    }

    func decode(_ packet: Packet) throws -> Frame? {
        if packet.id != expected || parameters != [packet.sps, packet.pps] { reset() }
        guard session != nil || packet.key else { return nil }
        if session == nil {
            parameters = [packet.sps, packet.pps]
            let format = try packet.videoFormat()
            self.format = format
            let attrs: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
            ]
            try check(
                VTDecompressionSessionCreate(
                    allocator: nil, formatDescription: format,
                    decoderSpecification: nil, imageBufferAttributes: attrs as CFDictionary,
                    outputCallback: nil, decompressionSessionOut: &session), "Decoder setup")
            try check(
                VTSessionSetProperty(session!, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue),
                "Real-time decode")
        }
        guard format?.dimensions.width == Int32(packet.quality.width),
            format?.dimensions.height == Int32(packet.quality.height)
        else { throw Failure.invalid("Unexpected video dimensions") }
        guard let format else { throw Failure.invalid("Missing video format") }
        let sample = try packet.sample(
            format: format,
            timestamp: CMTime(value: Int64(clamping: packet.id), timescale: 60))
        let output = OSAllocatedUnfairLock<Frame?>(initialState: nil)
        try check(
            VTDecompressionSessionDecodeFrame(session!, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
                status, _, image, _, _ in
                if status == noErr, let image, CVPixelBufferGetWidth(image) == packet.quality.width,
                    CVPixelBufferGetHeight(image) == packet.quality.height
                {
                    let frame = Frame(buffer: image, id: packet.id, stamp: packet.stamp)
                    output.withLock { $0 = frame }
                }
            }, "H.264 decode")
        let frame = output.withLock { $0 }
        expected = frame == nil ? nil : packet.id &+ 1
        return frame
    }
}

// Build the same dimension-checked AVCC sample for the desktop decoder and
// for the native AVKit renderer that owns iPhone playback during PiP.
extension Packet {
    func videoFormat() throws -> CMVideoFormatDescription {
        let packet = self
        var format: CMVideoFormatDescription?
        try packet.sps.withUnsafeBytes { a in
            try packet.pps.withUnsafeBytes { b in
                let pointers = [
                    a.bindMemory(to: UInt8.self).baseAddress!, b.bindMemory(to: UInt8.self).baseAddress!,
                ]
                try check(
                    CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: nil, parameterSetCount: 2,
                        parameterSetPointers: pointers, parameterSetSizes: [a.count, b.count],
                        nalUnitHeaderLength: 4,
                        formatDescriptionOut: &format), "Video format")
            }
        }
        guard let format, format.dimensions.width == packet.quality.width,
            format.dimensions.height == packet.quality.height
        else {
            throw Failure.invalid("Unexpected video dimensions")
        }
        return format
    }
    func sample(format: CMVideoFormatDescription, timestamp: CMTime) throws -> CMSampleBuffer {
        guard format.dimensions.width == quality.width, format.dimensions.height == quality.height else {
            throw Failure.invalid("Unexpected video dimensions")
        }
        let packet = self
        var block: CMBlockBuffer?
        let n = packet.video.count
        try check(
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: n,
                blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                dataLength: n, flags: 0, blockBufferOut: &block), "Decode storage")
        try packet.video.withUnsafeBytes { data in
            try check(
                CMBlockBufferReplaceDataBytes(
                    with: data.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0,
                    dataLength: n), "Decode copy")
        }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: timestamp,
            decodeTimeStamp: .invalid)
        try check(
            CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: block, formatDescription: format,
                sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                sampleSizeEntryCount: 1, sampleSizeArray: [n], sampleBufferOut: &sample), "Decode sample")
        guard let sample else { throw Failure.invalid("Missing video sample") }
        sample.sampleAttachments[0][.notSync] = !key
        return sample
    }
}
