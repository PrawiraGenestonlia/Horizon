import CoreText
import CoreVideo
import Foundation

private func color(_ rgb: Int) -> CGColor {
    CGColor(
        red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
private let pixelInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue

extension CGContext {
    fileprivate func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: Int) {
        setFillColor(color(rgb))
        fill(CGRect(x: x, y: y, width: w, height: h))
    }
    fileprivate func label(_ text: String, _ x: Int, _ y: Int, _ size: CGFloat, _ rgb: Int) {
        let font = CTFontCreateWithName("Menlo" as CFString, size, nil)
        let string = NSAttributedString(
            string: text,
            attributes: [
                .init(kCTFontAttributeName as String): font,
                .init(kCTForegroundColorAttributeName as String): color(rgb),
            ])
        textPosition = CGPoint(x: x, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(string), self)
    }
}

final class Scene {
    private let pool: CVPixelBufferPool
    private let tile: CGImage
    private var scroll = 0
    private let background = 0x111823, ink = 0xe3edf7, mint = 0x74e9ca, blue = 0x80bcff
    init() throws {
        var p: CVPixelBufferPool?
        let attrs: [CFString: Any] = [
            kCVPixelBufferWidthKey: 1920, kCVPixelBufferHeightKey: 1080,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        ]
        try check(CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p), "Source pool")
        pool = p!
        guard
            let c = CGContext(
                data: nil, width: 1256, height: 1440, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: pixelInfo)
        else {
            throw Failure.invalid("Missing canvas")
        }
        c.box(0, 0, 1256, 1440, background)
        c.box(84, 0, 1, 1440, 0x303e52)
        for i in 0..<60 {
            let n = i / 10
            let rows: [(String, Int)] = [
                ("// Channel 0\(n + 1)   ·   measured in samples", 0x92a7b9),
                ("struct Wave\(n): Sendable {", 0xf596d9),
                ("    let frequency = \(220*(n+1)).0", blue),
                ("    let amplitude = 0.\(9-n)", blue),
                ("", ink),
                ("    func value(at time: Double) -> Double {", mint),
                ("        let phase = time * frequency * 2.0 * Double.pi", ink),
                ("        return amplitude * sin(phase)", 0xffc27d),
                ("    }", ink), ("}", ink),
            ]
            let y = 1421 - i * 24
            c.label(String(format: "%3d", i + 1), 24, y, 15, 0x93a3bf)
            let row = rows[i % 10]
            c.label(row.0, 110, y, 18, row.1)
            c.label(row.0, 790, y, 12, row.1)
        }
        tile = c.makeImage()!
    }

    func draw(id: UInt64, stamp: UInt64, speed: Int, pointer: CGPoint? = nil) throws -> Frame {
        var output: CVPixelBuffer?
        try check(
            CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
                nil, pool,
                [kCVPixelBufferPoolAllocationThresholdKey: 6] as CFDictionary, &output), "Source buffer")
        let image = output!
        try check(CVPixelBufferLockBaseAddress(image, []), "Pixel lock")
        defer { CVPixelBufferUnlockBaseAddress(image, []) }
        guard
            let c = CGContext(
                data: CVPixelBufferGetBaseAddress(image), width: 1920, height: 1080,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(image),
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: pixelInfo)
        else { throw Failure.invalid("Missing surface") }
        c.box(0, 0, 1920, 1080, background)
        scroll = (scroll + speed) % 1440
        for origin in [scroll - 420, scroll - 1860] {
            c.draw(tile, in: CGRect(x: 0, y: origin, width: 1256, height: 1440))
        }
        c.box(0, 1020, 1920, 60, 0x202c3c)
        c.box(0, 0, 1920, 48, 0x213349)
        c.box(1256, 48, 1, 972, 0x38465a)
        c.label("HORIZON    /    Wave.swift", 32, 1043, 20, ink)
        c.label("18 pt", 110, 17, 16, mint)
        c.label("12 pt", 790, 17, 16, mint)
        c.label("1920 × 1080     60 Hz", 1620, 17, 17, ink)
        c.label("SIGNAL    /    440 Hz", 1312, 1043, 20, ink)
        c.label("FRAME", 1312, 930, 18, blue)
        c.label(String(format: "%08llu", id), 1306, 825, 92, ink)
        for i in 0..<12 { c.box(1312 + i * 46, 488, 1, 250, 0x304158) }
        for i in 0..<6 { c.box(1312, 488 + i * 50, 552, 1, 0x304158) }
        for x in 0..<276 {
            let y = sin(Double(x) * 0.064 - Double(id) * 0.08) * 105
            c.box(1312 + x * 2, 610 + Int(y), 2, 6, mint)
        }
        c.label("EDGE DETAIL    /    1 – 6 px", 1312, 400, 18, blue)
        for w in 1...6 {
            for i in stride(from: 0, to: 82, by: 2 * w) {
                c.box(1312 + (w - 1) * 94 + i, 230, w, 130, ink)
            }
        }
        c.box(1312, 116, 552, 2, blue)
        c.box(1312 + Int(id * 5 % 520), 101, 32, 32, 0xffb76e)
        if let pointer {
            let x = Int(pointer.x)
            let y = 1079 - Int(pointer.y)
            c.box(x - 17, y - 2, 35, 5, 0xffad39)
            c.box(x - 2, y - 17, 5, 35, 0xffad39)
        }
        return Frame(buffer: image, id: id, stamp: stamp)
    }
}

enum Tone {
    static func samples(_ id: UInt64) -> Data {
        let gain = 0.16 + 0.11 * sin(Double(id) / 12)
        let samples = (0..<800).map { i in
            Int16(32767 * gain * sin(Double(i + Int(id % 3) * 800) * (2 * .pi * 440 / 48000))).littleEndian
        }
        return samples.withUnsafeBytes { Data($0) }
    }

    static func rms(_ data: Data) -> Double {
        let sum = data.withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).reduce(0.0) { total, sample in
                let x = Double(Int16(littleEndian: sample)) / 32768
                return total + x * x
            }
        }
        return sqrt(sum / 800)
    }
}
