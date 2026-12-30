import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import Testing

@testable import HorizonKit

@Test func negotiatedNativeFramesStayBounded() throws {
    let retina = StreamQuality.bestLocal(width: 3024, height: 1964, logical: CGSize(width: 1512, height: 982))
    #expect(retina.width == 3024 && retina.height == 1964)
    #expect(StreamQuality.bestLocal(width: 3024, height: 1964, logical: CGSize(width: 1440, height: 900)) == .uhd)
    for (width, height) in [
        (0, 0), (1921, 1080), (3840, 2159), (4096, 2160), (3024, 2220), (1920, 2160), (65535, 65535),
    ] {
        #expect(StreamQuality.format(width: width, height: height) == nil)
    }
    let bounds = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let screen = DisplayMap(bounds: bounds)
    for device in [CGSize(width: 440, height: 956), CGSize(width: 956, height: 440)] {
        var framing = DesktopFraming(.actualPixels(width: 3024, scale: 3, height: 1964))
        framing.shift(CGSize(width: 23, height: -80), in: device)
        let rect = framing.viewport(in: device).frame
        #expect(abs(rect.height * 3 - 1964) < 0.001)
        let video = framing.viewport(in: device).videoFrame
        #expect(abs(video.width * 3 - 3024) < 0.001 && abs(video.height * 3 - 1964) < 0.001)
        #expect(abs(video.minX * 3 - (video.minX * 3).rounded()) < 0.0001)
        #expect(abs(video.midX - rect.midX) <= 0.167)
        let middle = try #require(screen.point(x: 960, y: 540, dragging: false))
        #expect(middle == CGPoint(x: 756, y: 491))
        #expect(screen.point(x: 0, y: 0, dragging: false) == nil)
    }
}

@Test func nativeFitFillAndInputRespectDisplayEdges() throws {
    for dimensions in [(3024, 1964), (3440, 1440), (3840, 2160)] {
        let (w, h) = dimensions
        let source = try #require(StreamQuality.format(width: w, height: h))
        let map = DisplayMap(bounds: CGRect(x: 0, y: 0, width: w / 2, height: h / 2))
        for size in [
            CGSize(width: 440, height: 956), CGSize(width: 956, height: 440), CGSize(width: 744, height: 1133),
        ] {
            var framing = DesktopFraming()
            framing.source = source
            let view = framing.viewport(in: size)
            let image = view.videoFrame
            #expect(abs(image.width / image.height - CGFloat(w) / CGFloat(h)) < 0.0001)
            #expect(image.width <= size.width + 0.01 && image.height <= size.height + 0.01)
            #expect(abs(image.width - size.width) < 0.01 || abs(image.height - size.height) < 0.01)
            #expect(view.pixel(CGPoint(x: image.minX - 1, y: image.midY)) == nil)
            for point in [
                CGPoint(x: image.minX + 0.01, y: image.minY + 0.01),
                CGPoint(x: image.maxX - 0.01, y: image.maxY - 0.01),
            ] {
                let pixel = try #require(view.pixel(point))
                #expect(map.point(x: Int(pixel.x), y: Int(pixel.y), dragging: false) != nil)
            }
            let anchor = CGPoint(x: image.midX + image.width * 0.15, y: image.midY)
            let original = try #require(view.pixel(anchor))
            framing.magnify(4, from: anchor, to: anchor, in: size)
            let result = try #require(framing.viewport(in: size).pixel(anchor))
            #expect(abs(original.x - result.x) < 0.01)
            framing.mode = .fill
            framing.shift(CGSize(width: 10000, height: -10000), in: size)
            let filled = framing.viewport(in: size).videoFrame
            #expect(abs(filled.minX) < 0.01 && abs(filled.maxY - size.height) < 0.01)
            #expect(filled.width + 0.01 >= size.width && filled.height + 0.01 >= size.height)
        }
    }
}

@Test func privateRouteCandidatesRequireCurrentAssignment() {
    let candidates = PrivateRoutes(
        saved: "10.1.2.3", tunnels: ["10.2.2.2", "127.0.0.1", "8.8.8.8"],
        local: ["10.1.2.3", "192.168.0.2", "10.2.2.2"])
    #expect(!candidates.missingSavedAddress)
    #expect(candidates.candidates.map(\.id) == ["10.1.2.3", "10.2.2.2", "192.168.0.2"])
    #expect(candidates.candidates.map(\.tunnel) == [false, true, false])
    let stale = PrivateRoutes(saved: "10.1.2.3", tunnels: [], local: ["bad", "127.0.0.1"])
    #expect(stale.candidates.isEmpty && stale.missingSavedAddress)
}

@Test func peerVideoCapabilitiesAreOptional() throws {
    enum Previous: Codable { case heartbeat(device: String? = nil) }
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let prior = try encoder.encode(Previous.heartbeat(device: "Mac"))
    #expect(try decoder.decode(Command.self, from: prior) == .heartbeat(device: "Mac"))
    let status = VideoStatus(native: true, budget: 120, fps: 60)
    let next = try encoder.encode(Command.heartbeat(device: "iPhone", video: status))
    guard case .heartbeat("iPhone") = try decoder.decode(Previous.self, from: next) else {
        Issue.record("A previous build could not read the capabilities heartbeat.")
        return
    }
    #expect(try decoder.decode(Command.self, from: next) == .heartbeat(device: "iPhone", video: status))
}

@Test func lowTrafficDoesNotReduceMaxAndDeliveryStaysBounded() {
    var policy = StreamPolicy(.maximum)
    for _ in 0..<8 { policy.observe(delay: 48, framesPerSecond: 30, traffic: 3) }
    #expect(policy.targetMbps == 120)
    for _ in 0..<5 { policy.observe(delay: 48, framesPerSecond: 30, traffic: 91) }
    #expect(policy.targetMbps < 40)
    #expect(StreamPolicy.frameWindow(localMax: false, oldestAge: nil) == 1)
    #expect(StreamPolicy.frameWindow(localMax: true, oldestAge: 32) == 3)
    #expect(StreamPolicy.frameWindow(localMax: true, oldestAge: 48) == 2)
    #expect(StreamPolicy.frameWindow(localMax: true, oldestAge: 70) == 1)
    #expect(StreamPolicy.nextDeadline(previous: 100, now: 102, interval: 16) == 116)
    #expect(StreamPolicy.nextDeadline(previous: 100, now: 200, interval: 16) == 216)
}

/// Simulate the previous aspect-fitted 4K capture and the direct source size
/// using the same small glyphs. Compare decoded luma at original pixel centers.
private struct TextFixture {
    let width = 3024, height = 1964
    let image: CGImage
    let pixels: Data

    init() throws {
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.13, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for index in 0..<85 {
            let font = CTFontCreateWithName("Menlo" as CFString, CGFloat(12 + 2 * (index % 4)), nil)
            let line = NSAttributedString(
                string: "\(index)   let window = size.width * 0.5   // Network · Retina 0123456789",
                attributes: [
                    .init(kCTFontAttributeName as String): font,
                    .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.88, alpha: 1),
                ])
            let row = CTLineCreateWithAttributedString(line)
            for x in [40, 800, 1560, 2320] {
                context.textPosition = CGPoint(x: x, y: 22 + 23 * index)
                CTLineDraw(row, context)
            }
        }
        image = try #require(context.makeImage())
        pixels = Data(bytes: try #require(context.data), count: width * height)
    }

    func buffer(_ size: StreamQuality, shift: Int) throws -> CVPixelBuffer {
        var out: CVPixelBuffer?
        try check(
            CVPixelBufferCreate(
                nil, size.width, size.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &out), "Text surface"
        )
        let buffer = try #require(out)
        try check(CVPixelBufferLockBaseAddress(buffer, []), "Lock")
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let uv = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
        memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * size.height / 2)
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let context = try #require(
            CGContext(
                data: base, width: size.width, height: size.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 16 / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        let scale = CGFloat(size.height) / CGFloat(height)
        let x = (CGFloat(size.width) - CGFloat(width) * scale) / 2
        context.interpolationQuality = .high
        context.draw(
            image,
            in: CGRect(
                x: x, y: CGFloat(shift) * scale, width: CGFloat(width) * scale, height: CGFloat(size.height)))
        return buffer
    }

    func error(_ decoded: CVPixelBuffer, shift: Int) throws -> Double {
        try check(CVPixelBufferLockBaseAddress(decoded, .readOnly), "Read luma")
        defer { CVPixelBufferUnlockBaseAddress(decoded, .readOnly) }
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(decoded, 0)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRowOfPlane(decoded, 0)
        let scale = Double(CVPixelBufferGetHeight(decoded)) / Double(height)
        let left = (Double(CVPixelBufferGetWidth(decoded)) - Double(width) * scale) * 0.5
        return pixels.withUnsafeBytes { raw -> Double in
            let reference = raw.bindMemory(to: UInt8.self)
            var sum = 0.0
            for y in 640..<800 {
                let sy = (Double(y - shift) + 0.5) * scale - 0.5
                let dy = sy - floor(sy)
                for x in 900..<1380 {
                    let sx = left + (Double(x) + 0.5) * scale - 0.5
                    let dx = sx - floor(sx)
                    let i = Int(sy) * row + Int(sx)
                    let p = Double(base[i]) * (1 - dx) + Double(base[i + 1]) * dx
                    let q = Double(base[i + row]) * (1 - dx) + Double(base[i + row + 1]) * dx
                    sum += abs(Double(reference[y * width + x]) - (p * (1 - dy) + q * dy))
                }
            }
            return sum / Double(480 * 160)
        }
    }
}

@Test func fineTextSurvivesScrolling() throws {
    let fixture = try TextFixture()
    let native = try #require(StreamQuality.format(width: 3024, height: 1964))
    var errors: [Double] = []
    for size in [StreamQuality.uhd, native] {
        let encoder = try Encoder(quality: size, lowLatency: true)
        encoder.setTarget(120)
        let decoder = Decoder()
        var samples = [Double]()
        var times = [Double]()
        let buffers = try [0, 4, 8, 12].map { try fixture.buffer(size, shift: $0) }
        for n in 0..<18 {
            try autoreleasepool {
                let offset = n < 14 ? n % 4 : 0
                let stamp = now()
                let packet = try encoder.compress(
                    buffers[offset], id: UInt64(n + 1), stamp: stamp, force: n == 0,
                    audio: Data(count: Packet.audioBytes))
                times.append(ms(stamp))
                let result = try #require(try decoder.decode(Packet.parse(packet.framed().dropFirst(4))))
                let error = try fixture.error(result.buffer, shift: offset * 4)
                samples.append(error)
            }
        }
        let average = samples.reduce(0, +) / Double(samples.count)
        errors.append(average)
        print(
            String(
                format: "Text fixture %d x %d · mean luma error %.3f / 255 · median encode %.2f ms", size.width,
                size.height, average, times.sorted()[9]))
    }
    #expect(errors[1] < errors[0])
}

@Test func portraitWorkspaceCodecAndCoordinates() throws {
    let size = StreamQuality.phone
    #expect(StreamQuality.format(width: 1280, height: 2768) == size)
    #expect(StreamQuality.format(width: 1280, height: 2770) == nil)
    let screen = DisplayMap(bounds: CGRect(x: 2000, y: 0, width: 640, height: 1384))
    let view = Viewport(size: CGSize(width: 320, height: 692), source: size)
    let middle = try #require(view.pixel(CGPoint(x: 160, y: 346)))
    let actual = try #require(screen.point(x: Int(middle.x), y: Int(middle.y), dragging: false))
    #expect(abs(actual.x - 2320) < 2 && abs(actual.y - 692) < 2)
    let sample = try Scene(quality: size).draw(id: 1, stamp: now(), speed: 0)
    let packet = try Encoder(quality: size).compress(
        sample.buffer, id: 1, stamp: now(), force: true, audio: Tone.samples(1))
    let received = try Packet.parse(packet.framed().dropFirst(4))
    #expect(received.quality == size)
    let frame = try #require(try Decoder().decode(received))
    #expect(CVPixelBufferGetWidth(frame.buffer) == 1280 && CVPixelBufferGetHeight(frame.buffer) == 2768)
}

@Test func viewerWorkspacePresetsStayBoundedAndMatchInput() throws {
    #expect(StreamQuality.workspace(nil) == .phone)
    #expect(StreamQuality.workspace(Int.max) == .phone)
    #expect(StreamQuality.workspace(-1) == .phone)
    #expect(StreamQuality.workspaceIndex(for: .zero) == nil)
    for (index, size) in StreamQuality.workspaceFormats.enumerated() {
        let pixels = CGSize(width: size.width, height: size.height)
        #expect(StreamQuality.workspaceIndex(for: pixels) == index)
        #expect(StreamQuality.format(width: size.width, height: size.height) == size)
        let display = DisplayMap(bounds: CGRect(origin: .zero, size: pixels))
        let point = try #require(
            Viewport(size: pixels, source: size).pixel(CGPoint(x: pixels.width / 2, y: pixels.height / 2)))
        let actual = try #require(display.point(x: Int(point.x), y: Int(point.y), dragging: false))
        #expect(abs(actual.x - pixels.width / 2) < 4 && abs(actual.y - pixels.height / 2) < 4)
    }
}

@Test func phoneAndTabletPresetRoundTrips() throws {
    for size in StreamQuality.workspaceFormats {
        try autoreleasepool {
            let sample = try Scene(quality: size).draw(id: 1, stamp: now(), speed: 0)
            let packet = try Encoder(quality: size).compress(
                sample.buffer, id: 1, stamp: now(), force: true, audio: Data(count: Packet.audioBytes))
            let received = try Packet.parse(packet.framed().dropFirst(4))
            let frame = try #require(try Decoder().decode(received))
            #expect(
                CVPixelBufferGetWidth(frame.buffer) == size.width
                    && CVPixelBufferGetHeight(frame.buffer) == size.height)
        }
    }
}

@Test func nativeTextRoundTripAfterFrameRateAndBudgetChanges() throws {
    let size = try #require(StreamQuality.format(width: 3024, height: 1964))
    let fixture = try TextFixture()
    let buffers = try [0, 4].map { try fixture.buffer(size, shift: $0) }
    let decoder = Decoder()
    var output = VideoOutput()
    for rate in [60, 30, 60] {
        let encoder = try Encoder(quality: size, lowLatency: true, framesPerSecond: rate)
        #expect(encoder.framesPerSecond == rate)
        for (index, cap) in [120, 24, 40, 120].enumerated() {
            let ticket = output.reserve(cap: cap)
            encoder.setTarget(ticket.cap)
            #expect(encoder.lastTarget == cap * 1_000_000)
            let offset = index % 2
            let result = Result {
                try encoder.compress(
                    buffers[offset], id: ticket.id, stamp: now(), force: index == 0,
                    audio: Data(count: Packet.audioBytes))
            }
            let batch = try output.finish(result, id: ticket.id)
            let packet = try #require(batch.first)
            #expect(packet.id == ticket.id)
            if index == 0 { #expect(packet.key) }
            let decoded = try #require(try decoder.decode(Packet.parse(packet.framed().dropFirst(4))))
            let error = try fixture.error(decoded.buffer, shift: offset * 4)
            #expect(error.isFinite && error < 12)
        }
    }
}
