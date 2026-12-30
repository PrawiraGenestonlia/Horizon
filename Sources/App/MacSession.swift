#if os(macOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    struct VideoPreferences: View {
        @AppStorage("streamQuality") private var profile = StreamProfile.automatic
        @AppStorage("streamCap") private var cap = 0
        @AppStorage("streamFps") private var fps = 60
        var body: some View {
            Section {
                Picker("Video quality", selection: $profile) {
                    ForEach(StreamProfile.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } footer: {
                Text(profile.explanation)
            }
            Section("Video limits") {
                Picker("Frame rate", selection: $fps) {
                    Text("Up to 60 fps").tag(60)
                    Text("Up to 30 fps").tag(30)
                }
                Picker("Bitrate", selection: $cap) {
                    Text("Use preset").tag(0)
                    ForEach([4, 8, 12, 20, 30, 40, 60, 80, 100, 120], id: \.self) {
                        Text("Up to \($0) Mbps").tag($0)
                    }
                }
            }
        }
    }

    struct MacSession: View {
        let desktop, control, sound, voice, startingVoice: Bool
        let preferences: ViewerSettings
        let metrics: LinkMetrics
        let fingerprint: String
        let remembered, local: Bool
        let frames: Int
        let chooseDisplay, changeControl, changeVoice, changeSound, remember, stop: () -> Void
        @State private var since = Date()
        @State private var details = false
        @State private var encryption = false
        private var name: String {
            TrustedDevice.name(
                peer: fingerprint, settings: preferences, current: metrics.deviceName, fallback: metrics.device)
        }
        private var speed: String {
            if viewerAway { return "Waiting for the viewer to return" }
            guard let rate = metrics.megabits else { return "Measuring…" }
            let mbps = String(format: "%.1f Mbps", rate)
            if let rtt = metrics.rtt { return mbps + String(format: "  ·  %.1f ms RTT", rtt) }
            if let delay = metrics.frameDelay { return mbps + String(format: "  ·  %.1f ms delivery", delay) }
            return mbps
        }

        var quality: StreamQuality = .hd
        var screenTitle: String?
        var inputNote: String?
        var inputPaused = false
        var viewerAway = false
        var standby = false
        var automatic = false
        var privateWindow = false
        var workspace = false
        var workspaceID: CGDirectDisplayID?
        var workspaceSession: PrivateSession?
        var shareText: (() -> Void)?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private var status: String {
            if viewerAway { return "Viewer paused" }
            if !desktop { return "Connected" }
            if inputPaused { return "Reviewing access" }
            return control ? "Control allowed" : "View only"
        }

        @State private var page = ServerSection.overview
        @State private var healthPane = ServerHealth.Pane.status

        private var liveStatus: some View {
            HStack(spacing: 8) {
                if viewerAway {
                    Image(systemName: "pause.circle").foregroundStyle(HorizonStyle.secondaryText)
                        .accessibilityHidden(true)
                } else {
                    StatusLight(
                        tint: desktop && !inputPaused ? HorizonStyle.success : HorizonStyle.secondaryText,
                        size: 7, live: desktop && !inputPaused)
                }
                Text(status).fontWeight(.semibold).lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .opacity)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: status)
                if desktop {
                    Divider().frame(height: 12)
                    Text(quality.rawValue).foregroundStyle(HorizonStyle.secondaryText)
                }
                Divider().frame(height: 12)
                Text(since, style: .timer).monospacedDigit().fixedSize()
                    .foregroundStyle(HorizonStyle.secondaryText)
            }.font(.callout)
        }

        private var endButton: some View {
            Button(role: .destructive, action: stop) {
                Label(desktop ? "Stop Sharing" : "Disconnect", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent).tint(HorizonStyle.destructive).controlSize(.large)
            .keyboardShortcut(.escape, modifiers: []).fixedSize()
            .accessibilityIdentifier("session.stop")
        }

        private var displayButton: some View {
            Button(desktop ? "Change…" : "Choose Display…", action: chooseDisplay)
                .buttonStyle(.bordered)
                .accessibilityLabel(desktop ? "Change Display" : "Choose Display")
                .accessibilityIdentifier("session.display")
                .disabled(local)
        }

        private func sessionHeader(compact: Bool) -> some View {
            HStack(spacing: 12) {
                if !compact {
                    if metrics.device == "iPhone" {
                        DevicePortrait(.phone).frame(width: 24)
                    } else {
                        Image(systemName: metrics.device == "iPad" ? "ipad" : "desktopcomputer").font(.title)
                            .foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(desktop ? "Sharing with \(name)" : "Choose a display")
                        .font(compact ? DashboardText.section : DashboardText.title).lineLimit(1).truncationMode(.middle)
                        .accessibilityAddTraits(.isHeader).privacySensitive()
                        .help(desktop ? "Sharing with \(name)" : "Choose a display")
                    liveStatus
                }
                Spacer(minLength: 0)
                endButton
            }
            .foregroundStyle(HorizonStyle.text)
            .padding(.bottom, compact ? 12 : 20)
            .overlay(alignment: .bottom) {
                Rectangle().fill(HorizonStyle.rule).frame(height: 1).accessibilityHidden(true)
            }
        }

        private func row<T: View>(
            _ symbol: String, _ title: String, _ caption: String, @ViewBuilder action: () -> T
        ) -> some View {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                    .frame(width: 20).foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(HorizonStyle.text).lineLimit(2).truncationMode(.middle).help(title)
                    Text(caption).font(DashboardText.small).monospacedDigit().foregroundStyle(HorizonStyle.secondaryText).fixedSize(
                        horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                action().fixedSize()
            }.padding(.vertical, 10).frame(minHeight: 64)
        }

        private var rowDivider: some View {
            Rectangle().fill(HorizonStyle.rule).frame(height: 1).padding(.leading, 28)
                .accessibilityHidden(true)
        }

        private func heading(_ title: String) -> some View {
            Text(title).font(DashboardText.section).foregroundStyle(HorizonStyle.text)
                .frame(minHeight: DashboardText.target).accessibilityAddTraits(.isHeader)
        }

        private var access: some View {
            VStack(alignment: .leading, spacing: 0) {
                heading("Viewer access").padding(.bottom, 8)
                HorizonPanel {
                    if desktop {
                        if workspace {
                            row("iphone", "Phone workspace", screenTitle ?? "Virtual display") { EmptyView() }
                        } else {
                            row("display", "Shared display", screenTitle ?? "Current display") { displayButton }
                        }
                        rowDivider
                        row(
                            "keyboard", "Keyboard and mouse",
                            inputNote
                                ?? (control
                                    ? (preferences.control ? "On now and saved." : "On for this session.")
                                    : (preferences.control ? "Off now · Saved for next time" : "View only"))
                        ) {
                            Toggle(
                                "Keyboard and mouse",
                                isOn: Binding(get: { control }, set: { if $0 != control { changeControl() } })
                            ).labelsHidden().toggleStyle(.switch).disabled(local || inputPaused)
                                .help(
                                    control
                                        ? "Revoke input, Mac Actions and file transfers"
                                        : "Allow input, Mac Actions and file transfers")
                        }
                        rowDivider
                        row(
                            sound ? "speaker.wave.2" : "speaker.slash", "Mac audio",
                            sound
                                ? (preferences.sound ? "On now and saved." : "On for this session.")
                                : (preferences.sound
                                    ? "Off now · Saved for next time" : "Audio stays on this Mac.")
                        ) {
                            Toggle(
                                "Mac audio",
                                isOn: Binding(get: { sound }, set: { if $0 != sound { changeSound() } })
                            ).labelsHidden().toggleStyle(.switch)
                        }
                        #if !HORIZON_APP_STORE
                            rowDivider
                            row(
                                voice ? "mic" : "mic.slash", "Viewer microphone",
                                voice
                                    ? "Push to talk allowed · Starts muted"
                                    : preferences.voice
                                        ? "Off now · Saved for next time" : "Allow push to talk."
                            ) {
                                if startingVoice {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Toggle(
                                        "Viewer microphone",
                                        isOn: Binding(get: { voice }, set: { if $0 != voice { changeVoice() } })
                                    ).labelsHidden().toggleStyle(.switch)
                                }
                            }
                        #endif
                    } else {
                        row(
                            "eye.slash", "Your screen is private",
                            "Choose a display to start sharing. The viewer is waiting."
                        ) { displayButton }
                    }
                }
            }
        }

        private var connection: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    heading("Connection")
                    Spacer()
                    Button("Advanced…") { details.toggle() }
                        .horizonLink().accessibilityIdentifier("session.advanced")
                        .popover(isPresented: $details) {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("Video delivery", systemImage: "waveform.path.ecg").font(.headline)
                                VideoHistory(trend: metrics.trend)
                                Text("\(frames) frames acknowledged")
                                Text(String(format: "%.1f frames per second", metrics.fps)).monospacedDigit()
                                Text("H.264  ·  \(quality.width) × \(quality.height)").foregroundStyle(.secondary)
                                if let target = metrics.targetMbps {
                                    Text("Encoder target · \(target) Mbps · \(metrics.targetFPS ?? 60) fps")
                                        .foregroundStyle(.secondary)
                                }
                                Divider()
                                Text(
                                    workspaceSession?.usingFallback == true
                                        ? "Encrypted fallback" : "Direct over " + metrics.interface
                                ).font(.headline)
                                Text(speed).monospacedDigit()
                                if let delay = metrics.frameDelay {
                                    Text(String(format: "Frame acknowledgement   %.1f ms", delay))
                                        .monospacedDigit()
                                }
                                Text(
                                    "Frame rate counts viewer acknowledgments. The chart shows one sample per second. RTT is network round-trip time."
                                ).foregroundStyle(.secondary).font(.callout).fixedSize(
                                    horizontal: false, vertical: true)
                                if desktop, control, !viewerAway, !inputPaused, !privateWindow, let link = workspaceSession {
                                    Divider()
                                    ControlDeliveryView(session: link).id(ObjectIdentifier(link))
                                }
                                DisclosureGroup("Viewer fingerprint") {
                                    Text(fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                                        .privacySensitive().fixedSize(horizontal: false, vertical: true)
                                }
                            }.frame(width: 292, alignment: .leading).padding(18)
                        }
                }.padding(.bottom, 8)
                HorizonPanel {
                    row(
                        metrics.device == "iPhone"
                            ? "iphone" : metrics.device == "iPad" ? "ipad" : "desktopcomputer",
                        name,
                        remembered
                            ? (automatic ? "Face ID or Touch ID" : "Saved device")
                            : "Guest viewer"
                    ) {
                        if remembered && !local && !standby && !privateWindow && !workspace {
                            Button("Permissions…", action: remember).disabled(!desktop || inputPaused)
                        }
                    }
                    rowDivider
                    row(
                        metrics.interface == "Wi-Fi" ? "wifi" : "arrow.left.arrow.right",
                        workspaceSession?.usingFallback == true
                            ? "Encrypted fallback"
                            : metrics.interface == "Direct"
                                ? "Direct connection" : "Direct · " + metrics.interface,
                        workspaceSession?.usingFallback == true
                            ? "Via Cloudflare"
                            : desktop ? speed : "Waiting for a display"
                    ) { PanelButton(topic: .desktop, title: "Quality…", bordered: true) }
                    rowDivider
                    row("lock.shield", "Encryption", "End-to-end encrypted") {
                        Button("About encryption", systemImage: "info.circle") { encryption.toggle() }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).font(.title3).foregroundStyle(HorizonStyle.action)
                            .help("About encryption")
                            .popover(isPresented: $encryption) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("TLS 1.3").font(.headline)
                                    Text(
                                        "Both devices verify each other’s certificates and encrypt their traffic. The first code comparison confirms who you paired with."
                                    )
                                    Text("X-Wing").font(.headline)
                                    Text(
                                        "X-Wing combines X25519 and the post-quantum ML-KEM-768 algorithm to establish fresh keys for video, audio and control. Device certificates still use classical signatures."
                                    )
                                }.frame(width: 305, alignment: .leading).fixedSize(
                                    horizontal: false, vertical: true
                                )
                                .padding(18)
                            }
                    }
                }
            }
        }

        private var controls: some View {
            VStack(alignment: .leading, spacing: 16) {
                if privateWindow {
                    heading("Viewer access")
                    HorizonPanel {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("One window only", systemImage: "lock.shield").font(.headline)
                            Text(
                                "View only. Mac audio, keyboard, mouse and microphone are off. Closing the window ends sharing."
                            )
                            .fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 12)
                    }
                } else {
                    if let workspaceID, let workspaceSession {
                        PhoneWorkspaceControls(id: workspaceID, session: workspaceSession, control: control)
                    }
                    access
                }
            }
        }

        private func openStatus(_ pane: ServerHealth.Pane) {
            if pane == .tasks {
                page = .tasks
            } else {
                healthPane = pane
                page = .status
            }
        }

        private func overview(columns: Bool) -> some View {
            let layout =
                columns
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                : AnyLayout(VStackLayout(spacing: 18))
            return VStack(alignment: .leading, spacing: 20) {
                if desktop { SessionMacStatus(navigate: openStatus) }
                layout {
                    controls.frame(maxWidth: .infinity)
                    connection.frame(maxWidth: .infinity)
                }
                if !desktop { SessionMacStatus(navigate: openStatus) }
                HStack(spacing: 10) {
                    if control, !privateWindow, let link = workspaceSession {
                        DirectFileButton(session: link)
                    }
                    if control, let shareText {
                        Button("Send Text…", systemImage: "text.bubble", action: shareText)
                            .buttonStyle(.bordered)
                    }
                }.controlSize(.large)
            }
        }

        var body: some View {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 754
                let contentWidth = proxy.size.width - (wide ? 193 : 0)
                let compact = contentWidth < 506 || proxy.size.height < 520
                let margin: CGFloat = compact ? 16 : contentWidth < 760 ? 24 : 32
                let lane = HorizonScroll<EmptyView>.lane(NSScroller.preferredScrollerStyle)
                let columnWidth = min(contentWidth - 2 * margin, 890) - lane
                HStack(spacing: 0) {
                    if wide {
                        DashboardRail(
                            section: page,
                            open: {
                                healthPane = .status
                                page = $0
                            })
                        Divider()
                    }
                    VStack(spacing: compact ? 12 : 20) {
                        sessionHeader(compact: compact).padding(.trailing, lane)
                        if !wide {
                            Picker("View", selection: $page) {
                                Text("Sharing").tag(ServerSection.overview)
                                Text("Health").tag(ServerSection.status)
                                Text("Checks").tag(ServerSection.tasks)
                            }.labelsHidden().pickerStyle(.segmented)
                        }
                        ZStack(alignment: .top) {
                            // Keep display covers, transfers and the workspace command loop alive
                            // across tab switches. Stop Sharing belongs to the persistent header.
                            HorizonScroll {
                                overview(columns: columnWidth >= 680).padding(.bottom, 16)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .opacity(page == .overview ? 1 : 0)
                            .disabled(page != .overview)
                            .allowsHitTesting(page == .overview)
                            .accessibilityHidden(page != .overview)
                            if page == .status {
                                ServerHealth(pane: healthPane, embedded: true, separateChecks: true).transition(.identity)
                            } else if page == .tasks {
                                HorizonScroll {
                                    VStack(alignment: .leading, spacing: 14) {
                                        Text("Checks").font(.title.bold()).accessibilityAddTraits(.isHeader)
                                        WorkStatus()
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
                                }.scrollBounceBehavior(.basedOnSize).privacySensitive()
                            }
                        }
                    }
                    .frame(maxWidth: 890).padding(.horizontal, margin).padding(.top, compact ? 16 : 24)
                    .padding(.bottom, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .onChange(of: page) { _, target in
                        if target != .status { healthPane = .status }
                    }
                    .background(HorizonStyle.canvas)
                }
            }
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
    }
#endif
