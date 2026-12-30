import AppKit

@main struct RenderBrand {
    static func icon(_ size: Int, mac: Bool, variant: Brand.Treatment = .graphite) throws -> Data {
        let alpha: CGImageAlphaInfo = mac ? .premultipliedLast : .noneSkipLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let c = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: alpha.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        if mac {
            c.translateBy(x: 100, y: 100)
            c.scaleBy(x: 824 / 1024, y: 824 / 1024)
            c.addPath(CGPath(roundedRect: bounds, cornerWidth: 261, cornerHeight: 261, transform: nil))
            c.clip()
        }
        Brand.draw(c, treatment: variant, tile: true, small: mac && size <= 64)
        let data = NSMutableData()
        guard let image = c.makeImage(),
            let writer = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
    static func main() throws {
        let artwork = URL(filePath: "Artwork/Mark.png")
        try icon(1254, mac: false).write(to: artwork, options: .atomic)
        let path = "Artwork/Horizon.iconset"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for factor in [1, 2] {
                let file = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
                try icon(size * factor, mac: true).write(to: URL(filePath: path + "/" + file))
            }
        }
        let ios = "Sources/App/Assets.xcassets/AppIcon.appiconset/"
        let variants: [(String, Brand.Treatment)] = [
            ("Horizon", .graphite), ("Midnight", .ink), ("Tinted", .tinted),
        ]
        for (file, treatment) in variants {
            try icon(1024, mac: false, variant: treatment).write(
                to: URL(filePath: ios + file + ".png"))
        }
    }
}
