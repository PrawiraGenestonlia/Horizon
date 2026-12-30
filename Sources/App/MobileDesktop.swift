#if os(iOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    // Ephemeral viewing geometry survives an authenticated transport change.
    // No image, audio, held key, grant or touch event is carried forward.
    @MainActor @Observable final class ViewerMemory {
        var peer: String?
        var frame = DesktopFraming()
        var pointer = CGPoint(x: 960, y: 540)
        var hidden = false
        func clear() {
            peer = nil
            frame = DesktopFraming()
            hidden = false
            pointer = CGPoint(x: 960, y: 540)
        }
    }

    // The video and touch surface always have the same bounds, regardless of chrome.
    struct MobileDesktop: View {
        let deviceTag: String?
        @Environment(ViewerMemory.self) private var memory
        let session: PrivateSession
        let picture: DesktopPicture
        let videoSize: StreamQuality
        @AppStorage("automaticPictureInPicture") private var automaticPicture = true
        let audio: SessionAudio
        let desktop, control: Bool
        let autoStandby: Bool
        let leaveInStandby: () -> Void
        let disconnect: () -> Void
        @State private var layout = DesktopFraming(UIDevice.current.userInterfaceIdiom == .phone ? .fill : .fit)
        // Preserve the chosen view and center across stream size changes.
        // Resolve geometry from the current frame even when restoring a saved zoom.
        private var framing: DesktopFraming {
            get {
                var current = layout
                current.source = videoSize
                if case .actualPixels = current.mode { current.mode = pixelMode }
                return current
            }
            nonmutating set { layout = newValue }
        }
        @State private var pointer = CGPoint(x: 960, y: 540)
        @State private var keyboard = false
        @State private var flags: UInt8 = 0
        @State private var exploring = false
        @State private var confirmEnd = false
        @State private var overviewVisible = false
        @State private var direct = false
        @State private var hidden = false
        @State private var showHelp = false
        @State private var shortcuts = false
        @State private var compose = false
        @State private var customize = false
        @State private var actions = false
        @State private var startWithMenu = false
        @State private var health = false
        @State private var transferring = false
        @State private var focusCheck: Task<Void, Never>?
        @State private var viewingSize = CGSize.zero
        @State private var noWindow = false
        private func fitFrontWindow() {
            endInput()
            guard desktop, canInput, session.hasMacActions else { return }
            let previous = framing
            focusCheck = Task { @MainActor in
                let reply = await session.macActions(.focus)
                guard !Task.isCancelled, canInput, session.hasMacActions, !holding, !hidden,
                    framing == previous else { return }
                guard reply?.result == .ready, let region = reply?.focusedWindow,
                    let view = previous.focused(on: region, in: viewingSize)
                else {
                    noWindow = true
                    return
                }
                previousZoom = nil
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { framing = view }
            }
        }
        @AppStorage("showMacTextKeyboard") private var autoKeyboard = true
        private func checkFocus() {
            focusCheck?.cancel()
            guard autoKeyboard, !keyboard, canInput, !hidden, session.hasMacWindowActions else { return }
            focusCheck = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, canInput, !keyboard, !hidden, !holding,
                    let info = await session.macActions(.focus), info.editable == true,
                    !Task.isCancelled, canInput, !hidden, !holding, autoKeyboard, session.hasMacWindowActions
                else { return }
                audio.mute()
                shortcuts = false
                keyboard = true
            }
        }

        private func openActions() {
            endInput()
            audio.mute()
            startWithMenu = false
            actions = true
        }
        @AppStorage("shortcut.one") private var firstKey = 8
        @AppStorage("shortcut.two") private var secondKey = 9
        @AppStorage("shortcut.three") private var thirdKey = 6
        @State private var details = false
        @State private var quickTools = true
        @State private var restored = false
        @AppStorage("twoFingerScrollLearned") private var guideSeen = false
        @State private var appKeys = false
        @AppStorage("pointerSpeed") private var sensitivity = 1.0
        @AppStorage("pointerHalo") private var halo = false
        @AppStorage("edgeTravel") private var edgeTravel = false
        @AppStorage("dragLock") private var dragLock = false
        @State private var holding = false
        @State private var previousZoom: DesktopFraming?
        @Environment(\.dynamicTypeSize) private var dynamic
        @Environment(\.displayScale) private var displayScale
        private var pixelMode: DesktopFraming.Mode {
            .actualPixels(width: videoSize.width, scale: displayScale, height: videoSize.height)
        }
        @ViewBuilder private var guideTip: some View {
            if desktop && canInput && !guideSeen && !keyboard && !hidden && !shortcuts {
                HStack(spacing: 4) {
                    Button("Scroll with two fingers", systemImage: "hand.draw") {
                        endInput()
                        guideSeen = true
                        showHelp = true
                    }.padding(.leading, 12).frame(minHeight: 44)
                        .accessibilityHint("Open the gesture guide and practice without sending clicks.")
                    icon("Dismiss gesture hint", "xmark") { guideSeen = true }
                }.font(.callout.weight(.medium)).horizonGlass()
            }
        }
        @State private var dragOffset = CGSize.zero
        private func save(_ preference: String, _ value: Bool) {
            if restored, let deviceTag { UserDefaults.standard.set(value, forKey: preference + "." + deviceTag) }
        }
        private func restoreLayout() {
            guard !restored, let deviceTag else { return }
            func saved(_ key: String) -> Bool? {
                UserDefaults.standard.object(forKey: key + "." + deviceTag) as? Bool
            }
            direct = saved("direct") ?? false
            leading = saved("leading") ?? false
            top = saved("top") ?? false
            quickTools = saved("tools") ?? true
            if memory.peer == deviceTag {
                framing = memory.frame
                pointer = memory.pointer
                hidden = memory.hidden
            } else if saved("pixels") == true {
                framing = DesktopFraming(pixelMode)
            } else if let fit = saved("fit") {
                framing = DesktopFraming(fit ? .fit : .fill)
            }
            if videoSize.width < videoSize.height || session.workspaceAvailable { framing = DesktopFraming(.fit) }
            restored = true
        }
        private func shortcut(_ code: UInt16) {
            guard canInput, session.phase == .active, session.controlEnabled else { return }
            let command: UInt8 = code == 53 ? 0 : 1
            holding = false
            session.input(.release)
            session.input(.key(code, true, command))
            session.input(.key(code, false, 0))
            flags = 0
            shortcuts = false
        }
        private func rightClick() {
            guard canInput, session.controlEnabled else { return }
            let point = videoSize.clampInput(pointer)
            let x = Int(point.x)
            let y = Int(point.y)
            holding = false
            session.input(.release)
            session.input(.pointer(.rightDown, x, y))
            session.input(.pointer(.rightUp, x, y))
            shortcuts = false
        }
        private var palette: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array([firstKey, secondKey, thirdKey, 49, 48, 53].enumerated()), id: \.offset) {
                        _, code in
                        if let name = PhoneDesktopPreferences.choices[code] {
                            Button(name) { shortcut(UInt16(code)) }.padding(.horizontal, 9).frame(minHeight: 44)
                        }
                    }
                    Button("Edit") { customize = true }.padding(.horizontal, 9).frame(minHeight: 44)
                    Button("Right Click", action: rightClick).padding(.horizontal, 9).frame(minHeight: 44)
                }.font(.callout.weight(.semibold)).padding(.horizontal, 6)
            }.frame(maxWidth: 510).horizonGlass().padding(.horizontal, 10)
        }
        @State private var leading = false
        @State private var top = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.scenePhase) private var phase

        private var canInput: Bool {
            control && !transferring && !actions && !health && !compose && !customize && !exploring && !details
                && !showHelp
                && !confirmEnd
                && phase == .active && !picture.floating
                && !picture.starting
        }
        private var zoomLabel: String {
            switch framing.mode {
            case .fit: "Fit"
            case .fill: "Fill"
            case .actualPixels: "Pixels"
            case .manual: "Zoom"
            }
        }

        private func select(_ mode: DesktopFraming.Mode) {
            endInput()
            previousZoom = nil
            framing = DesktopFraming(mode, center: canInput ? pointer : framing.center)
        }

        @ViewBuilder private func overview(in size: CGSize) -> some View {
            let visible = framing.visibleRegion(in: size)
            if (exploring || (!control && overviewVisible)) && desktop && !keyboard && !hidden
                && (visible.width < 0.999 || visible.height < 0.999) && size.height > 320
            {
                DesktopOverview(region: visible, aspect: CGFloat(videoSize.width) / CGFloat(videoSize.height)) {
                    unit in
                    guard !canInput else { return }
                    framing.moveOverview(to: unit)
                }.padding(.trailing, 16).padding(.bottom, 85)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity)
            }
        }
        private var fitted: Bool { framing.mode == .fit }
        private var alignment: Alignment {
            if top { return leading ? .topLeading : .topTrailing }
            return leading ? .bottomLeading : .bottomTrailing
        }
        private var mode: String {
            if !desktop { return "Private demo" }
            if !control { return "View only" }
            if exploring { return "Pan mode" }
            return direct ? "Direct touch" : "Trackpad"
        }

        private func endInput() {
            focusCheck?.cancel()
            appKeys = false
            keyboard = false
            shortcuts = false
            flags = 0
            holding = false
            session.input(.release)
        }
        private func toggleTools() {
            if !hidden {
                endInput()
                audio.mute()
            }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { hidden.toggle() }
        }

        private func video(in size: CGSize) -> some View {
            let viewport = framing.viewport(in: size)
            let rect = viewport.frame
            let video = viewport.videoFrame
            return ZStack(alignment: .topLeading) {
                LiveDesktopView(picture: picture, audio: audio, automatic: automaticPicture)
                    .frame(width: video.width, height: video.height)
                    .position(x: video.midX, y: video.midY)
                    .accessibilityLabel(desktop ? "Shared Mac desktop" : "Private demo")
                if canInput && !direct && halo && desktop {
                    Circle().stroke(HorizonStyle.pointer, lineWidth: 2).frame(width: 38, height: 38)
                        .shadow(color: .black.opacity(0.7), radius: 2)
                        .position(
                            x: rect.minX + pointer.x * rect.width / 1920,
                            y: rect.minY + pointer.y * rect.height / 1080
                        )
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if canInput && !direct && !desktop {
                    Image(systemName: "location.north.fill").font(.title3).foregroundStyle(.white)
                        .shadow(color: .black, radius: 2).rotationEffect(.degrees(-24))
                        .position(
                            x: rect.minX + pointer.x * rect.width / 1920,
                            y: rect.minY + pointer.y * rect.height / 1080
                        )
                        .allowsHitTesting(false)
                }
                RemotePad(
                    session: session, direct: direct, keyboard: keyboard, controlling: canInput,
                    sensitivity: sensitivity, edgeTravel: edgeTravel, lockDrag: dragLock, holding: $holding,
                    modifiers: $flags, pointer: $pointer,
                    framing: Binding(get: { framing }, set: { framing = $0 }), afterClick: checkFocus,
                    afterScroll: { if desktop { guideSeen = true } }
                )
                .allowsHitTesting(phase == .active && !picture.floating && !picture.starting)
                .frame(width: size.width, height: size.height)
                overview(in: size)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped().background(.black)
            .onChange(of: size) { _, newSize in
                holding = false
                session.input(.release)
                if canInput && !direct { framing.follow(pointer, in: newSize) }
            }
        }

        private func icon(_ name: String, _ symbol: String, active: Bool = false, action: @escaping () -> Void)
            -> some View
        {
            Button(action: action) {
                Image(systemName: symbol).frame(width: 44, height: 44)
                    .background(active ? HorizonStyle.action.opacity(0.4) : .clear, in: Circle()).contentShape(
                        Rectangle())
            }.accessibilityLabel(name)
                .accessibilityAddTraits(active ? .isSelected : [])
        }

        private var options: some View {
            Menu {
                Section(mode) {
                    if control {
                        Toggle(
                            "Direct Touch",
                            isOn: Binding(
                                get: { direct },
                                set: { value in
                                    endInput()
                                    exploring = false
                                    direct = value
                                }))
                    }
                    if canInput {
                        if session.hasMacActions {
                            if session.hasMacHealth {
                                Button("Mac Health", systemImage: "waveform.path.ecg") {
                                    endInput()
                                    audio.mute()
                                    health = true
                                }
                            }
                            Button("Mac Actions", systemImage: "square.grid.2x2", action: openActions)
                        }
                        if session.canShareFiles {
                            Button("Transfer a File", systemImage: "arrow.up.arrow.down") {
                                endInput()
                                audio.mute()
                                transferring = true
                            }
                        }
                        Button("Send & Copy Text", systemImage: "text.bubble") {
                            endInput()
                            compose = true
                        }
                        if session.workspaceAvailable {
                            Menu("Phone Workspace", systemImage: "iphone") {
                                Button("Bring Front Window Here", systemImage: "macwindow") {
                                    session.requestWorkspace(.moveFrontWindow)
                                }
                                Button("Dim Other Screens", systemImage: "sun.min") {
                                    session.requestWorkspace(.dim)
                                }
                                Button("Show Other Screens", systemImage: "sun.max") {
                                    session.requestWorkspace(.reveal)
                                }
                            }
                        }
                        Button("Shortcuts", systemImage: "command") { shortcuts.toggle() }
                        Button("Right Click", systemImage: "cursorarrow.click.2", action: rightClick)
                    }
                    if canInput {
                        Button(previousZoom == nil ? "Magnify at pointer" : "Restore zoom", systemImage: "scope") {
                            endInput()
                            if let previousZoom {
                                framing = previousZoom
                                self.previousZoom = nil
                            } else {
                                previousZoom = framing
                                framing = DesktopFraming(.manual(6), center: pointer)
                            }
                        }
                    }
                    Button("Zoom In", systemImage: "plus.magnifyingglass") {
                        framing = DesktopFraming(
                            .manual(fitted ? 2 : 5), center: canInput ? pointer : framing.center)
                    }
                    Button("Gesture Guide", systemImage: "hand.draw") {
                        endInput()
                        guideSeen = true
                        showHelp = true
                    }
                }
                Section {
                    Button("Desktop Controls", systemImage: "keyboard") {
                        endInput()
                        audio.mute()
                        customize = true
                    }
                }
                Section {
                    Text(session.usingFallback ? "Encrypted fallback" : "Direct · Encrypted")
                    Button("Connection Details", systemImage: "info.circle") {
                        endInput()
                        details = true
                    }
                }
                Button("End Session…", systemImage: "xmark.circle", role: .destructive) {
                    endInput()
                    audio.mute()
                    confirmEnd = true
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Session options")
        }

        private var tools: some View {
            HStack(spacing: 1) {
                Menu {
                    if desktop && canInput && session.hasMacActions {
                        Button("Fit Front Window", systemImage: "macwindow", action: fitFrontWindow)
                    }
                    Button("Fit", systemImage: fitted ? "checkmark" : "arrow.down.right.and.arrow.up.left") {
                        select(.fit)
                    }
                    Button(
                        "Fill",
                        systemImage: framing.mode == .fill ? "checkmark" : "arrow.up.left.and.arrow.down.right"
                    ) { select(.fill) }
                    Button("Actual Pixels", systemImage: framing.mode == pixelMode ? "checkmark" : "viewfinder") {
                        select(pixelMode)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(zoomLabel).font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }.lineLimit(1).minimumScaleFactor(0.7)
                        .frame(minWidth: 70, maxWidth: 90, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel("Desktop size, " + zoomLabel)
                if control {
                    icon(
                        exploring ? "Resume control" : "Pan desktop",
                        exploring ? "hand.raised.fill" : "hand.raised", active: exploring
                    ) {
                        endInput()
                        exploring.toggle()
                    }
                    if session.hasMacActions && !exploring && !dynamic.isAccessibilitySize {
                        icon("Mac Actions", "square.grid.2x2", action: openActions)
                    }
                    if quickTools && !exploring && !dynamic.isAccessibilitySize
                        && UIDevice.current.userInterfaceIdiom == .pad
                    {
                        icon("Mac shortcuts", "command", active: shortcuts) {
                            holding = false
                            session.input(.release)
                            flags = 0
                            exploring = false
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { shortcuts.toggle() }
                        }
                    }
                    icon(
                        keyboard ? "Dismiss keyboard" : "Show keyboard",
                        keyboard ? "keyboard.chevron.compact.down" : "keyboard", active: keyboard
                    ) {
                        exploring = false
                        if keyboard {
                            endInput()
                        } else {
                            audio.mute()
                            shortcuts = false
                            keyboard = true
                        }
                    }
                }
                options
                Divider().frame(height: 22).padding(.horizontal, 4)
                icon("Hide controls for full screen", "chevron.down", action: toggleTools)
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .horizonGlass()
            .overlay { Capsule().strokeBorder(.white.opacity(0.16)).allowsHitTesting(false) }
            .contentShape(Capsule())
        }

        private var status: some View {
            HStack(spacing: 6) {
                StatusLight(tint: audio.speaking ? Color.red : HorizonStyle.success, size: 6)
                if !dynamic.isAccessibilitySize || audio.speaking {
                    Text(audio.speaking ? "Mic live" : mode).font(.caption.weight(.semibold)).lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if !audio.speaking {
                    Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Encrypted")
                }
            }.padding(.horizontal, 12).frame(minHeight: 30)
                .horizonGlass().allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(audio.speaking ? "Microphone live" : "Encrypted, " + mode)
        }

        var body: some View {
            ZStack {
                GeometryReader { geo in
                    video(in: geo.size)
                        .onChange(of: geo.size, initial: true) { _, size in viewingSize = size }
                }.ignoresSafeArea(.container)
                if picture.floating || picture.starting {
                    ZStack {
                        HorizonStyle.canvas.ignoresSafeArea()
                        Button("Return to Desktop", systemImage: "pip.exit", action: picture.restore)
                            .padding().horizonGlass(interactive: true)
                    }
                } else if hidden {
                    icon("Show session controls", "slider.horizontal.3", action: toggleTools)
                        .horizonGlass(interactive: true)
                        .overlay { Circle().strokeBorder(.white.opacity(0.18)).allowsHitTesting(false) }
                        .offset(dragOffset)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 15).onChanged { drag in
                                dragOffset = drag.translation
                            }.onEnded { drag in
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) {
                                    dragOffset = .zero
                                    if abs(drag.translation.width) > 35 { leading = drag.translation.width < 0 }
                                    if abs(drag.translation.height) > 35 { top = drag.translation.height < 0 }
                                }
                            }
                        )
                        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                        .transition(
                            reduceMotion
                                ? .identity : .opacity.combined(with: .scale(scale: 0.97, anchor: .bottomTrailing))
                        )
                } else {
                    VStack(spacing: 4) {
                        if !keyboard {
                            if canInput && session.canShareFiles {
                                TimelineView(.periodic(from: .now, by: 0.6)) { _ in
                                    let stage = session.fileStatus.stage
                                    if stage == .offered || stage == .received {
                                        Button(
                                            stage == .offered ? "Review Incoming File" : "Save Received File",
                                            systemImage: "tray.and.arrow.down.fill"
                                        ) {
                                            endInput()
                                            audio.mute()
                                            transferring = true
                                        }.font(.callout.bold()).padding(.horizontal, 16).frame(minHeight: 44)
                                            .horizonGlass(interactive: true)
                                    }
                                }
                            }
                            HStack {
                                if exploring {
                                    Button("Resume control") {
                                        endInput()
                                        exploring = false
                                    }
                                    .font(.callout.bold()).padding(.horizontal, 10).frame(minHeight: 44)
                                    .horizonGlass()
                                } else {
                                    status
                                }
                                Spacer(minLength: 2)
                                if picture.supported && !exploring {
                                    icon("Picture in Picture", "pip.enter") {
                                        endInput()
                                        picture.start()
                                    }.horizonGlass(interactive: true)
                                }
                                if (audio.soundAvailable || audio.voiceAllowed) && !exploring {
                                    HStack(spacing: 2) { AudioControls(audio: audio) }
                                        .labelStyle(.iconOnly).padding(.horizontal, 4)
                                        .horizonGlass()
                                }
                                Button {
                                    endInput()
                                    audio.mute()
                                    confirmEnd = true
                                } label: {
                                    if dynamic.isAccessibilitySize {
                                        Image(systemName: "stop.fill")
                                    } else {
                                        Text("End").font(.subheadline.bold())
                                    }
                                }.frame(minWidth: 54, minHeight: 44)
                                    .background(Color(hz: 0xB32036), in: Capsule())
                                    .accessibilityLabel("End session")
                            }.padding(.horizontal, 12).padding(.top, 6)
                        }
                        Spacer(minLength: 0)
                        if keyboard {
                            HStack(spacing: 0) {
                                if canInput && session.hasMacWindowActions {
                                    icon(
                                        appKeys ? "Show modifier keys" : "Shortcuts for the active Mac app",
                                        appKeys ? "chevron.backward" : "command.square",
                                        active: appKeys
                                    ) {
                                        focusCheck?.cancel()
                                        flags = 0
                                        appKeys.toggle()
                                    }
                                }
                                if appKeys && canInput && session.hasMacWindowActions {
                                    AppKeys(
                                        session: session, tag: deviceTag, done: { appKeys = false },
                                        more: {
                                            openActions()
                                            startWithMenu = true
                                        })
                                } else {
                                    KeyStrip(session: session, flags: $flags)
                                }
                                icon("Dismiss keyboard", "keyboard.chevron.compact.down") { endInput() }
                            }.frame(minHeight: 48).padding(.horizontal, 6).background(.regularMaterial)
                        } else {
                            if holding && canInput {
                                Button("Drop here", systemImage: "hand.raised.fill") { endInput() }
                                    .padding(.horizontal, 16).frame(minHeight: 44).horizonGlass(interactive: true)
                            } else {
                                guideTip
                            }
                            if shortcuts && canInput {
                                palette.transition(
                                    reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                            }
                            tools.padding(.bottom, 8)
                                .transition(
                                    reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }.transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 10)))
                }
            }
            .buttonStyle(.plain).foregroundStyle(.white).font(.system(size: 18, weight: .medium))
            .environment(\.colorScheme, .dark)
            .statusBarHidden().persistentSystemOverlays(.hidden)
            .background(Color.black.ignoresSafeArea())
            .sensoryFeedback(.selection, trigger: exploring)
            .sheet(isPresented: $transferring) { DirectFilePanel(session: session) }
            .sheet(isPresented: $health) {
                NavigationStack {
                    MobileHealth(session: session)
                        .toolbar { Button("Done") { health = false } }
                }
            }
            .sheet(isPresented: $actions) {
                MacActions(session: session, tag: deviceTag, showMenu: startWithMenu)
            }
            .onDisappear { focusCheck?.cancel() }
            .alert("Couldn’t fit the window", isPresented: $noWindow) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Select a window on the shared display and try again, or pinch to zoom.")
            }
            .sheet(isPresented: $compose) {
                TextTransfer(session: session)
            }
            .sheet(
                isPresented: $customize,
                onDismiss: {
                    guard let deviceTag else { return }
                    quickTools = UserDefaults.standard.object(forKey: "tools." + deviceTag) as? Bool ?? true
                }
            ) {
                NavigationStack {
                    Form { PhoneDesktopPreferences(devices: [], current: deviceTag) }
                        .horizonForm().navigationTitle("Desktop").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("Done") { customize = false } }
                }
            }
            .onChange(of: dragLock) { if !dragLock { endInput() } }
            .onChange(of: control) { _, enabled in
                if !enabled {
                    actions = false
                    health = false
                    transferring = false
                    compose = false
                    customize = false
                }
                if !enabled {
                    endInput()
                    previousZoom = nil
                }
                exploring = false
            }
            .confirmationDialog("End this session?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) {
                    if autoStandby { leaveInStandby() } else { disconnect() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    autoStandby
                        ? "Sharing ends. Tap Connect and verify your identity to return."
                        : deviceTag == nil
                            ? "Sharing stops on both devices." : "Sharing stops. Your pairing stays saved.")
            }
            .onChange(of: phase) {
                if phase != .active {
                    actions = false
                    health = false
                    compose = false
                    session.clearSharedText()
                    endInput()
                    audio.mute()
                }
            }
            .task(id: framing) {
                guard !control else { return }
                overviewVisible = true
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { overviewVisible = false }
            }
            .onChange(of: picture.starting) { if picture.starting { endInput() } }
            .onAppear { restoreLayout() }
            .onChange(of: deviceTag) { restoreLayout() }
            .onChange(of: direct) { save("direct", direct) }
            .onChange(of: top) { save("top", top) }
            .onChange(of: leading) { save("leading", leading) }
            .onChange(of: quickTools) { save("tools", quickTools) }
            .onChange(of: framing.mode) {
                switch framing.mode {
                case .fit, .fill:
                    save("pixels", false)
                    save("fit", fitted)
                case .actualPixels: save("pixels", true)
                case .manual: break
                }
            }
            .onDisappear {
                if let deviceTag {
                    memory.peer = deviceTag
                    memory.frame = framing
                    memory.pointer = pointer
                    memory.hidden = hidden
                }
                endInput()
            }
            .sheet(isPresented: $details) {
                NavigationStack {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let stats = session.statistics
                        Form {
                            Section(session.usingFallback ? "Encrypted fallback" : "Direct connection") {
                                LabeledContent("Network", value: stats.interface)
                                if let quality = stats.videoSize {
                                    LabeledContent("Resolution", value: quality.dimensions)
                                }
                                if let budget = stats.targetMbps, let fps = stats.targetFPS {
                                    LabeledContent("Encoder target", value: "\(budget) Mbps · \(fps) fps")
                                }
                                if let mbps = stats.megabits {
                                    LabeledContent("Video traffic", value: String(format: "%.1f Mbps", mbps))
                                    LabeledContent("Video delivered", value: String(format: "%.0f fps", stats.fps))
                                    Text(
                                        "Traffic falls when little changes on screen. Use Actual Pixels to inspect fine text."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                if let rtt = stats.rtt {
                                    LabeledContent("Round trip", value: String(format: "%.1f ms", rtt))
                                }
                                LabeledContent("Frames received", value: session.frames.formatted())
                            }
                            if stats.trend.rates.count >= 2 {
                                Section {
                                    VideoHistory(trend: stats.trend)
                                } header: {
                                    Text("Video delivery")
                                } footer: {
                                    Text(
                                        "Frames submitted for playback per second. This history clears when the connection ends."
                                    )
                                }
                            }
                            ConnectionHelp(paired: deviceTag != nil, state: .streaming)
                            Section("Encryption") {
                                Text(
                                    "TLS 1.3 protects traffic between devices. X-Wing combines classical and post-quantum key exchange for a fresh session key. Only your devices can read the session."
                                )
                            }
                        }
                    }.horizonForm().navigationTitle("Connection").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { details = false } }
                        }
                }.presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showHelp) {
                NavigationStack {
                    List {
                        PracticePad()
                        Label(
                            "In Pan or View Only, double-tap to zoom in or fit the display. While controlling, double-tap still double-clicks.",
                            systemImage: "plus.magnifyingglass")
                        Label(
                            "Fit shows the whole desktop. Fill uses the entire screen. Choose Actual Pixels to see fine detail, or pinch to zoom.",
                            systemImage: "arrow.up.left.and.arrow.down.right")
                        Label(
                            "Tap the hand to pause input. Drag to pan or tap the overview to jump. Tap Resume control to click and type again.",
                            systemImage: "hand.raised")
                        Label(
                            "Move with one finger, tap to click and hold to drag. Tap two fingers for a secondary click or slide them to scroll.",
                            systemImage: "hand.tap")
                        Label(
                            "Hide the controls with the down arrow. Tap the sliders to bring them back or drag them toward another corner.",
                            systemImage: "slider.horizontal.3")
                    }.navigationTitle("Gestures").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { showHelp = false } }
                        }
                }.presentationDetents([.medium, .large])
            }
        }
    }
#endif

#if os(iOS)
    private struct TextTransfer: View {
        let session: PrivateSession
        @Environment(\.dismiss) private var dismiss
        @State private var draft = ""
        @State private var incoming: String?
        @State private var copied = false

        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        TextField("Type, paste or dictate", text: $draft, axis: .vertical)
                            .lineLimit(3...8).privacySensitive()
                        HStack {
                            Text("\(draft.utf16.count) / 256").foregroundStyle(.secondary).monospacedDigit()
                            Spacer()
                            Button("Send to Mac") {
                                guard session.controlEnabled, session.phase == .active else { return }
                                session.input(.text(draft))
                                draft = ""
                                dismiss()
                            }.disabled(!(1...256).contains(draft.utf16.count))
                        }
                    } header: {
                        Text("To Mac")
                    } footer: {
                        Text("Text goes into the focused field on your Mac. Check the cursor before sending.")
                    }
                    Section("From Mac") {
                        if let incoming {
                            Text(incoming).privacySensitive()
                            Button("Copy on This Device") {
                                guard session.sharedText == incoming else { return }
                                UIPasteboard.general.setItems(
                                    [["public.utf8-plain-text": incoming]],
                                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                                session.clearSharedText()
                                copied = true
                                self.incoming = nil
                            }
                            Button("Discard", role: .destructive) {
                                session.clearSharedText()
                                self.incoming = nil
                            }
                        } else {
                            Text(
                                copied ? "Copied for two minutes." : "Choose Send Text in the Mac sharing window."
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .horizonForm().navigationTitle("Send & Copy Text").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
                .task {
                    while !Task.isCancelled {
                        guard session.phase == .active, session.controlEnabled else {
                            dismiss()
                            return
                        }
                        incoming = session.sharedText
                        try? await Task.sleep(for: .milliseconds(350))
                    }
                }
            }
        }
    }
    struct PhoneDesktopPreferences: View {
        let devices: [TrustedDevice]
        var current: String?
        @AppStorage("automaticPictureInPicture") private var picture = true
        @AppStorage("showMacTextKeyboard") private var keyboard = true
        @AppStorage("pointerSpeed") private var speed = 1.0
        @AppStorage("pointerHalo") private var halo = false
        @AppStorage("edgeTravel") private var edgeTravel = false
        @AppStorage("dragLock") private var dragLock = false
        @AppStorage("shortcut.one") private var first = 8
        @AppStorage("shortcut.two") private var second = 9
        @AppStorage("shortcut.three") private var third = 6
        static let choices = [
            8: "Copy", 9: "Paste", 6: "Undo", 0: "Select All", 3: "Find",
            1: "Save", 17: "New Tab", 15: "Reload", 45: "New Window",
            49: "Search", 48: "Switch App", 53: "Esc", 13: "Close Window",
        ]
        private func keyPicker(_ label: String, selection: Binding<Int>) -> some View {
            Picker(label, selection: selection) {
                ForEach(Self.choices.keys.sorted(), id: \.self) { code in
                    Text(Self.choices[code] ?? "").tag(code)
                }
            }
        }
        var body: some View {
            Section("Viewing") {
                Toggle("Automatic Picture in Picture", isOn: $picture)
                Toggle("Show keyboard in text fields", isOn: $keyboard)
            }
            Section("Pointer") {
                Picker("Trackpad speed", selection: $speed) {
                    Text("Precise").tag(0.6)
                    Text("Normal").tag(1.0)
                    Text("Fast").tag(1.6)
                }
                Toggle("Highlight pointer", isOn: $halo)
                Toggle("Move at edges while dragging", isOn: $edgeTravel)
                Toggle("Hold drag until next tap", isOn: $dragLock)
            }
            Section("Pinned shortcuts") {
                keyPicker("First", selection: $first)
                keyPicker("Second", selection: $second)
                keyPicker("Third", selection: $third)
            }
            if let current {
                ToolbarChoice(id: current, title: "Show shortcuts button")
            } else if devices.contains(where: { !$0.healthOnly }) {
                Section("Show shortcuts button") {
                    ForEach(devices.filter { !$0.healthOnly }) { ToolbarChoice(id: $0.id, title: $0.title) }
                }
            }
        }

        private struct ToolbarChoice: View {
            @AppStorage private var enabled: Bool
            let title: String
            init(id: String, title: String) {
                self.title = title
                _enabled = AppStorage(wrappedValue: true, "tools." + id)
            }
            var body: some View { Toggle(title, isOn: $enabled) }
        }
    }
#endif
