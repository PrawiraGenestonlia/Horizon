#if os(macOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    private struct AccessOption: View {
        let title: String
        let icon: String
        @Binding var on: Bool
        var detail: String? = nil

        var body: some View {
            Toggle(isOn: $on) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: icon).frame(width: 22).foregroundStyle(HorizonStyle.secondaryText)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).fontWeight(.medium)
                        if let detail {
                            Text(detail).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 12)
            }.toggleStyle(.switch).frame(minHeight: 32)
                .accessibilityLabel(Text(title))
                .accessibilityHint(Text(detail ?? ""))
        }
    }

    struct RememberViewer: View {
        @Environment(\.dismiss) private var dismiss
        let device, fingerprint: String
        let saved: Bool
        let display: UUID?
        let desktop: Bool
        @State private var inputAccess = MacControlAccess.current
        @State private var showingControlSetup = false
        private var canControl: Bool { desktop && inputAccess == .ready }
        private func refreshInputAccess() {
            inputAccess = .current
            draft.control = inputAccess.reviewedControl(
                requested: draft.control, saved: original.control, desktop: desktop)
        }
        private let consent: ControlConsent?
        private var applying: Bool { consent != nil && draft.fastConnect && draft.control }
        private var saveTitle: String {
            if consent == nil { return "Save" }
            if applying && consent?.wasActive == false { return "Save & Enable Control" }
            if !applying && consent?.wasActive == true && consent?.wasSaved == true {
                return "Save & Revoke Control"
            }
            return "Save Changes"
        }
        let save: (ViewerSettings) -> Bool
        let remove: () -> Bool
        @State private var failure: String?
        @State private var draft: ViewerSettings
        private let remoteAvailable: Bool
        private let originalDisplay: UUID?
        private let hasBackup: Bool
        private let original: ViewerSettings
        @State private var confirmRemoval = false
        private var losses: [String] {
            let after = draft.normalized()
            var list: [String] = []
            if original.display != nil && after.display == nil { list.append("saved display") }
            if original.control && !after.control { list.append("keyboard and mouse") }
            if hasBackup && (!after.control || clearingKey) { list.append("backup display") }
            if original.voice && !after.voice { list.append("microphone") }
            if original.sound && !after.sound { list.append("Mac audio") }
            if remoteAvailable && !after.remote { list.append("access away from this Mac") }
            if clearingKey { list.append("biometric approval") }
            return list
        }
        @State private var options: DevicePermissions?
        private let originalOptions: DevicePermissions?
        private let managed: TrustedDevice?
        private let perform: ((StartScreen.Action) -> Void)?
        private let enabled: Bool
        private func commit() {
            if options != nil && !StandbyAccess.unlocked {
                failure = "Unlock this Mac before changing permissions."
                return
            }
            if save(draft.normalized()) {
                if let options {
                    let pair = try? PairSecret.restore(host: true, peer: fingerprint)
                    options.apply(
                        to: pair?.1.statusApproval, enabled: enabled && pair?.1.remoteAccessOn == true,
                        control: draft.normalized().control, access: HostConsole.access)
                    if clearingKey {
                        HealthSharing.allow(options.grant, enabled: false)
                        UserDefaults.standard.removeObject(forKey: PowerAction.preference(options.grant))
                    }
                }
                dismiss()
            } else {
                failure = "Changes weren’t saved. Check Keychain, keyboard and mouse access and your selected display."
            }
        }
        private let hasBiometricGrant: Bool
        init(
            device: String, fingerprint: String, saved: Bool, display: UUID?, desktop: Bool,
            consent: ControlConsent? = nil, hasBiometricGrant: Bool = false,
            hasBackup: Bool = false, approval: UUID? = nil, enabled: Bool = false,
            managed: TrustedDevice? = nil, perform: ((StartScreen.Action) -> Void)? = nil,
            save: @escaping (ViewerSettings) -> Bool, remove: @escaping () -> Bool, draft: ViewerSettings
        ) {
            self.device = device
            self.fingerprint = fingerprint
            self.saved = saved
            self.display = display
            self.desktop = desktop
            self.consent = consent
            self.enabled = enabled
            let permissions = approval.map(DevicePermissions.init)
            originalOptions = permissions
            _options = State(initialValue: permissions)
            self.managed = managed
            self.perform = perform
            self.original = draft
            self.originalDisplay = draft.display
            self.hasBackup = hasBackup
            self.hasBiometricGrant = hasBiometricGrant
            self.save = save
            self.remove = remove
            self.remoteAvailable = draft.remote
            _draft = State(initialValue: draft)
        }
        @State private var confirmForget = false
        @State private var capture = CGPreflightScreenCaptureAccess()
        @State private var rename = false
        @State private var details = false
        private var defaultDisplay: Binding<Bool> {
            Binding(get: { draft.display != nil }, set: { draft.display = $0 ? display : nil })
        }
        private var summary: String {
            if !draft.fastConnect {
                return "Compare codes each time. Review what will be removed below."
            }
            if consent != nil {
                return "Keyboard and mouse changes apply now and next time. Other changes apply on reconnect."
            }
            return "Choose what this device can do when it connects."
        }

        private var controlDetail: String? {
            guard desktop else { return "Share a display to allow clicks and typing." }
            guard canControl else {
                return draft.control
                    ? "Saved for this device. macOS is blocking clicks and typing."
                    : "macOS must allow control before you can enable this switch."
            }
            return draft.control
                ? "Can type and edit files across displays. Transfers still need approval."
                : "View only. Turn on and save to let this device click and type."
        }
        private var displayDetail: String? {
            if draft.display != nil {
                return "Reconnect with Face ID or Touch ID while this Mac is awake and unlocked."
            }
            return display == nil ? "Choose a display while sharing to remember it here." : nil
        }

        private var clearingKey: Bool {
            hasBiometricGrant
                && (!draft.fastConnect || draft.display != originalDisplay || draft.remote != remoteAvailable)
        }

        private var permissions: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessOption(
                    title: "Keyboard & mouse", icon: "keyboard", on: $draft.control, detail: controlDetail
                )
                .disabled(!canControl && !draft.control)
                if desktop && !canControl {
                    Button("Check Mac Access…") { showingControlSetup = true }
                        .padding(.leading, 32)
                }
                Divider().padding(.leading, 32)
                AccessOption(title: "Remember display", icon: "display", on: defaultDisplay, detail: displayDetail)
                    .disabled(display == nil && draft.display == nil)
                    .help(displayName(display) ?? "Select a display while sharing.")
                if draft.display != nil && !capture {
                    Button("Allow Screen Recording to use this display…") {
                        capture = CGRequestScreenCaptureAccess()
                    }
                    .padding(.leading, 32)
                }
                Divider().padding(.leading, 32)
                AccessOption(title: "Mac audio", icon: "speaker.wave.2", on: $draft.sound)
                #if !HORIZON_APP_STORE
                    Divider().padding(.leading, 32)
                    AccessOption(
                        title: "Push to talk", icon: "mic", on: $draft.voice,
                        detail: draft.voice ? "Starts muted. Other apps can use Horizon Microphone." : nil)
                #endif
                if clearingKey {
                    Label("Saving removes your biometric approval.", systemImage: "key")
                        .foregroundStyle(HorizonStyle.warning)
                }
            }
        }

        private func sectionTitle(_ title: String) -> some View {
            Text(title).font(DashboardText.section).foregroundStyle(HorizonStyle.text)
                .accessibilityAddTraits(.isHeader)
        }

        private var desktopSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Desktop")
                VStack(alignment: .leading, spacing: 10) {
                    AccessOption(title: "Quick Connect", icon: "bolt.fill", on: $draft.fastConnect)
                        .help("Skip comparing codes with this paired device.")
                    if draft.fastConnect {
                        Divider().padding(.leading, 32)
                        permissions
                    }
                }.padding(14).background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
            }
        }

        private func healthSection(_ binding: Binding<DevicePermissions>) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Health & power")
                if clearingKey {
                    Label(
                        "Saving these desktop changes will remove biometric access. Reconnect to set up monitoring again.",
                        systemImage: "exclamationmark.triangle"
                    ).foregroundStyle(HorizonStyle.warning).fixedSize(horizontal: false, vertical: true)
                } else {
                    MonitoringOptions(
                        options: binding, enabled: enabled, control: draft.fastConnect && draft.control,
                        savedDesktop: draft.display != nil && consent == nil)
                }
            }
        }

        private func run(_ action: StartScreen.Action) {
            perform?(action)
            dismiss()
        }

        private func deviceActions(_ viewer: TrustedDevice) -> some View {
            let edited = original != draft || options != originalOptions
            return Menu("Actions") {
                if edited {
                    Text("Save or cancel your changes first.")
                } else {
                    if viewer.key.remoteAccessOn {
                        Button("Pause Connections", systemImage: "pause.circle") { run(.availability) }
                    } else if viewer.key.hasBiometricGrant {
                        Button(viewer.healthOnly ? "Resume Live Monitoring" : "Resume Connections",
                               systemImage: "play.circle") { run(.availability) }
                    }
                    if !viewer.healthOnly {
                        Button("Choose What to Share…", systemImage: "macwindow") { run(.chooseSource) }
                    }
                    if viewer.canManageBackup {
                        Button("Backup Display…", systemImage: "display.2") { run(.backup) }
                    }
                    if viewer.canChooseWorkspace {
                        Button("Replace Display with Phone Workspace…", systemImage: "iphone") { run(.workspace) }
                    }
                    Button(viewer.favorite ? "Remove Favorite" : "Add Favorite", systemImage: "star") {
                        UserDefaults.standard.set(!viewer.favorite, forKey: "favorite." + viewer.id)
                        run(.refresh)
                    }
                }
            }.fixedSize().accessibilityLabel("Device actions")
        }

        private var advancedOptions: some View {
            DisclosureGroup("Advanced", isExpanded: $details) {
                VStack(alignment: .leading, spacing: 8) {
                    if draft.fastConnect && !draft.monitorOnly {
                        HStack {
                            Text("Desktop preset").fontWeight(.medium)
                            Spacer()
                            Menu {
                                Button("View only") {
                                    draft.control = false
                                    draft.voice = false
                                    draft.sound = false
                                }
                                Button("View with audio") {
                                    draft.control = false
                                    draft.voice = false
                                    draft.sound = true
                                }
                                Button("Keyboard and mouse") {
                                    draft.control = true
                                    draft.voice = false
                                    draft.sound = false
                                }.disabled(!canControl)
                            } label: {
                                Text(
                                    draft.voice || (draft.sound && draft.control)
                                        ? "Custom"
                                        : draft.control
                                            ? "Keyboard and mouse"
                                            : draft.sound ? "View with audio" : "View only")
                            }.fixedSize().accessibilityLabel("Access preset")
                        }
                    }
                    Text(
                        "Quick Connect skips comparing codes. Both devices still verify each other."
                    )
                    if !remoteAvailable {
                        Text(
                            "This pairing needs the same Wi-Fi. Pair again to reconnect from farther away."
                        )
                    }
                    Text("Device fingerprint").fontWeight(.semibold)
                    Text(fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                        .privacySensitive()
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(
                        .top, 6)
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    if device.localizedCaseInsensitiveContains("iPhone") {
                        DevicePortrait(.phone).frame(width: 26)
                    } else if device.localizedCaseInsensitiveContains("Mac") {
                        DevicePortrait(mac: device).frame(width: 66)
                    } else {
                        HorizonSymbol(symbol: "person.crop.circle.badge.checkmark", size: 42)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Device settings").font(.subheadline).foregroundStyle(HorizonStyle.secondaryText)
                        if rename {
                            TextField("Name", text: $draft.name, prompt: Text(device)).onSubmit { rename = false }
                        } else {
                            Text(
                                DeviceLabel.display(
                                    custom: draft.name, learned: device, fallback: "Viewer", legacyViewer: true)
                            ).font(.title2.bold())
                                .lineLimit(2).privacySensitive()
                        }
                    }
                    Spacer()
                    Button(rename ? "Done" : "Rename", systemImage: rename ? "checkmark" : "pencil") {
                        rename.toggle()
                    }
                    .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
                }
                HorizonScroll {
                    VStack(alignment: .leading, spacing: 20) {
                        if managed == nil {
                            Text(summary).foregroundStyle(HorizonStyle.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let consent {
                            Text("This session").font(.headline)
                            Label(
                                consent.wasActive
                                    ? "Control paused for editing. Cancel resumes it if the same display is still available."
                                    : "View only. Cancel leaves control off.", systemImage: "pause.circle"
                            )
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        if consent != nil { Text("Next time").font(.headline) }
                        if !losses.isEmpty {
                            Label(
                                "Saving removes " + losses.formatted(.list(type: .and)) + ".",
                                systemImage: "minus.circle"
                            )
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        if !draft.monitorOnly { desktopSection }
                        if let binding = Binding($options) {
                            healthSection(binding)
                        } else if managed != nil {
                            VStack(alignment: .leading, spacing: 8) {
                                sectionTitle("Health & power")
                                Text("Finish pairing with Face ID or Touch ID to manage monitoring access.")
                                    .foregroundStyle(HorizonStyle.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if draft.monitorOnly {
                            Label("Monitor only. Pair again to add desktop access.", systemImage: "lock.fill")
                                .foregroundStyle(HorizonStyle.secondaryText)
                        }
                        advancedOptions
                    }.padding(2)
                }.scrollBounceBehavior(.basedOnSize)
                Divider()
                HStack {
                    if let managed { deviceActions(managed) }
                    if saved {
                        Button("Forget Device…", role: .destructive) { confirmForget = true }
                            .confirmationDialog(
                                "Forget this viewer and end any connection?", isPresented: $confirmForget,
                                titleVisibility: .visible
                            ) {
                                Button("Forget Device", role: .destructive) {
                                    if remove() {
                                        dismiss()
                                    } else {
                                        failure = "Couldn’t forget this device. Unlock Keychain and try again."
                                    }
                                }
                            }
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(saveTitle) {
                        if clearingKey || (original.fastConnect && !draft.fastConnect) {
                            confirmRemoval = true
                        } else {
                            commit()
                        }
                    }.horizonProminent()
                }.controlSize(.large)
            }.padding(22).frame(width: 536, height: min(managed == nil ? 570 : 660, (NSScreen.main?.visibleFrame.height ?? 768) - 85))
                .confirmationDialog("Remove saved access?", isPresented: $confirmRemoval) {
                    Button("Remove and Save", role: .destructive) { commit() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(
                        "Remove " + losses.formatted(.list(type: .and))
                            + "? You may need to pair again or approve biometric access again.")
                }
                .alert(
                    "Check access",
                    isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
                ) {
                    Button("OK") { failure = nil }
                } message: {
                    Text(failure ?? "")
                }
                .background(HorizonBackdrop())
                .sheet(isPresented: $showingControlSetup, onDismiss: refreshInputAccess) {
                    ControlSetup(context: .device)
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
                    _ in
                    capture = CGPreflightScreenCaptureAccess()
                    refreshInputAccess()
                }
        }
    }
#endif
