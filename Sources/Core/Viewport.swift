import CoreGraphics
import Foundation

public struct Viewport: Sendable {
    public let frame: CGRect
    public let bounds: CGRect
    public init(size: CGSize, zoom: CGFloat = 1, pan: CGSize = .zero) {
        bounds = CGRect(origin: .zero, size: size)
        let scale = min(size.width / 1920, size.height / 1080) * max(1, zoom)
        func origin(_ extent: CGFloat, _ length: CGFloat, _ offset: CGFloat) -> CGFloat {
            let center = (extent - length) / 2
            let result = center >= 0 ? center : min(0, max(2 * center, center + offset))
            return abs(result) < 0.000001 ? 0 : result
        }
        frame = CGRect(
            x: origin(size.width, 1920 * scale, pan.width),
            y: origin(size.height, 1080 * scale, pan.height), width: 1920 * scale, height: 1080 * scale)
    }
    public func pixel(_ point: CGPoint, dragging: Bool = false) -> CGPoint? {
        guard frame.width > 0, dragging || (bounds.contains(point) && frame.contains(point)) else { return nil }
        return CGPoint(
            x: min(1919, max(0, (point.x - frame.minX) * 1920 / frame.width)),
            y: min(1079, max(0, (point.y - frame.minY) * 1080 / frame.height)))
    }
}

// Keep the centre in desktop coordinates across rotation and keyboard changes.
// All transforms affect the viewer only. The host resolution never changes.
public struct DesktopFraming: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case fit, fill
        case manual(CGFloat)
    }
    public var mode: Mode
    public var center: CGPoint
    public init(_ mode: Mode = .fit, center: CGPoint = CGPoint(x: 960, y: 540)) {
        self.mode = mode
        self.center = center
    }

    public func zoom(in size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let sx = size.width / 1920
        let sy = size.height / 1080
        switch mode {
        case .fit: return 1
        case .fill: return max(sx, sy) / min(sx, sy)
        case .manual(let value): return min(8, max(1, value))
        }
    }

    public func viewport(in size: CGSize) -> Viewport {
        let factor = zoom(in: size)
        let scale = min(size.width / 1920, size.height / 1080) * factor
        return Viewport(
            size: size, zoom: factor,
            pan: CGSize(width: (960 - center.x) * scale, height: (540 - center.y) * scale))
    }

    public mutating func shift(_ delta: CGSize, in size: CGSize) {
        let current = viewport(in: size)
        guard current.frame.width > 0, current.frame.height > 0 else { return }
        let pan = CGSize(
            width: current.frame.midX - size.width / 2 + delta.width,
            height: current.frame.midY - size.height / 2 + delta.height)
        let moved = Viewport(size: size, zoom: zoom(in: size), pan: pan)
        if let pixel = moved.pixel(CGPoint(x: size.width / 2, y: size.height / 2)) { center = pixel }
    }

    public mutating func magnify(_ amount: CGFloat, from anchor: CGPoint, to location: CGPoint, in size: CGSize) {
        let old = viewport(in: size)
        guard amount.isFinite, amount > 0, let pixel = old.pixel(anchor, dragging: true) else { return }
        let next = min(8, max(1, zoom(in: size) * amount))
        if next <= 1.001 {
            self = Self()
            return
        }
        mode = .manual(next)
        let scale = min(size.width / 1920, size.height / 1080) * next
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
