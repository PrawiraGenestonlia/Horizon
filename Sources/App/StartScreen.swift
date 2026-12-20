import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct StartScreen: View {
    let paired: Bool
    let issue: String?
    let share, connect, manual, setup, forget, demo: () -> Void
    var canRoute = false
    var remote: () -> Void = {}
    var hostName: String?
    var manage: () -> Void = {}
    var savedSettings: ViewerSettings?
    var viewerAddress: String?
    var hostAddress: String?
    var standby: () -> Void = {}
    var scanAgain: () -> Void = {}
    @State private var debug = false
    @State private var local = !Nearby.addresses.isEmpty
    @AppStorage("streamQuality") private var quality = StreamQuality.hd
    #if os(macOS)
        @State private var ready = MacControlAccess.current == .ready
    #endif
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { HorizonStyle.accent(scheme == .dark) }
    var body: some View {
        Group {
            #if os(macOS)
                mac
            #else
                mobile
            #endif
        }
        .task {
            while !Task.isCancelled {
                let online = !Nearby.addresses.isEmpty
                if local != online { local = online }
                #if os(macOS)
                    let access = MacControlAccess.current == .ready
                    if ready != access { ready = access }
                #endif
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .sheet(isPresented: $debug) {
            NavigationStack {
                Form {
                    Section("Connection") {
                        LabeledContent("Local IPv4", value: local ? "Available" : "Unavailable")
                        LabeledContent("Saved Mac", value: paired ? "Yes" : "No")
                        LabeledContent(
                            "Version",
                            value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                                as? String ?? "Development")
                    }
                    Section("Playback test") {
                        Text(
                            "Check H.264 playback with a synthetic 1080p desktop and audio meter. Compare the source and decoded video or inspect frame statistics. This test uses no camera, microphone or screen capture."
                        )
                        Button("Try Local Demo", systemImage: "play.circle") {
                            debug = false
                            demo()
                        }
                    }
                }.formStyle(.grouped).navigationTitle("Debugging")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { debug = false } } }
            }
            #if os(macOS)
                .frame(width: 440, height: 375)
            #endif
        }
    }
    private var tools: some View {
        Menu {
            if paired {
                #if os(macOS)
                    Button("Scan Mac Code", systemImage: "qrcode.viewfinder", action: scanAgain)
                #endif
                Button("Forget Mac…", systemImage: "trash", role: .destructive, action: forget)
                Divider()
            } else {
                #if os(macOS)
                    Button("Pair Manually", systemImage: "keyboard", action: manual)
                #endif
            }
            Button("Debugging…", systemImage: "wrench.and.screwdriver", action: { debug = true })
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
                .frame(width: 40, height: 40).contentShape(Circle())
        }
        .accessibilityLabel("More options").menuIndicator(.hidden).help("More options")
        #if os(macOS)
            .menuStyle(.borderlessButton).fixedSize()
        #else
            .buttonStyle(.plain).foregroundStyle(.primary).frame(width: 44, height: 44)
            .horizonGlass(interactive: true)
        #endif
    }

    @ViewBuilder private var notice: some View {
        if let issue, !issue.isEmpty {
            let stopped = ["Sharing stopped.", "The other device ended the session."].contains(issue)
            Label(issue, systemImage: stopped ? "info.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(stopped ? Color.secondary : .orange)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        }
    }

    #if os(macOS)
        private var mac: some View {
            SharingLayout {
                SharingLead(
                    title: "Share this Mac",
                    subtitle: hostName == nil
                        ? "Pair with another device to view or control this screen."
                        : savedSettings?.fastConnect == true
                            ? "Start sharing now, or choose Remote Standby so your device can connect later."
                            : "Start here, then choose Connect on " + (hostName ?? "your device") + "."
                ) {
                    Button(action: share) {
                        Label(
                            hostName == nil ? "Show Code" : "Start Sharing",
                            systemImage: hostName == nil ? "qrcode" : "rectangle.on.rectangle")
                    }.buttonStyle(HorizonAction())
                    if savedSettings?.fastConnect == true {
                        Button("Remote Standby…", systemImage: "key", action: standby)
                            .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
                            .foregroundStyle(accent).padding(.horizontal, 15).frame(minHeight: 35)
                            .horizonGlass(interactive: true)
                            .help("Allow your paired device to start a session with a passphrase.")
                    } else {
                        Label("Direct and encrypted", systemImage: "lock.fill")
                            .foregroundStyle(.secondary).font(.callout).padding(.top, 3)
                    }
                }
            } detail: {
                VStack(alignment: .leading, spacing: 17) {
                    notice
                    if let savedSettings {
                        VStack(alignment: .leading, spacing: 9) {
                            heading("Paired device")
                            HorizonPanel {
                                Button(action: manage) {
                                    HStack(spacing: 12) {
                                        HorizonSymbol(symbol: deviceSymbol, color: accent, size: 38)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(hostName ?? "Your device").font(
                                                .system(size: 15, weight: .semibold)
                                            )
                                            .lineLimit(1).truncationMode(.middle)
                                            Text(
                                                savedSettings.display == nil
                                                    ? "Choose a display each time" : "Saved display"
                                            )
                                            .font(.callout).foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 4)
                                        Text("Manage Access").foregroundStyle(accent).fixedSize()
                                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(
                                            .secondary)
                                    }.frame(minHeight: 66).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if savedSettings.remote, let hostAddress {
                                    Divider().padding(.leading, 50)
                                    PrivateAddressRow(address: hostAddress).padding(.vertical, 9)
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            heading("First connection")
                            HorizonPanel {
                                tip("1.circle.fill", "Show a code on this Mac.")
                                Divider().padding(.leading, 32)
                                tip("2.circle.fill", "Choose Scan Mac Code on your other device.")
                                Divider().padding(.leading, 32)
                                tip("3.circle.fill", "Compare the digits and choose a display.")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        heading("Sharing settings")
                        HorizonPanel {
                            option("wifi", .blue, "Local network") {
                                if local {
                                    readyLabel
                                } else {
                                    Label(
                                        savedSettings?.remote == true ? "Nearby Wi-Fi only" : "Join Wi-Fi",
                                        systemImage: "exclamationmark.triangle.fill"
                                    ).foregroundStyle(.orange)
                                        .help("Keep Wi-Fi on nearby. First pairing needs the same local network.")
                                }
                            }
                            Divider().padding(.leading, 46)
                            option("keyboard", .indigo, "Keyboard and mouse") {
                                if ready {
                                    readyLabel
                                } else {
                                    Button("Review…", systemImage: "exclamationmark.triangle.fill", action: setup)
                                        .buttonStyle(.plain).foregroundStyle(.orange).fontWeight(.medium)
                                        .help("Allow Horizon in Accessibility to enable control.")
                                }
                            }
                            Divider().padding(.leading, 46)
                            option("rectangle.inset.filled", .teal, "Video quality") {
                                Picker("Video quality", selection: $quality) {
                                    ForEach(StreamQuality.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.labelsHidden().pickerStyle(.segmented).frame(width: 124)
                                    .help("1080p uses less bandwidth. 4K preserves more detail.")
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        Button(action: connect) {
                            HStack(spacing: 8) {
                                Image(systemName: "macbook").font(.title3)
                                Text(paired ? "Connect to saved Mac" : "Connect to another Mac").fontWeight(
                                    .medium)
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }.frame(minHeight: 34).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(accent)
                            .help(paired ? "Connect to your paired Mac" : "Scan a code shown by another Mac")
                        Spacer(minLength: 0)
                        if canRoute { Button("By IP…", action: remote) }
                        tools
                    }.padding(.leading, 3)
                }
            }
        }
        private var deviceSymbol: String {
            let value = hostName?.lowercased() ?? ""
            if value.contains("ipad") { return "ipad" }
            if value.contains("mac") { return "macbook" }
            return value.contains("phone") ? "iphone" : "rectangle.on.rectangle"
        }
        private func heading(_ text: String) -> some View {
            Text(text).font(.system(size: 17, weight: .semibold)).tracking(-0.2)
                .accessibilityAddTraits(.isHeader)
        }
        private var readyLabel: some View {
            Label("Ready", systemImage: "checkmark.circle.fill")
                .foregroundStyle(scheme == .dark ? Color(hz: 0x60D4A2) : Color(hz: 0x087752))
                .font(.system(size: 13, weight: .medium))
        }
        private func tip(_ symbol: String, _ note: String) -> some View {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.title2).foregroundStyle(accent)
                Text(note).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.frame(minHeight: 46)
        }
        private func option<Action: View>(
            _ symbol: String, _ color: Color, _ title: String, @ViewBuilder action: () -> Action
        ) -> some View {
            HStack(spacing: 12) {
                HorizonSymbol(symbol: symbol, color: color)
                Text(title).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 1)
                action().fixedSize()
            }.frame(minHeight: 59)
        }
    #else
        @Environment(\.verticalSizeClass) private var vertical
        @Environment(\.dynamicTypeSize) private var dynamic
        private var mobile: some View {
            GeometryReader { proxy in
                let landscape = vertical == .compact && !dynamic.isAccessibilitySize && proxy.size.width > 590
                let layout =
                    landscape ? AnyLayout(HStackLayout(spacing: 30)) : AnyLayout(VStackLayout(spacing: 12))
                let width = min(proxy.size.width - 44, landscape ? 800 : 445)
                let art = min(346, max(182, proxy.size.height * 0.44))
                ScrollView {
                    VStack(spacing: 0) {
                        HStack {
                            Image(systemName: "sun.horizon.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(accent, Color.orange).font(.title2.weight(.semibold))
                            Text("Horizon").font(.title2.bold()).tracking(-0.6)
                            Spacer()
                            tools
                        }.padding(.top, 5)
                        Spacer(minLength: 6)
                        layout {
                            VStack(spacing: 10) {
                                PairedDisplays().frame(maxWidth: landscape ? 250 : art)
                                Text(paired ? "Your Mac" : "Pair your Mac")
                                    .font(.largeTitle.bold()).tracking(-0.9).multilineTextAlignment(.center)
                                    .accessibilityAddTraits(.isHeader)
                                if paired {
                                    Text(
                                        canRoute
                                            ? "Keep Wi-Fi on nearby. Your Mac must be awake, unlocked and sharing or in Remote Standby."
                                            : "Join the same Wi-Fi. Choose Start Sharing or Remote Standby on your Mac."
                                    )
                                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true).lineSpacing(2).frame(
                                        maxWidth: 330)
                                }
                            }.frame(maxWidth: .infinity)
                            VStack(spacing: 18) {
                                notice
                                if !paired {
                                    VStack(alignment: .leading, spacing: 14) {
                                        step("wifi", "Join the same Wi-Fi as your Mac.")
                                        step("qrcode", "Open Horizon on your Mac and choose Show Code.")
                                        step(
                                            "checkmark.shield",
                                            "Scan the code and compare the digits on both devices.")
                                    }.padding(.vertical, 8).horizonEntrance(delay: 0.05)
                                } else if canRoute, let viewerAddress {
                                    HorizonPanel {
                                        PrivateAddressRow(address: viewerAddress).padding(.vertical, 13)
                                    }
                                    .padding(.vertical, 7)
                                }
                                if !local && !canRoute {
                                    Label("Connect to a local Wi-Fi network.", systemImage: "wifi.exclamationmark")
                                        .font(.callout).foregroundStyle(.orange)
                                }
                                VStack(spacing: 7) {
                                    Button(action: paired ? connect : scanAgain) {
                                        Label(
                                            paired ? "Connect" : "Scan Mac Code",
                                            systemImage: paired ? "display" : "qrcode.viewfinder")
                                    }.buttonStyle(HorizonAction()).horizonEntrance(delay: 0.1)
                                    if paired {
                                        ViewThatFits(in: .horizontal) {
                                            HStack(spacing: 20) { savedActions.fixedSize() }
                                            VStack(spacing: 2) { savedActions }
                                        }
                                    } else {
                                        Button("Pair Manually", action: manual).frame(minHeight: 44)
                                    }
                                }.font(.subheadline.weight(.semibold)).tint(accent)
                            }.frame(maxWidth: .infinity)
                        }
                        Spacer(minLength: 10)
                        Label("Direct and encrypted", systemImage: "lock.fill")
                            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.bottom, 12)
                    }.frame(width: max(0, width)).frame(minHeight: proxy.size.height).frame(maxWidth: .infinity)
                }.scrollBounceBehavior(.basedOnSize)
            }.background {
                ZStack {
                    HorizonStyle.background(scheme == .dark)
                    HorizonBackdrop().mask(
                        LinearGradient(
                            colors: [.white, .white, .clear],
                            startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7)))
                }.ignoresSafeArea()
            }
        }
        @ViewBuilder private var savedActions: some View {
            Button("Scan Mac Code", systemImage: "qrcode.viewfinder", action: scanAgain)
                .frame(minHeight: 44).accessibilityHint("Pair again when your Mac shows a code.")
            if canRoute {
                Button("Connect by IP", systemImage: "network", action: remote).frame(minHeight: 44)
                    .accessibilityHint("Requires a reachable private address.")
            }
        }
        private func step(_ symbol: String, _ text: String) -> some View {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(accent)
                    .frame(width: 30).accessibilityHidden(true)
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine)
        }
    #endif
}

struct PrivateAddressRow: View {
    let address: String
    @State private var explain = false
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "point.3.connected.trianglepath.dotted").font(.title3).foregroundStyle(.tint)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Horizon address").font(.headline)
                Text(address).font(.callout.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled).privacySensitive()
            }
            Spacer(minLength: 4)
            Button("About this address", systemImage: "info.circle") { explain = true }
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.tint)
                .frame(minWidth: 32, minHeight: 32)
                .popover(isPresented: $explain) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Private to this pair").font(.headline)
                        Text(
                            "Horizon uses this address to recognize your device on a local network or over nearby Wi-Fi. It stays the same when your IP changes. No address directory or relay is involved."
                        )
                        Text(
                            "Far apart? Both devices still need a reachable private network. This address only works inside Horizon."
                        ).foregroundStyle(.secondary)
                    }.frame(idealWidth: 288, maxWidth: 320).fixedSize(horizontal: false, vertical: true).padding()
                        .presentationCompactAdaptation(.popover)
                }
        }
    }
}
