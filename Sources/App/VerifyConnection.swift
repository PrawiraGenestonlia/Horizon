import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct VerifyConnection: View {
    let host, saved: Bool
    let digits, mac, viewer: String
    @Binding var remember: Bool
    @Binding var wholeScreen: Bool
    @Binding var sound: Bool
    @Binding var input: Bool
    let selecting: Bool
    let selectionError: String?
    let reject: () -> Void
    let approve: (PairSource) -> Void
    #if os(macOS)
        @State private var source: PairSource =
            DisplayPicker.supportsWorkspace && NSScreen.screens.isEmpty ? .workspace : .display
    #else
        @State private var source = PairSource.display
    #endif
    @State private var details = false
    @State private var moreOptions = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
        @State private var setup = false
        @State private var desktopSource: PairSource =
            DisplayPicker.supportsWorkspace && NSScreen.screens.isEmpty ? .workspace : .display
        @State private var ready = MacControlAccess.current == .ready
        private func refreshInputAccess() {
            let access = MacControlAccess.current
            ready = access == .ready
            input = access.reviewedControl(requested: input, saved: false, desktop: source == .display || source == .workspace)
        }
    #endif

    var body: some View {
        HorizonScroll {
            VStack(spacing: 12) {
                if host {
                    BrandMark(size: 44)
                } else {
                    DevicePortrait(.pair, reveal: true).frame(maxWidth: 180)
                }
                Text("Compare the codes")
                    .font(.title.bold()).foregroundStyle(HorizonStyle.text).accessibilityAddTraits(.isHeader)
                HStack(spacing: 12) {
                    codeGroup(String(digits.prefix(3)))
                    codeGroup(String(digits.suffix(3)))
                }.padding(.vertical, 8).accessibilityElement(children: .ignore)
                    .accessibilityLabel(digits.map(String.init).joined(separator: " ")).privacySensitive()
                Text(
                    host
                        ? "Only continue if the same six digits appear on both devices."
                        : "Compare these digits with the ones on your Mac. Cancel if they differ."
                )
                .multilineTextAlignment(.center).foregroundStyle(HorizonStyle.secondaryText)
                #if os(macOS)
                    if host {
                        options
                        if let selectionError {
                            Text(selectionError).foregroundStyle(HorizonStyle.warning).font(.callout)
                        }
                        Button {
                            approve(source)
                        } label: {
                            Label(
                                actionTitle,
                                systemImage: source == .monitor
                                    ? "waveform.path.ecg"
                                    : source == .window
                                        ? "macwindow" : source == .workspace ? "iphone" : "display")
                        }.buttonStyle(HorizonAction()).disabled(selecting)
                        Button("Codes Don’t Match", role: .cancel, action: reject)
                            .buttonStyle(.borderless).controlSize(.large)
                    } else {
                        waiting
                    }
                #else
                    waiting
                #endif
                DisclosureGroup("Device fingerprints", isExpanded: $details) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mac fingerprint").bold()
                        Text(mac)
                        Text("Viewer fingerprint").bold()
                        Text(viewer)
                    }.font(.caption.monospaced()).textSelection(.enabled).privacySensitive().padding(.vertical, 6)
                }.foregroundStyle(HorizonStyle.secondaryText)
            }.frame(maxWidth: 474).padding(20).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
    }
    #if os(macOS)
        private var actionTitle: String {
            if selecting { return "Waiting for your selection…" }
            if saved { return "Codes Match · Choose What to Share…" }
            switch source {
            case .monitor: return "Codes Match · Pair for Monitor"
            case .display: return remember ? "Codes Match · Pair & Choose Screen…" : "Codes Match · Choose Screen…"
            case .window: return remember ? "Codes Match · Pair & Choose Window…" : "Codes Match · Choose Window…"
            case .workspace: return remember ? "Codes Match · Pair Devices" : "Codes Match · Start Workspace"
            }
        }

        @ViewBuilder private var sourcePicker: some View {
            let monitoring = Binding(
                get: { source == .monitor },
                set: { only in
                    if only && source != .monitor { desktopSource = source }
                    source = only ? .monitor : desktopSource
                })
            Picker("Device access", selection: monitoring) {
                Text("Monitor only").tag(true)
                Text(
                    remember && wholeScreen && (source == .monitor ? desktopSource : source) != .window
                        ? "Monitor & desktop" : "Desktop"
                ).tag(false)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .accessibilityLabel("Device access")
            if source == .monitor {
                Text(
                    "Check health and network activity with Face ID or Touch ID, even while this Mac is locked. Your screen stays private."
                )
                .foregroundStyle(HorizonStyle.secondaryText)
            } else {
                HStack(spacing: 16) {
                    Label(
                        "Share",
                        systemImage: source == .window ? "macwindow" : source == .workspace ? "iphone" : "display")
                    Spacer()
                    Picker("Share", selection: $source) {
                        Text("Screen").tag(PairSource.display)
                        if DisplayPicker.supportsWorkspace {
                            Text("Phone Workspace").tag(PairSource.workspace)
                        }
                        Text("One window").tag(PairSource.window)
                    }.labelsHidden().fixedSize().controlSize(.large)
                }
                if source == .workspace {
                    Text("A separate display for your phone. No physical monitor or Mac audio needed.")
                } else if source == .window {
                    Text("Choose a window each time. Tall windows fit a portrait phone. Audio and control stay off.")
                }
            }
        }

        @ViewBuilder private var access: some View {
            if !ready {
                HStack {
                    Label("View only", systemImage: "eye")
                    Spacer()
                    Button("Check Mac Access…", systemImage: "keyboard") { setup = true }
                }
            } else {
                setting("Allow keyboard and mouse", isOn: $input)
                if input {
                    Text(controlExplanation).foregroundStyle(HorizonStyle.secondaryText).font(.callout)
                }
            }
        }

        private var controlExplanation: String {
            if !remember { return "This device can type, run actions and change files across this Mac for this session." }
            #if HORIZON_APP_STORE
                return "This device can type and change files across this Mac now and on future connections. Locking the Mac pauses desktop access."
            #else
                if wholeScreen && !saved {
                    return "This device can type and change files across this Mac. A paired iPhone can also request an unlock with Face ID or Touch ID and your Mac password."
                }
                return "This device can type, run actions and change files across this Mac, now and on future connections."
            #endif
        }

        private var options: some View {
            HorizonPanel {
                VStack(alignment: .leading, spacing: 11) {
                    if !saved {
                        sourcePicker
                            .fixedSize(horizontal: false, vertical: true)
                        Divider()
                    }
                    if source == .monitor && !saved {
                        Label(
                            "Both devices save this pairing. Pair again on this Mac to add desktop access.",
                            systemImage: "checkmark.shield"
                        )
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    } else {
                        if source != .window { access }
                        if saved { setting("Quick Connect", isOn: $remember) }
                        Label(
                            !remember
                                ? "Use once. No new access will be saved."
                                : wholeScreen && source != .window
                                    ? "Face ID or Touch ID lets this device reopen the screen while unlocked and check health and network activity even when locked."
                                    : "Both devices will remember this pairing. Choose what to share each time.",
                            systemImage: remember ? "checkmark.shield" : "clock"
                        ).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        if !saved || source == .display || (source == .workspace && remember) {
                            DisclosureGroup(
                                sound && source == .display ? "Pairing options · Mac audio on" : "Pairing options",
                                isExpanded: $moreOptions
                            ) {
                                VStack(spacing: 10) {
                                    if !saved { setting("Remember both devices", isOn: $remember) }
                                    if source == .display { setting("Share Mac audio", isOn: $sound) }
                                    if remember && source != .window {
                                        setting(
                                            source == .workspace ? "Reuse Phone Workspace" : "Reuse this screen",
                                            isOn: $wholeScreen)
                                    }
                                }.padding(.top, 8)
                            }
                        }
                    }
                }.toggleStyle(.switch).padding(.vertical, 13)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: remember)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: source)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: input)
            }.disabled(selecting)
                .onChange(of: source) { _, _ in
                    // A previously hidden choice must never silently reactivate.
                    input = false
                    sound = false
                    moreOptions = false
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
                    _ in refreshInputAccess()
                }
                .sheet(isPresented: $setup, onDismiss: refreshInputAccess) {
                    ControlSetup(context: .pairing)
                }
        }
    #endif

    private func codeGroup(_ digits: String) -> some View {
        Text(digits).font(.system(size: 40, weight: .semibold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
            .foregroundStyle(HorizonStyle.text)
    }
    private func setting(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            Text(title)
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn).labelsHidden().accessibilityLabel(title)
        }
    }
    private var waiting: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Continue on your Mac").font(.headline).foregroundStyle(HorizonStyle.text)
        }.padding(.vertical, 10)
    }
}
