#if os(iOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    // The video and touch surface always have the same bounds, regardless of chrome.
    struct MobileDesktop: View {
        let session: PrivateSession
        let picture: DesktopPicture
        @AppStorage("automaticPictureInPicture") private var automaticPicture = true
        let audio: SessionAudio
        let desktop, control: Bool
        let autoStandby: Bool
        let leaveInStandby: () -> Void
        let disconnect: () -> Void
        @State private var framing = DesktopFraming(UIDevice.current.userInterfaceIdiom == .phone ? .fill : .fit)
        @State private var pointer = CGPoint(x: 960, y: 540)
        @State private var keyboard = false
        @State private var flags: UInt8 = 0
        @State private var exploring = false
        @State private var direct = false
        @State private var hidden = false
        @State private var showHelp = false
        @State private var leading = false
        @State private var top = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.scenePhase) private var phase

        private var canInput: Bool {
            control && !exploring && phase == .active && !picture.floating && !picture.starting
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
            keyboard = false
            flags = 0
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
            let rect = framing.viewport(in: size).frame
            return ZStack(alignment: .topLeading) {
                LiveDesktopView(picture: picture, audio: audio, automatic: automaticPicture)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .accessibilityLabel(desktop ? "Shared Mac desktop" : "Private demo")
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
                    modifiers: $flags, pointer: $pointer, framing: $framing
                )
                .allowsHitTesting(phase == .active && !picture.floating && !picture.starting)
                .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped().background(.black)
            .onChange(of: size) { _, newSize in
                session.input(.release)
                if canInput && !direct { framing.follow(pointer, in: newSize) }
            }
        }

        private func icon(_ name: String, _ symbol: String, active: Bool = false, action: @escaping () -> Void)
            -> some View
        {
            Button(action: action) {
                Image(systemName: symbol).frame(width: 44, height: 44)
                    .background(active ? Color.teal.opacity(0.4) : .clear, in: Circle()).contentShape(Rectangle())
            }.accessibilityLabel(name)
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
                    Button("Zoom In", systemImage: "plus.magnifyingglass") {
                        framing = DesktopFraming(
                            .manual(fitted ? 2 : 5), center: canInput ? pointer : framing.center)
                    }
                    Button("Gesture Guide", systemImage: "hand.draw") {
                        endInput()
                        showHelp = true
                    }
                }
                if picture.supported {
                    Section {
                        Toggle("Automatic PiP", systemImage: "pip", isOn: $automaticPicture)
                            .accessibilityHint("Show the desktop in a floating window when you switch apps.")
                    }
                }
                Section {
                    Text("Direct · Encrypted")
                    Text("\(session.frames) frames decoded")
                }
                if autoStandby {
                    Button("Disconnect & Keep Standby", systemImage: "lock.display") {
                        endInput()
                        leaveInStandby()
                    }
                }
                Button(
                    autoStandby ? "Disconnect & End Standby" : "Disconnect",
                    systemImage: "xmark.circle", role: .destructive, action: disconnect)
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Session options")
        }

        private var tools: some View {
            HStack(spacing: 1) {
                Button {
                    session.input(.release)
                    framing =
                        fitted
                        ? DesktopFraming(.fill, center: canInput ? pointer : framing.center) : DesktopFraming(.fit)
                } label: {
                    HStack(spacing: 5) {
                        Image(
                            systemName: fitted
                                ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                        Text(fitted ? "Fill" : "Fit").font(.subheadline.weight(.semibold))
                    }.frame(minWidth: 66, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel(fitted ? "Fill screen" : "Fit entire desktop")
                if control {
                    icon(
                        exploring ? "Resume control" : "Pan desktop",
                        exploring ? "hand.raised.fill" : "hand.raised", active: exploring
                    ) {
                        endInput()
                        exploring.toggle()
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
                Circle().fill(audio.speaking ? Color.red : .mint).frame(width: 7, height: 7)
                Text(audio.speaking ? "Mic live" : mode).font(.caption.weight(.semibold))
                if !audio.speaking {
                    Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Encrypted")
                }
            }.padding(.horizontal, 12).frame(height: 30)
                .horizonGlass().allowsHitTesting(false)
        }

        var body: some View {
            ZStack {
                GeometryReader { geo in video(in: geo.size) }
                    .ignoresSafeArea(.container)
                if picture.floating || picture.starting {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        Button("Return to Desktop", systemImage: "pip.exit", action: picture.restore)
                            .padding().horizonGlass(interactive: true)
                    }
                } else if hidden {
                    icon("Show session controls", "slider.horizontal.3", action: toggleTools)
                        .horizonGlass(interactive: true)
                        .overlay { Circle().strokeBorder(.white.opacity(0.18)).allowsHitTesting(false) }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 15).onEnded { drag in
                                if abs(drag.translation.width) > 35 { leading = drag.translation.width < 0 }
                                if abs(drag.translation.height) > 35 { top = drag.translation.height < 0 }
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
                            HStack {
                                status
                                Spacer()
                                if picture.supported {
                                    icon("Picture in Picture", "pip.enter") {
                                        endInput()
                                        picture.start()
                                    }.horizonGlass(interactive: true)
                                }
                                if audio.soundAvailable || audio.voiceAllowed {
                                    HStack(spacing: 2) { AudioControls(audio: audio) }
                                        .labelStyle(.iconOnly).padding(.horizontal, 4)
                                        .horizonGlass()
                                }
                            }.padding(.horizontal, 12).padding(.top, 6)
                        }
                        Spacer(minLength: 0)
                        if keyboard {
                            HStack(spacing: 0) {
                                KeyStrip(session: session, flags: $flags)
                                icon("Dismiss keyboard", "keyboard.chevron.compact.down") { endInput() }
                            }.frame(height: 48).padding(.horizontal, 6).background(.regularMaterial)
                        } else {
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
            .onChange(of: control) { _, enabled in
                if !enabled { endInput() }
                exploring = false
            }
            .onChange(of: phase) { if phase != .active { endInput() } }
            .onChange(of: picture.starting) { if picture.starting { endInput() } }
            .onDisappear { endInput() }
            .sheet(isPresented: $showHelp) {
                NavigationStack {
                    List {
                        Label(
                            "Pinch to zoom. Fit shows the whole desktop. Fill uses the entire screen.",
                            systemImage: "arrow.up.left.and.arrow.down.right")
                        Label(
                            "Drag to pan in view-only mode. When controlling, tap the hand to pan, then tap it again to resume input.",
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
