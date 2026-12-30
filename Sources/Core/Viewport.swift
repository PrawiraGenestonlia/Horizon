import CoreGraphics
import Foundation

// The input protocol uses a fixed 1920 x 1080 coordinate system. A native
// stream occupies only the centered rectangle matching the display aspect.
enum DesktopCoordinates {
    // Use the same letterbox as DisplayMap. Never send a global origin or
    // any information about a window on an unshared display.
    static func window(_ frame: CGRect, on display: CGRect) -> CGRect? {
        guard [frame, display].allSatisfy({
            $0.origin.x.isFinite && $0.origin.y.isFinite && $0.size.width.isFinite
                && $0.size.height.isFinite && $0.size.width > 0 && $0.size.height > 0
        }), display.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        let clipped = frame.intersection(display)
        let area = content(width: display.width, height: display.height)
        let scale = area.width / display.width
        let region = CGRect(
            x: area.minX + (clipped.minX - display.minX) * scale,
            y: area.minY + (clipped.minY - display.minY) * scale,
            width: clipped.width * scale, height: clipped.height * scale
        ).intersection(area)
        return validWindow(region) ? region : nil
    }

    static func validWindow(_ region: CGRect) -> Bool {
        region.size.width >= 1 && region.size.height >= 1 && region.minX >= 0
            && region.minY >= 0 && region.maxX <= 1920 && region.maxY <= 1080
    }

    static func content(width: CGFloat, height: CGFloat) -> CGRect {
        // Keep the full axis exact. Inverting a scale around the center can
        // turn a tap on the very first row into a tiny negative coordinate.
        if width * 1080 <= height * 1920 {
            let w = width * 1080 / height
            return CGRect(x: (1920 - w) / 2, y: 0, width: w, height: 1080)
        }
        let h = height * 1920 / width
        return CGRect(x: 0, y: (1080 - h) / 2, width: 1920, height: h)
    }
}

extension StreamQuality {
    fileprivate var inputRect: CGRect {
        DesktopCoordinates.content(width: CGFloat(width), height: CGFloat(height))
    }
    public func clampInput(_ point: CGPoint) -> CGPoint {
        // Touch coordinates become integers on the wire. Round the first
        // reachable pixel inwards so edge taps stay within the display.
        let input = inputRect
        return CGPoint(
            x: min(ceil(input.maxX) - 1, max(ceil(input.minX), point.x)),
            y: min(ceil(input.maxY) - 1, max(ceil(input.minY), point.y)))
    }
}

public struct Viewport: Sendable {
    public let frame: CGRect
    public let bounds: CGRect
    public let videoFrame: CGRect
    private let source: StreamQuality
    public init(
        size: CGSize, zoom: CGFloat = 1, pan: CGSize = .zero, pixelScale: CGFloat? = nil,
        source: StreamQuality = .hd
    ) {
        bounds = CGRect(origin: .zero, size: size)
        let content = source.inputRect
        self.source = source
        let scale =
            min(size.width / content.width, size.height / content.height)
            * (pixelScale == nil ? max(1, zoom) : zoom)
        func origin(_ extent: CGFloat, _ length: CGFloat, _ offset: CGFloat) -> CGFloat {
            let center = (extent - length) / 2
            let result = center >= 0 ? center : min(0, max(2 * center, center + offset))
            if let pixelScale, pixelScale.isFinite, pixelScale > 0 {
                return (result * pixelScale).rounded() / pixelScale
            }
            return abs(result) < 0.000001 ? 0 : result
        }
        let w = content.width * scale
        let h = content.height * scale
        let image = CGRect(
            x: origin(size.width, w, pan.width), y: origin(size.height, h, pan.height), width: w, height: h)
        videoFrame = image
        frame = CGRect(
            x: image.minX - content.minX * scale, y: image.minY - content.minY * scale,
            width: 1920 * scale, height: 1080 * scale)
    }

    public func pixel(_ point: CGPoint, dragging: Bool = false) -> CGPoint? {
        guard frame.width > 0, dragging || (bounds.contains(point) && videoFrame.contains(point)) else {
            return nil
        }
        return source.clampInput(
            CGPoint(
                x: (point.x - frame.minX) * 1920 / frame.width,
                y: (point.y - frame.minY) * 1080 / frame.height))
    }
}

// Keep the centre in desktop coordinates across rotation and keyboard changes.
// All transforms affect the viewer only. The host resolution never changes.
public struct DesktopFraming: Equatable, Sendable {
    /// Frame a window on the viewer. The Mac's window layout, capture
    /// boundary, pointer and permissions stay unchanged.
    public func focused(on region: CGRect, in size: CGSize) -> Self? {
        guard DesktopCoordinates.validWindow(region), size.width.isFinite, size.height.isFinite,
            size.width > 0, size.height > 0 else { return nil }
        let area = source.inputRect
        let frame = area.intersection(region)
        guard !frame.isNull, !frame.isEmpty else { return nil }
        let fitted = min(size.width / area.width, size.height / area.height)
        let target = min(size.width / frame.width, size.height / frame.height)
        var result = self
        result.mode = .manual(min(8, max(1, target / fitted * 0.96)))
        result.center = CGPoint(x: frame.midX, y: frame.midY)
        return result
    }

    public enum Mode: Equatable, Sendable {
        case fit, fill
        case manual(CGFloat)
        case actualPixels(width: Int, scale: CGFloat, height: Int? = nil)
    }
    public var source: StreamQuality = .hd
    public var mode: Mode
    public var center: CGPoint
    public init(_ mode: Mode = .fit, center: CGPoint = CGPoint(x: 960, y: 540)) {
        if case .actualPixels(let width, _, let height?) = mode {
            source = StreamQuality.format(width: width, height: height) ?? .hd
        }
        self.mode = mode
        self.center = center
    }

    public static func edgeStep(at point: CGPoint, in size: CGSize) -> CGPoint {
        guard size.width >= 60, size.height >= 60, point.x.isFinite, point.y.isFinite else { return .zero }
        func step(_ position: CGFloat, _ length: CGFloat) -> CGFloat {
            if position < 24 { return -min(12, (24 - position) / 2) }
            return min(12, max(0, (position - length + 24) / 2))
        }
        return CGPoint(x: step(point.x, size.width), y: step(point.y, size.height))
    }

    public func zoom(in size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let sx = size.width / source.inputRect.width
        let sy = size.height / source.inputRect.height
        switch mode {
        case .fit: return 1
        case .actualPixels(let width, let scale, let height):
            guard scale.isFinite, scale > 0, width > 0 else { return 1 }
            let factor = max(CGFloat(width) / 1920, CGFloat(height ?? 0) / 1080)
            return factor / (scale * min(sx, sy))
        case .fill: return max(sx, sy) / min(sx, sy)
        case .manual(let value): return min(8, max(1, value))
        }
    }

    private var pixelScale: CGFloat? {
        if case .actualPixels(_, let scale, _) = mode { return scale }
        return nil
    }

    public func viewport(in size: CGSize) -> Viewport {
        let factor = zoom(in: size)
        let scale = min(size.width / source.inputRect.width, size.height / source.inputRect.height) * factor
        return Viewport(
            size: size, zoom: factor,
            pan: CGSize(width: (960 - center.x) * scale, height: (540 - center.y) * scale), pixelScale: pixelScale,
            source: source)
    }

    /// The overview uses unit coordinates within the video, excluding letterboxing.
    public func visibleRegion(in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let v = viewport(in: size)
        let frame = v.videoFrame
        let visible = frame.intersection(v.bounds)
        guard !visible.isNull, frame.width > 0, frame.height > 0 else { return .zero }
        return CGRect(
            x: (visible.minX - frame.minX) / frame.width,
            y: (visible.minY - frame.minY) / frame.height,
            width: visible.width / frame.width, height: visible.height / frame.height)
    }

    public mutating func moveOverview(to unit: CGPoint) {
        guard unit.x.isFinite, unit.y.isFinite else { return }
        let area = source.inputRect
        center = source.clampInput(
            CGPoint(x: area.minX + unit.x * area.width, y: area.minY + unit.y * area.height))
    }

    public mutating func shift(_ delta: CGSize, in size: CGSize) {
        let current = viewport(in: size)
        guard current.frame.width > 0, current.frame.height > 0 else { return }
        let pan = CGSize(
            width: current.frame.midX - size.width / 2 + delta.width,
            height: current.frame.midY - size.height / 2 + delta.height)
        let moved = Viewport(size: size, zoom: zoom(in: size), pan: pan, pixelScale: pixelScale, source: source)
        if let pixel = moved.pixel(CGPoint(x: size.width / 2, y: size.height / 2)) { center = pixel }
    }

    public mutating func magnify(_ amount: CGFloat, from anchor: CGPoint, to location: CGPoint, in size: CGSize) {
        let old = viewport(in: size)
        guard amount.isFinite, amount > 0, let pixel = old.pixel(anchor, dragging: true) else { return }
        let next = min(8, max(1, zoom(in: size) * amount))
        if next <= 1.001 {
            mode = .fit
            center = CGPoint(x: 960, y: 540)
            return
        }
        mode = .manual(next)
        let scale = min(size.width / source.inputRect.width, size.height / source.inputRect.height) * next
        center = CGPoint(
            x: pixel.x - (location.x - size.width / 2) / scale,
            y: pixel.y - (location.y - size.height / 2) / scale)
        shift(.zero, in: size)
    }

    public mutating func follow(_ pixel: CGPoint, in size: CGSize, margin: CGFloat = 48) {
        let rect = viewport(in: size).frame
        guard rect.width > 0, rect.height > 0 else { return }
        func offset(_ coordinate: CGFloat, _ limit: CGFloat) -> CGFloat {
            let inset = min(margin, limit / 4)
            return min(limit - inset, max(inset, coordinate)) - coordinate
        }
        let x = rect.minX + pixel.x * rect.width / 1920
        let y = rect.minY + pixel.y * rect.height / 1080
        let dx = offset(x, size.width)
        let dy = offset(y, size.height)
        if dx != 0 || dy != 0 { shift(CGSize(width: dx, height: dy), in: size) }
    }
}
