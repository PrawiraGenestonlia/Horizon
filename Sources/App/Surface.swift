import CoreImage
import Metal
import SwiftUI
import os

#if SWIFT_PACKAGE
    import HorizonKit
#endif

// Layer geometry is owned by the main actor. One worker per surface submits
// immutable buffers, with at most two drawables outstanding.
final class Surface: @unchecked Sendable {
    let layer = CAMetalLayer()
    private let requested = OSAllocatedUnfairLock(initialState: CGSize(width: 1920, height: 1080))
    private let queue: MTLCommandQueue
    private let context: CIContext
    private let available = DispatchSemaphore(value: 2)
    struct Metrics {
        var count = 0, depth = 0, peak = 0
        var ages: [Double] = [], intervals: [Double] = []
        var last = 0.0
        var report: String {
            var lines = ["presented \(count) drawablePeak \(peak)"]
            for (name, values) in [("sourceToPresented", ages), ("interval", intervals)] where !values.isEmpty {
                let a = values.sorted()
                lines.append(
                    String(
                        format: "%@ n=%d p50=%.3f p95=%.3f ms", name, a.count, a[a.count / 2],
                        a[Int(Double(a.count) * 0.95)]))
            }
            return lines.joined(separator: "\n")
        }
    }
    let metrics = OSAllocatedUnfairLock(initialState: Metrics())
    let visible = OSAllocatedUnfairLock(initialState: false)
    @MainActor init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            return nil
        }
        self.queue = queue
        context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        layer.device = device
        layer.framebufferOnly = false
        layer.pixelFormat = .bgra8Unorm
        layer.maximumDrawableCount = 2
        layer.drawableSize = CGSize(width: 1920, height: 1080)
        layer.contentsGravity = .resizeAspect
    }
    func show(_ frame: Frame) -> Bool {
        guard visible.withLock({ $0 }), available.wait(timeout: .now()) == .success else { return false }
        let size = CGSize(width: CVPixelBufferGetWidth(frame.buffer), height: CVPixelBufferGetHeight(frame.buffer))
        if requested.withLock({ value in
            guard value != size else { return false }
            value = size
            return true
        }) {
            Task { @MainActor [weak self] in self?.layer.drawableSize = size }
        }
        guard let command = queue.makeCommandBuffer(), let drawable = layer.nextDrawable(),
            drawable.texture.width == Int(size.width), drawable.texture.height == Int(size.height)
        else {
            available.signal()
            return false
        }
        let image = CIImage(cvPixelBuffer: frame.buffer)
        context.render(
            image, to: drawable.texture, commandBuffer: command, bounds: image.extent,
            colorSpace: CGColorSpaceCreateDeviceRGB())
        metrics.withLock {
            $0.depth += 1
            $0.peak = max($0.peak, $0.depth)
        }
        // A skipped presentation may never call the presentation handler.
        // Recycle submission slots at GPU completion even when the view is hidden.
        command.addCompletedHandler { [metrics, available] _ in
            metrics.withLock { $0.depth -= 1 }
            available.signal()
        }
        #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { [metrics, stamp = frame.stamp] result in
                let time = result.presentedTime
                metrics.withLock {
                    guard stamp != 0, time > 0 else { return }
                    if $0.last > 0 { $0.intervals.append((time - $0.last) * 1000) }
                    $0.last = time
                    $0.count += 1
                    $0.ages.append((time - Double(stamp) / 1e9) * 1000)
                    if $0.ages.count > 7200 {
                        $0.ages.removeFirst(3600)
                        $0.intervals.removeFirst(3600)
                    }
                }
            }
        #endif
        command.present(drawable)
        command.commit()
        return true
    }
}
#if os(macOS)
    final class ViewportView: NSView {
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let metal = layer?.sublayers?.first as? CAMetalLayer {
                metal.frame = bounds
            }
            CATransaction.commit()
        }
    }
    struct CanvasView: NSViewRepresentable {
        let surface: Surface
        func makeNSView(context: Context) -> NSView {
            let view = ViewportView()
            view.wantsLayer = true
            view.layer?.addSublayer(surface.layer)
            view.needsLayout = true
            surface.visible.withLock { $0 = true }
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {

        }
    }
#else
    final class ViewportView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let metal = layer.sublayers?.first as? CAMetalLayer {
                metal.frame = bounds
            }
            CATransaction.commit()
        }
    }
    struct CanvasView: UIViewRepresentable {
        let surface: Surface
        func makeUIView(context: Context) -> UIView {
            let view = ViewportView()
            view.layer.addSublayer(surface.layer)
            surface.visible.withLock { $0 = true }
            return view
        }
        func updateUIView(_ view: UIView, context: Context) {}
    }
#endif
