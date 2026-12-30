import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

#if os(macOS)
    // The pad exists only inside the video rectangle. All window controls remain local.
    struct RemoteCanvas: View {
        let session: PrivateSession
        let surface: Surface
        let videoSize: StreamQuality
        let desktop: Bool
        let controlling: Bool
        let direct: Bool
        @Binding var zoom: Double
        @Binding var pan: CGSize
        @Binding var keyboard: Bool
        @Binding var modifiers: UInt8
        @State private var pointer = CGPoint(x: 960, y: 540)
        var body: some View {
            DesktopCanvas(
                surface: surface, label: desktop ? "Shared" : "Remote synthetic", compare: false,
                videoSize: videoSize, zoom: $zoom,
                pan: $pan
            )
            .allowsHitTesting(!controlling)
            .overlay {
                if controlling {
                    GeometryReader { geo in
                        let rect = Viewport(size: geo.size, zoom: zoom, pan: pan, source: videoSize).videoFrame
                        ZStack {
                            RemotePad(
                                session: session, videoSize: videoSize, direct: direct, keyboard: keyboard,
                                modifiers: $modifiers,
                                pointer: $pointer)
                        }.frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                    }.clipped().onDisappear { session.input(.release) }
                }
            }
        }
    }

    struct RemotePad: NSViewRepresentable {
        let session: PrivateSession
        let videoSize: StreamQuality
        let direct, keyboard: Bool
        @Binding var modifiers: UInt8
        @Binding var pointer: CGPoint
        func makeNSView(context: Context) -> MacPad { MacPad(session: session) }
        func updateNSView(_ view: MacPad, context: Context) { view.videoSize = videoSize }
    }

    final class MacPad: NSView {
        var videoSize: StreamQuality = .hd
        let session: PrivateSession
        init(session: PrivateSession) {
            self.session = session
            super.init(frame: .zero)
            setAccessibilityLabel("Remote input. Click to focus. Escape disconnects.")
        }
        required init?(coder: NSCoder) { nil }
        override var acceptsFirstResponder: Bool { true }
        override var isFlipped: Bool { true }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero, options: [.mouseMoved, .inVisibleRect, .activeInKeyWindow], owner: self))
        }
        override func resignFirstResponder() -> Bool {
            session.input(.release)
            return true
        }
        func pointer(_ event: NSEvent, _ action: PointerAction) {
            guard bounds.width > 0, bounds.height > 0 else { return }
            let p = convert(event.locationInWindow, from: nil)
            guard let pixel = Viewport(size: bounds.size, source: videoSize).pixel(p, dragging: true) else {
                return
            }
            session.input(.pointer(action, Int(pixel.x), Int(pixel.y)))
        }
        override func mouseMoved(with event: NSEvent) { pointer(event, .move) }
        override func mouseDragged(with event: NSEvent) { pointer(event, .move) }
        override func rightMouseDragged(with event: NSEvent) { pointer(event, .move) }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            pointer(event, .down)
        }
        override func mouseUp(with event: NSEvent) { pointer(event, .up) }
        override func rightMouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            pointer(event, .rightDown)
        }
        override func rightMouseUp(with event: NSEvent) { pointer(event, .rightUp) }
        override func scrollWheel(with event: NSEvent) {
            pointer(event, .move)
            let factor: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 18
            session.input(.scroll(Int(event.scrollingDeltaX * factor), Int(event.scrollingDeltaY * factor)))
        }
        private func flags(_ event: NSEvent) -> UInt8 {
            let f = event.modifierFlags
            return (f.contains(.command) ? 1 : 0) | (f.contains(.option) ? 2 : 0) | (f.contains(.control) ? 4 : 0)
                | (f.contains(.shift) ? 8 : 0)
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self, event.type == .keyDown, event.modifierFlags.contains(.command),
                event.keyCode != 12, event.keyCode != 13, event.keyCode != 53
            else { return super.performKeyEquivalent(with: event) }
            session.input(.key(event.keyCode, true, flags(event)))
            session.input(.key(event.keyCode, false, 0))
            return true
        }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {
                session.stop()
                return
            }
            session.input(.key(event.keyCode, true, flags(event)))
        }
        override func keyUp(with event: NSEvent) { session.input(.key(event.keyCode, false, flags(event))) }
    }
#else
    struct RemotePad: UIViewRepresentable {
        let session: PrivateSession
        let direct, keyboard, controlling: Bool
        let sensitivity: Double
        let edgeTravel: Bool
        let lockDrag: Bool
        @Binding var holding: Bool
        @Binding var modifiers: UInt8
        @Binding var pointer: CGPoint
        @Binding var framing: DesktopFraming
        let afterClick: () -> Void
        let afterScroll: () -> Void
        func makeUIView(context: Context) -> TouchPad { TouchPad(session: session) }
        func updateUIView(_ view: TouchPad, context: Context) {
            if view.controlling && (!controlling || view.direct != direct) { view.releaseInput() }
            if view.window == nil { view.restorePointer(pointer) }
            view.sensitivity = sensitivity
            view.edgeTravel = edgeTravel
            view.lockDrag = lockDrag
            view.onHolding = { holding = $0 }
            if view.locked && !holding { view.releaseInput() }
            view.controlling = controlling
            view.direct = direct
            view.framing = framing
            view.modifiers = modifiers
            view.clearModifiers = { modifiers = 0 }
            view.onPointer = { pointer = $0 }
            view.onFraming = { framing = $0 }
            view.afterClick = afterClick
            view.afterScroll = afterScroll
            if keyboard && controlling && !view.editor.isFirstResponder {
                view.editor.becomeFirstResponder()
            } else if (!keyboard || !controlling) && view.editor.isFirstResponder {
                view.editor.resignFirstResponder()
            }
        }
        static func dismantleUIView(_ view: TouchPad, coordinator: ()) { view.releaseInput() }
    }

    final class RemoteField: UITextField {
        var erase: (() -> Void)?
        override func deleteBackward() {
            if markedTextRange == nil && (text ?? "").isEmpty { erase?() } else { super.deleteBackward() }
        }
    }
    final class TouchPad: UIView, UITextFieldDelegate, UIGestureRecognizerDelegate {
        var controlling = false
        var framing = DesktopFraming()
        var onFraming: ((DesktopFraming) -> Void)?
        private var pinchOrigin = CGPoint.zero
        private var pinchFraming = DesktopFraming()
        var sensitivity = 1.0
        var edgeTravel = false
        private var edgeTask: Task<Void, Never>?
        func restorePointer(_ pixel: CGPoint) { point = pixel }
        private var dragging = false
        var lockDrag = false
        var onHolding: ((Bool) -> Void)?
        private(set) var locked = false
        private var pencilDown = false
        private var pinching = false
        private var lastSize = CGSize.zero
        private var viewport: Viewport { framing.viewport(in: bounds.size) }
        func releaseInput() {
            pixels = ScrollPixels()
            if controlling { session.input(.release) }
            dragging = false
            pencilDown = false
            if locked {
                locked = false
                Task { @MainActor [weak self] in self?.onHolding?(false) }
            }
            edgeTask?.cancel()
            edgeTask = nil
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if lastSize != bounds.size {
                if lastSize != .zero { releaseInput() }
                lastSize = bounds.size
            }
        }
        let session: PrivateSession
        var direct = false
        var modifiers: UInt8 = 0
        var clearModifiers: (() -> Void)?
        var afterClick: (() -> Void)?
        var afterScroll: (() -> Void)?
        private var pixels = ScrollPixels()
        private var scrolledOnce = false
        var onPointer: ((CGPoint) -> Void)?
        private var point = CGPoint(x: 960, y: 540)
        private var start = CGPoint.zero
        let editor = RemoteField()
        override var canBecomeFirstResponder: Bool { true }
        init(session: PrivateSession) {
            self.session = session
            super.init(frame: .zero)
            let zoom = UITapGestureRecognizer(target: self, action: #selector(doubleZoom))
            zoom.numberOfTapsRequired = 2
            zoom.delegate = self
            addGestureRecognizer(zoom)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.delegate = self
            let right = UITapGestureRecognizer(target: self, action: #selector(tapped))
            right.numberOfTouchesRequired = 2
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
            hold.minimumPressDuration = 0.34
            let drag = UIPanGestureRecognizer(target: self, action: #selector(moved))
            drag.maximumNumberOfTouches = 1
            let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled))
            scroll.minimumNumberOfTouches = 2
            scroll.maximumNumberOfTouches = 2
            scroll.allowedScrollTypesMask = .all
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(magnified))
            pinch.delegate = self
            tap.require(toFail: right)
            right.require(toFail: pinch)
            for gesture in [tap, right, hold, drag, scroll, pinch] {
                gesture.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer].map {
                    NSNumber(value: $0.rawValue)
                }
                addGestureRecognizer(gesture)
            }
            let pencil = UILongPressGestureRecognizer(target: self, action: #selector(pencilStroke))
            pencil.minimumPressDuration = 0
            pencil.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            addGestureRecognizer(pencil)
            let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
            addGestureRecognizer(hover)
            editor.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
            editor.alpha = 0.02
            editor.delegate = self
            editor.autocorrectionType = .no
            editor.autocapitalizationType = .none
            editor.smartQuotesType = .no
            editor.smartDashesType = .no
            editor.addTarget(self, action: #selector(committed), for: .editingChanged)
            editor.erase = { [weak self] in self?.press(51) }
            addSubview(editor)
            accessibilityLabel = "Remote trackpad"
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            if window != nil { becomeFirstResponder() } else { session.input(.release) }
        }
        func press(_ code: UInt16) {
            guard controlling else { return }
            session.input(.key(code, true, modifiers))
            session.input(.key(code, false, 0))
            clearModifiers?()
        }
        private static let letters: [UInt16] = [
            0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
        ]
        @objc func committed() {
            guard editor.markedTextRange == nil, let value = editor.text, !value.isEmpty else { return }
            editor.text = ""
            guard controlling else { return }
            if modifiers != 0, value.utf8.count == 1, let letter = value.lowercased().utf8.first,
                (97...122).contains(letter)
            {
                press(Self.letters[Int(letter - 97)])
            } else {
                var part = ""
                for c in value {
                    if part.utf16.count + String(c).utf16.count > 256 {
                        session.input(.text(part))
                        part = ""
                    }
                    part.append(c)
                }
                session.input(.text(part))
                clearModifiers?()
            }
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            press(36)
            return false
        }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard controlling else {
                super.pressesBegan(presses, with: event)
                return
            }
            for p in presses {
                guard let key = p.key else { continue }
                let f = key.modifierFlags
                let flags: UInt8 =
                    (f.contains(.command) ? 1 : 0) | (f.contains(.alternate) ? 2 : 0)
                    | (f.contains(.control) ? 4 : 0) | (f.contains(.shift) ? 8 : 0)
                let code = Int(key.keyCode.rawValue)
                let special: [Int: UInt16] = [
                    40: 36, 41: 53, 42: 51, 43: 48, 44: 49, 79: 124, 80: 123, 81: 125, 82: 126,
                    74: 115, 75: 116, 76: 117, 77: 119, 78: 121,
                    30: 18, 31: 19, 32: 20, 33: 21, 34: 23, 35: 22, 36: 26, 37: 28, 38: 25, 39: 29,
                ]
                if let k = special[code] ?? ((4...29).contains(code) ? Self.letters[code - 4] : nil) {
                    session.input(.key(k, true, flags))
                    session.input(.key(k, false, 0))
                } else if !key.characters.isEmpty && flags & 5 == 0 {
                    session.input(.text(key.characters))
                }
            }
        }
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer is UIPinchGestureRecognizer && other is UIPanGestureRecognizer
        }
        @objc private func magnified(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began:
                releaseInput()
                pinching = true
                pinchOrigin = g.location(in: self)
                pinchFraming = framing
                fallthrough
            case .changed:
                guard g.numberOfTouches >= 2 else { return }
                framing = pinchFraming
                framing.magnify(g.scale, from: pinchOrigin, to: g.location(in: self), in: bounds.size)
                onFraming?(framing)
            default:
                pinching = false
            }
        }
        private func send(_ action: PointerAction, follow: Bool = true) {
            guard controlling, !pinching else { return }
            point = framing.source.clampInput(point)
            if follow && !direct {
                let prior = framing
                framing.follow(point, in: bounds.size)
                if prior != framing { onFraming?(framing) }
            }
            onPointer?(point)
            session.input(.pointer(action, Int(point.x), Int(point.y)))
        }
        private func absolute(_ g: UIGestureRecognizer, clamp: Bool = false) -> Bool {
            guard let pixel = viewport.pixel(g.location(in: self), dragging: clamp) else { return false }
            point = pixel
            return true
        }
        @objc func hovered(_ g: UIHoverGestureRecognizer) {
            guard controlling, absolute(g) else { return }
            send(.move, follow: false)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let tap = gestureRecognizer as? UITapGestureRecognizer else { return true }
            return tap.numberOfTapsRequired == 2 ? !controlling : controlling
        }
        @objc private func doubleZoom(_ g: UITapGestureRecognizer) {
            guard !controlling, !pinching, let pixel = viewport.pixel(g.location(in: self)) else { return }
            framing =
                framing.zoom(in: bounds.size) >= 2.5 ? DesktopFraming() : DesktopFraming(.manual(3), center: pixel)
            onFraming?(framing)
        }
        // Pencil always points to the exact pixel, even in trackpad mode.
        @objc private func pencilStroke(_ g: UILongPressGestureRecognizer) {
            guard controlling, !pinching, !locked else { return }
            switch g.state {
            case .began:
                guard absolute(g) else { return }
                pencilDown = true
                send(.down, follow: false)
            case .changed where pencilDown:
                if absolute(g, clamp: true) { send(.move, follow: false) }
            default:
                if pencilDown { send(.up, follow: false) }
                pencilDown = false
            }
        }
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard controlling, !pinching, !direct || absolute(g) else { return }
            if locked {
                send(.up)
                locked = false
                onHolding?(false)
                return
            }
            let right = g.numberOfTouchesRequired == 2
            send(right ? .rightDown : .down)
            send(right ? .rightUp : .up)
            if !right { afterClick?() }
            if !editor.isFirstResponder { becomeFirstResponder() }
        }
        private func movePoint(_ delta: CGPoint) {
            // Keep fine movements precise while zoomed, with enough travel to cross the display.
            let gain = min(3.5, max(0.6, 1920 / max(1, viewport.frame.width))) * min(1.6, max(0.6, sensitivity))
            point.x += delta.x * gain
            point.y += delta.y * gain
        }
        @objc func moved(_ g: UIPanGestureRecognizer) {
            let d = g.translation(in: self)
            g.setTranslation(.zero, in: self)
            guard !pinching, g.state == .began || g.state == .changed else { return }
            if !controlling {
                framing.shift(CGSize(width: d.x, height: d.y), in: bounds.size)
                onFraming?(framing)
            } else if direct {
                if absolute(g) { send(.move) }
            } else {
                movePoint(d)
                send(.move)
            }
        }
        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard controlling, !pinching else { return }
            let p = g.location(in: self)
            if g.state == .began {
                guard !direct || absolute(g) else { return }
                start = p
                dragging = true
                if !locked { send(.down) }
                if !direct && edgeTravel {
                    edgeTask?.cancel()
                    edgeTask = Task { @MainActor [weak self] in
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .milliseconds(33))
                            guard !Task.isCancelled, let self, self.controlling, self.dragging, self.edgeTravel,
                                !self.direct, !self.pinching, self.window != nil
                            else { return }
                            let delta = DesktopFraming.edgeStep(at: self.start, in: self.bounds.size)
                            if delta != .zero {
                                self.movePoint(delta)
                                self.send(.move)
                            }
                        }
                    }
                }
            } else if dragging {
                if direct {
                    _ = absolute(g, clamp: true)
                } else {
                    movePoint(CGPoint(x: p.x - start.x, y: p.y - start.y))
                }
                start = p
                if g.state == .changed {
                    send(.move)
                } else {
                    dragging = false
                    edgeTask?.cancel()
                    if g.state == .ended && lockDrag && !direct {
                        locked = true
                        onHolding?(true)
                    } else {
                        send(.up)
                        locked = false
                        onHolding?(false)
                    }
                }
            }
        }
        @objc func scrolled(_ g: UIPanGestureRecognizer) {
            let delta = g.translation(in: self)
            g.setTranslation(.zero, in: self)
            if g.state == .began || pinching { pixels = ScrollPixels() }
            guard !pinching, g.state == .changed || g.state == .began else { return }
            if !controlling {
                framing.shift(CGSize(width: delta.x, height: delta.y), in: bounds.size)
                onFraming?(framing)
                return
            }
            guard !direct || absolute(g), let input = pixels.take(dx: delta.x, dy: delta.y) else { return }
            send(.move)
            session.input(input)
            if !scrolledOnce {
                scrolledOnce = true
                afterScroll?()
            }
        }
    }

    struct KeyStrip: View {
        let session: PrivateSession
        @Binding var flags: UInt8
        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { i in
                        Button(["⌘", "⌥", "⌃", "⇧"][i]) { flags ^= 1 << i }
                            .accessibilityLabel(["Command", "Option", "Control", "Shift"][i])
                            .frame(minWidth: 44, minHeight: 44)
                            .background(
                                flags & (1 << i) != 0 ? HorizonStyle.action.opacity(0.25) : .clear,
                                in: .rect(cornerRadius: 9))
                    }
                    ForEach(0..<6, id: \.self) { i in
                        Button(["Esc", "Tab", "←", "↑", "↓", "→"][i]) {
                            let key: UInt16 = [53, 48, 123, 126, 125, 124][i]
                            session.input(.key(key, true, flags))
                            session.input(.key(key, false, 0))
                            flags = 0
                        }.frame(minWidth: 44, minHeight: 44)
                    }
                }.font(.title3)
            }
        }
    }
#endif
