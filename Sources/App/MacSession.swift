#if os(macOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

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
            preferences.name.isEmpty ? metrics.device : preferences.name
        }
        private var speed: String {
            guard let rate = metrics.megabits else { return "Measuring…" }
            let mbps = String(format: "%.1f Mbps", rate)
            if let rtt = metrics.rtt { return mbps + String(format: "  ·  %.1f ms RTT", rtt) }
            if let delay = metrics.frameDelay { return mbps + String(format: "  ·  %.1f ms to decode", delay) }
            return mbps
        }

        var quality: StreamQuality = .hd
        var inputNote: String?
        var inputPaused = false
        var standby = false
        var automatic = false
        var expires: ContinuousClock.Instant?
        var configureStandby: () -> Void = {}
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorScheme) private var scheme

        private var status: String {
            if !desktop { return "Connected" }
            if inputPaused { return "Reviewing access" }
            return control ? "Control allowed" : "View only"
        }

        private var liveStatus: some View {
            HStack(spacing: 8) {
                Circle().fill(desktop ? Color.mint : .blue).frame(width: 8, height: 8)
                Text(status).fontWeight(.semibold).contentTransition(reduceMotion ? .identity : .opacity)
                if desktop { Text(quality.rawValue).foregroundStyle(.secondary) }
                Divider().frame(height: 13)
                Text(since, style: .timer).monospacedDigit().fixedSize()
            }.font(.callout).padding(.horizontal, 14).frame(minHeight: 33)
                .foregroundStyle(HorizonStyle.ink(scheme == .dark))
                .background(.thinMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(.primary.opacity(0.09)) }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: status)
        }

        private var endButton: some View {
            Button(role: .destructive, action: stop) {
                Label(desktop ? "Stop Sharing" : "Disconnect", systemImage: "stop.fill")
            }.buttonStyle(HorizonAction(destructive: true)).keyboardShortcut(.escape, modifiers: [])
        }
        private var displayButton: some View {
            Button(desktop ? "Change Display…" : "Choose Display…", systemImage: "display", action: chooseDisplay)
                .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
                .foregroundStyle(HorizonStyle.accent(scheme == .dark))
                .padding(.horizontal, 15).frame(minHeight: 35).horizonGlass(interactive: true)
                .disabled(local)
        }

        private var sessionTitle: some View {
            Text(desktop ? "Sharing with \(name)" : "Choose a display")
                .font(.system(size: 26, weight: .bold)).tracking(-0.5)
                .multilineTextAlignment(.center).lineLimit(2).truncationMode(.middle)
                .help(desktop ? "Sharing with \(name)" : "Choose a display")
        }

        @ViewBuilder private var standbyOption: some View {
            if standby || automatic {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill").foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(automatic ? "Auto standby on" : "Remote access").font(.headline)
                        if let expires {
                            let left = max(0, Int(ContinuousClock.now.duration(to: expires).components.seconds))
                            Text(
                                "Ends \(Date.now.addingTimeInterval(Double(left)).formatted(date:.abbreviated,time:.shortened))"
                            )
                            .foregroundStyle(.secondary).font(.callout)
                        } else {
                            Text("While Horizon is open").foregroundStyle(.secondary).font(.callout)
                        }
                    }
                    Spacer()
                    if !standby { Button("Turn Off", action: configureStandby).disabled(inputPaused) }
                }.help("Stop Sharing ends access, including standby.")
            } else if desktop && remembered && preferences.fastConnect && !local {
                Button(
                    preferences.display == nil ? "Save a Display for Standby…" : "Auto Standby…",
                    systemImage: "key", action: configureStandby
                )
                .buttonStyle(.plain).foregroundStyle(HorizonStyle.accent(scheme == .dark))
                .font(.system(size: 14, weight: .medium)).disabled(inputPaused)
                .help("Set a master passphrase for reconnecting after a drop.")
            }
        }

        private func row<T: View>(
            _ symbol: String, _ title: String, _ caption: String, @ViewBuilder action: () -> T
        ) -> some View {
            HStack(spacing: 12) {
                HorizonSymbol(
                    symbol: symbol,
                    color: symbol == "lock.shield"
                        ? .teal : symbol == "keyboard" || symbol.hasPrefix("mic") ? .indigo : .blue, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Text(caption).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                action().fixedSize()
            }.padding(.vertical, 7).frame(minHeight: 62)
        }

        private var access: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Viewer access").font(.title2.bold()).padding(.bottom, 9)
                HorizonPanel {
                    if desktop {
                        row(
                            "keyboard", "Keyboard and mouse",
                            inputNote
                                ?? (control ? "The viewer can click and type." : "The viewer can only watch.")
                        ) {
                            Toggle(
                                "Keyboard and mouse",
                                isOn: Binding(get: { control }, set: { if $0 != control { changeControl() } })
                            ).labelsHidden().toggleStyle(.switch).disabled(local || inputPaused)
                                .help(control ? "Revoke control" : "Allow control")
                        }
                        Divider().padding(.leading, 44)
                        row(
                            sound ? "speaker.wave.2" : "speaker.slash", "Mac audio",
                            sound ? "Shared with the viewer." : "Audio stays on this Mac."
                        ) {
                            Toggle(
                                "Mac audio",
                                isOn: Binding(get: { sound }, set: { if $0 != sound { changeSound() } })
                            ).labelsHidden().toggleStyle(.switch)
                        }
                        Divider().padding(.leading, 44)
                        row(
                            voice ? "mic" : "mic.slash", "Viewer microphone",
                            voice ? "Horizon Microphone · Push to talk" : "Allow push-to-talk on this Mac."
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
                    } else {
                        row(
                            "eye.slash", "Your screen is private",
                            "Choose a display in the macOS picker to start sharing. The viewer is waiting."
                        ) { EmptyView() }
                    }
                }
            }
        }

        private var connection: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Connection").font(.title2.bold())
                    Spacer()
                    Button("Details", systemImage: "info.circle") { details.toggle() }.buttonStyle(.link)
                        .popover(isPresented: $details) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Viewer fingerprint").font(.headline)
                                Text(fingerprint).font(.body.monospaced()).textSelection(.enabled)
                                    .privacySensitive()
                                Divider()
                                Text("\(frames) frames acknowledged").monospacedDigit()
                                Text("H.264  ·  \(quality.width) × \(quality.height)").foregroundStyle(.secondary)
                                Divider()
                                Text("Direct over " + metrics.interface).font(.headline)
                                Text(speed).monospacedDigit()
                                if let delay = metrics.frameDelay {
                                    Text(String(format: "Frame acknowledgement   %.1f ms", delay))
                                        .monospacedDigit()
                                }
                                Text(
                                    "Mbps shows Horizon’s outgoing traffic. RTT is the network round trip. Frame time includes delivery, decoding and the reply. Horizon runs no relay."
                                ).foregroundStyle(.secondary)
                            }.frame(width: 280, alignment: .leading).padding(18)
                        }
                }.padding(.bottom, 9)
                HorizonPanel {
                    row(
                        metrics.device == "iPhone"
                            ? "iphone" : metrics.device == "iPad" ? "ipad" : "desktopcomputer",
                        name,
                        remembered
                            ? (preferences.fastConnect ? "Saved · Quick connect" : "Saved · Ask each time")
                            : "Guest viewer"
                    ) {
                        if remembered && !local && !standby {
                            Button("Settings…", action: remember).disabled(!desktop || inputPaused)
                        }
                    }
                    Divider().padding(.leading, 44)
                    row(
                        metrics.interface == "Wi-Fi" ? "wifi" : "arrow.left.arrow.right",
                        metrics.interface == "Direct" ? "Direct connection" : "Direct · " + metrics.interface,
                        desktop ? speed : "Waiting for a display"
                    ) { EmptyView() }
                    Divider().padding(.leading, 44)
                    row("lock.shield", "Encrypted session", "TLS 1.3  ·  X-Wing") {
                        Button("About encryption", systemImage: "info.circle") { encryption.toggle() }
                            .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).foregroundStyle(.secondary)
                            .popover(isPresented: $encryption) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("TLS 1.3").font(.headline)
                                    Text(
                                        "Horizon verifies the certificate of each device and encrypts traffic between them. The first code comparison confirms who you paired with."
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

        private var panels: some View {
            VStack(alignment: .leading, spacing: 18) {
                access
                connection
                standbyOption
            }
        }

        var body: some View {
            GeometryReader { proxy in
                if proxy.size.width >= 716 && proxy.size.height >= 496 {
                    SharingLayout {
                        VStack(spacing: 14) {
                            liveStatus
                            PairedDisplays().frame(maxWidth: 300)
                            sessionTitle
                            VStack(spacing: 12) {
                                endButton
                                displayButton
                            }.frame(maxWidth: 234).padding(.top, 5)
                        }
                    } detail: {
                        panels
                    }
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            liveStatus
                            Spacer(minLength: 0)
                            endButton.frame(width: 163)
                        }.padding(.horizontal, 20).padding(.vertical, 12).background(.bar)
                        Divider()
                        ScrollView {
                            VStack(spacing: 18) {
                                HStack {
                                    sessionTitle
                                    Spacer()
                                    displayButton.fixedSize()
                                }
                                panels
                            }.padding(22).frame(maxWidth: 600).frame(maxWidth: .infinity)
                        }.background(HorizonBackdrop())
                    }
                }
            }
        }
    }
#endif
