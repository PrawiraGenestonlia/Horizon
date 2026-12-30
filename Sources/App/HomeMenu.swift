import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

enum HomePanel: String, Identifiable {
    #if os(macOS)
        case power = "Power & Startup"
        case desktop = "Screen Sharing"
        case health = "Alerts & Sharing"
        #if HORIZON_APP_STORE
            case savedDevices = "Saved Devices"
        #endif
    #else
        case health = "Widget & Reminders"
    #endif
    case connection = "Advanced"
    case privacy = "Privacy & History"
    case help = "Help & About"
    var id: Self { self }
}

/// Direct actions, with no intervening category browser.
struct HomeMenu: View {
    let open: (HomePanel) -> Void
    var compact = true
    #if os(macOS)
        var hosting = true
    #endif

    var body: some View {
        Menu {
            Button(HomePanel.connection.rawValue, systemImage: "slider.horizontal.3") { open(.connection) }
            #if os(macOS) && HORIZON_APP_STORE
                if !hosting {
                    Button("Saved Devices…", systemImage: "lock.iphone") { open(.savedDevices) }
                }
            #endif
            Button(HomePanel.privacy.rawValue, systemImage: "hand.raised") { open(.privacy) }
            Button(HomePanel.help.rawValue, systemImage: "questionmark.circle") { open(.help) }
        } label: {
            if compact {
                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "ellipsis.circle").font(.system(size: 15, weight: .medium)).frame(width: 21)
                    Text("More").font(.body.weight(.medium))
                    Spacer()
                }.padding(.horizontal, 10).frame(minHeight: 38).contentShape(Rectangle())
            }
        }
        .menuIndicator(.hidden)
        #if os(macOS)
            .menuStyle(.borderlessButton)
        #endif
        .accessibilityLabel("More").help("More")
    }
}

struct HomePanelSheet: View {
    let devices: [TrustedDevice]
    let local: Bool
    let demo: (() -> Void)?
    var diagnose: (() -> Void)? = nil
    var test: ((TrustedDevice, Bool) -> Void)? = nil
    #if os(iOS)
        @State private var inspecting: TrustedDevice?
        @State private var selectedID: String?
        @State private var nextTest: (TrustedDevice, Bool)?
        private var hosts: [TrustedDevice] { devices.filter { !$0.isViewer } }
        private var selectedMac: TrustedDevice? {
            hosts.first(where: { $0.id == selectedID }) ?? hosts.first
        }
    #endif
    @Environment(\.dismiss) private var dismiss
    let topic: HomePanel
    @AppStorage(ActivityLog.setting) private var enabled = false
    @State private var entries = ActivityLog.entries
    @State private var debugging = false
    #if os(macOS)
        @State private var setupControl = false
        @State private var inputReady = MacControlAccess.current == .ready
        @Bindable private var watch = ServerWatch.shared
        @Bindable private var checks = Watchlist.shared
        @Bindable private var task = TaskWatch.shared
        @State private var asking = false
    #endif

    init(
        devices: [TrustedDevice], local: Bool, topic: HomePanel, demo: (() -> Void)? = nil,
        diagnose: (() -> Void)? = nil, test: ((TrustedDevice, Bool) -> Void)? = nil
    ) {
        self.devices = devices
        self.local = local
        self.topic = topic
        self.demo = demo
        self.diagnose = diagnose
        self.test = test
    }

    var body: some View {
        #if os(macOS)
            VStack(spacing: 0) {
                HStack {
                    Text(topic.rawValue).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).horizonProminent()
                }.padding(.horizontal, 20).padding(.vertical, 15)
                Divider()
                if topic == .power {
                    HorizonScroll {
                        VStack(alignment: .leading, spacing: 20) {
                            MacIdentity(name: LocalDevice.computerName) {
                                let power = PluggedInAwake.shared
                                Text(power.enabled || power.temporary ? power.summary : "Keep awake is off")
                                    .font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
                            }
                            Divider()
                            PowerControls()
                        }.padding(22)
                    }.scrollBounceBehavior(.basedOnSize)
                } else {
                    NavigationStack { content }
                }
            }.frame(width: 500, height: min(476, (NSScreen.main?.visibleFrame.height ?? 768) - 85))
                .background(HorizonStyle.canvas).horizonTheme()
        #else
            NavigationStack {
                content.navigationTitle(topic.rawValue).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }.horizonTheme()
                .sheet(
                    item: $inspecting,
                    onDismiss: {
                        if let (device, desktop) = nextTest {
                            nextTest = nil
                            test?(device, desktop)
                        }
                    },
                    content: { device in
                        CellularCheck(
                            device: device,
                            monitor: {
                                nextTest = (device, false)
                                inspecting = nil
                            },
                            desktop: {
                                nextTest = (device, true)
                                inspecting = nil
                            })
                    })
        #endif
    }

    private var content: some View {
        Form {
            switch topic {
            #if os(macOS)
                case .power: EmptyView()  // Power has its own compact summary above.
                case .desktop:
                    sharingSettings
                #if HORIZON_APP_STORE
                    case .savedDevices:
                        StoreSavedDevices()
                #endif
            #endif
            case .connection:
                #if os(macOS)
                    sharingSettings
                    alerts
                    if let diagnose {
                        Section("Troubleshooting") {
                            Button("Run diagnostics", systemImage: "stethoscope", action: diagnose)
                        }
                    }
                #else
                    Section {
                        NavigationLink {
                            Form { PhoneHealthSettings() }.horizonForm().navigationTitle("Widget & reminders")
                        } label: {
                            Label("Widget & reminders", systemImage: "rectangle.3.group")
                        }
                    }
                #endif
                ConnectionSettings()
                #if os(iOS)
                    Section {
                        if let selectedMac {
                            if hosts.count > 1 {
                                Picker(
                                    "Mac", selection: Binding(get: { selectedMac.id }, set: { selectedID = $0 })
                                ) {
                                    ForEach(hosts) { device in Text(device.title).tag(device.id) }
                                }.privacySensitive()
                            }
                            if InternetDiscovery.canFindHost(selectedMac.key) {
                                Button("Run diagnostics", systemImage: "stethoscope") { inspecting = selectedMac }
                                    .disabled(CellularHistory.shared.busy != nil)
                                Text(
                                    "Checks the direct route to this Mac using a little cellular data. Your screen stays private."
                                ).font(.footnote)
                            } else {
                                Label(
                                    "This Mac only accepts local connections. Pair again on the same Wi-Fi to set up access away from home.",
                                    systemImage: "wifi")
                            }
                        } else {
                            Text("Pair a Mac to check its connection.")
                        }
                    } header: {
                        Text("Diagnostics")
                    }
                #endif
            case .health:
                #if os(iOS)
                    PhoneHealthSettings()
                #else
                    alerts
                #endif
            case .privacy:
                privacy
            case .help:
                support
            }
        }.formStyle(.grouped).horizonForm()
    }

    #if os(macOS)
        @ViewBuilder private var sharingSettings: some View {
            Section("Screen sharing") {
                LabeledContent("Keyboard and mouse") {
                    if inputReady {
                        Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(
                            HorizonStyle.success)
                    } else {
                        Button("Enable Control…") { setupControl = true }
                    }
                }.sheet(
                    isPresented: $setupControl,
                    onDismiss: { inputReady = MacControlAccess.current == .ready },
                    content: { ControlSetup() })
            }
            VideoPreferences()
        }

        @ViewBuilder private var alerts: some View {
            Section {
                Toggle(
                    "Send notifications",
                    isOn: Binding(
                        get: { watch.notifications },
                        set: { on in
                            asking = true
                            Task {
                                await watch.enableNotifications(on)
                                asking = false
                            }
                        })
                ).disabled(asking)
                if let issue = watch.permissionIssue { Text(issue).foregroundStyle(HorizonStyle.warning) }
                if watch.notifications {
                    Toggle("App or service stops or recovers", isOn: $checks.notify)
                    Toggle("Task ends or needs input", isOn: $task.notify)
                    Picker("Sustained network traffic", selection: $watch.trafficLimit) {
                        Text("Off").tag(0)
                        ForEach([1, 5, 10, 25, 50, 100], id: \.self) { Text("\($0) MB/s").tag($0) }
                    }
                }
            } header: {
                Text("Alerts on this Mac")
            } footer: {
                Text("Get alerts about heat, low storage, power and network issues while Horizon runs.")
            }.task { await watch.refreshPermission() }
            Section {
                Toggle("App and service counts", isOn: $checks.share)
                Toggle("Task status", isOn: $task.sharing)
                if task.sharing && task.canRequestPhoneAlerts {
                    Toggle("Allow one-time task alerts on iPhone", isOn: $task.phoneAlerts)
                    Text("A phone in Monitor can request an alert for this task. The delivery service and Apple receive a notification token and timing. No task details are included.").font(.callout)
                }
            } header: {
                Text("Share with approved devices")
            } footer: {
                Text(
                    "Totals exclude names. To show app checks by name, go to Devices → Device Settings → Health & power. Commands and task output stay on this Mac."
                )
            }
            #if HORIZON_APP_STORE
                .disabled(!MacSubscription.shared.showsDashboard)
            #endif
        }
    #endif

    @ViewBuilder private var privacy: some View {
        Section("Privacy") {
            NavigationLink {
                PrivacyPolicy()
            } label: {
                Label("Privacy Policy", systemImage: "hand.raised")
            }
            Label("End-to-end encrypted", systemImage: "lock.shield")
        }
        #if os(macOS)
            TrendPreferences()
            Section {
                Toggle("Keep the last 30 task changes", isOn: $task.retainHistory)
            } footer: {
                Text("Stores times and outcomes on this Mac. Turning this off clears the history.")
            }
        #else
            CheckInHistoryPreference()
        #endif
        Section {
            Toggle("Keep recent activity on this device", isOn: $enabled)
                .onChange(of: enabled) {
                    if !enabled {
                        ActivityLog.clear()
                        entries = []
                    }
                }
            if enabled {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(devices.first { $0.id == entry.tag }?.title ?? "Former device").bold()
                        Text(entry.date, format: .dateTime.month().day().hour().minute())
                        Text(
                            [
                                "\(entry.seconds)s", entry.controlled ? "Control" : "View only",
                                entry.sound ? "Audio" : nil, entry.voice ? "Voice allowed" : nil,
                            ]
                            .compactMap { $0 }.joined(separator: " · ")
                        ).foregroundStyle(HorizonStyle.secondaryText)
                    }
                }
                Button("Clear Activity", role: .destructive) {
                    ActivityLog.clear()
                    entries = []
                }.disabled(entries.isEmpty)
            }
        } footer: {
            Text(
                "Keep up to 30 completed sessions with trusted devices, including time, duration, connection type and permissions. Turning this off clears the list."
            )
        }
    }

    @ViewBuilder private var support: some View {
        Section("Help") {
            ConnectionHelp(paired: !devices.isEmpty, state: .idle)
        }
        Section("Support") {
            if let web = InternetDiscovery.privacyURL?.deletingLastPathComponent() {
                Link("Help centre", destination: web.appendingPathComponent("help"))
            }
            if let address = URL(string: "https://github.com/PrawiraGenestonlia/Horizon/issues") {
                Link("Ask on GitHub (public)", destination: address)
            }
            if let address = URL(string: "https://github.com/PrawiraGenestonlia/Horizon/security/advisories/new") {
                Link("Report a security issue privately", destination: address)
            }
            DisclosureGroup("Review support summary") {
                Text(
                    "Select only what you want to share. Keep screenshots, device names, pairing codes and passwords private."
                )
                .font(.callout).foregroundStyle(.secondary)
                #if os(macOS)
                    let platform = SupportSummary.Platform.macOS
                #else
                    let platform = SupportSummary.Platform.iOS
                #endif
                Text(
                    verbatim: SupportSummary.report(
                        platform, state: .idle, local: local, tunnel: !Nearby.tunnelAddresses.isEmpty,
                        paired: !devices.isEmpty, discovery: InternetDiscovery.configured,
                        fallback: FallbackOffer.enabled)
                )
                .font(.callout.monospaced()).textSelection(.enabled)
            }
        }
        Section {
            DisclosureGroup("Technical details") {
                DisclosureGroup("How encryption works") {
                    Text(
                        "TLS 1.3 protects traffic between verified devices. X-Wing combines X25519 and ML-KEM-768 to establish fresh keys for the session. Device certificates still use classical signatures. A viewer can record what you share."
                    )
                }
                if !devices.isEmpty {
                    DisclosureGroup("Device identities") {
                        ForEach(devices) { device in
                            VStack(alignment: .leading) {
                                Text(device.title).font(.headline)
                                Text(device.peer).font(.caption.monospaced()).textSelection(.enabled)
                                    .privacySensitive()
                                if let address = device.key.privateAddress {
                                    PrivateAddressRow(address: address)
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                LabeledContent(
                    "Version",
                    value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                        as? String
                        ?? "Development")
                Text(
                    "Install the same app version on both devices. If a connection stops working after an update, check Local Network access on both devices and review screen and control permissions on the Mac."
                )
                if let demo {
                    DisclosureGroup("Debugging", isExpanded: $debugging) {
                        LabeledContent("Local network", value: local ? "Available" : "Unavailable")
                        Text(
                            "Test 1080p playback with generated video and a sound meter. No camera, microphone or screen capture is used."
                        )
                        Button("Try Local Demo", systemImage: "play.circle") {
                            dismiss()
                            demo()
                        }
                    }
                }
            }
        }
    }
}
#if os(macOS)
    struct PanelButton: View {
        let topic: HomePanel
        let title: String
        var bordered = false
        @State private var showing = false
        var body: some View {
            Group {
                if bordered {
                    Button(title) { showing = true }.buttonStyle(.bordered)
                } else {
                    Button(title, systemImage: "chevron.right.circle") { showing = true }.horizonLink()
                }
            }
                .sheet(isPresented: $showing) {
                    HomePanelSheet(
                        devices: HomeServer.shared.devices, local: !Nearby.pairingAddresses.isEmpty, topic: topic)
                }
        }
    }
#endif
