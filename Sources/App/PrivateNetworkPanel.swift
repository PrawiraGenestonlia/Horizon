import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

/// Shared by both settings screens. No pairing or permission changes on navigation.
struct ConnectionSettings: View {
    @AppStorage("allowEncryptedFallback") private var fallback = true
    var body: some View {
        if InternetDiscovery.configured {
            Section {
                Toggle("Encrypted Fallback", isOn: $fallback)
                #if os(macOS)
                    #if HORIZON_APP_STORE
                    if let message = StoreRegistration.shared.issue {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(HorizonStyle.warning)
                        if !StoreRegistration.shared.throttled {
                            Button("Check Again") { StoreRegistration.shared.retry() }
                                .disabled(StoreRegistration.shared.checking)
                        }
                    } else if StoreRegistration.shared.checking {
                        Label("Checking hosted access…", systemImage: "clock")
                    }
                    #else
                    if fallback, let issue = FallbackOffer.enrollment.issue {
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(HorizonStyle.warning)
                    }
                    #endif
                #endif
            } header: {
                Text("Connections")
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(
                        "Connections go directly to your Mac first. If that fails and both devices allow it, Cloudflare can carry end-to-end encrypted traffic. It sees addresses, timing and data volume."
                    )
                    if fallback { Text("Up to 30 minutes or 512 MiB. Service limits may end the session sooner.") }
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#if os(macOS)
    struct MonitoringOptions: View {
        @Binding var options: DevicePermissions
        let enabled: Bool
        let control: Bool
        let savedDesktop: Bool
        #if !HORIZON_APP_STORE
            @State private var checkingLock = false
            @State private var checkNote: String?
        #endif
        private var monitorScope: String {
            if options.health == .live && !options.whileLocked {
                return "Available only while unlocked under your previous approval."
            }
            return "Check health and network activity even when this Mac is locked. Your screen stays private."
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                if !enabled {
                    Label(
                        "Connections are paused. Resume this device to grant new access.",
                        systemImage: "pause.circle"
                    ).foregroundStyle(.secondary)
                }
                setting(
                    "Monitor this Mac", icon: "waveform.path.ecg",
                    detail: monitorScope,
                    value: Binding(
                        get: { options.health == .live },
                        set: { options.setMonitoring($0) }))
                if options.health == .live && !options.whileLocked && enabled {
                    Button("Allow checks while locked") { options.setMonitoring(true) }
                } else if options.health == .snapshot {
                    HStack {
                        Text("One-time readings are allowed.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Remove access") { options.health = .off }
                    }
                }
                if options.health == .live {
                    setting(
                        "Sync app checks", icon: "app.badge",
                        detail:
                            "Show current and future app names, status and last passing times on this device. Manage individual checks in Health → Checks.",
                        value: $options.syncApps)
                }
                Divider()
                if control {
                    if enabled && savedDesktop && options.health == .live && options.whileLocked {
                        #if HORIZON_APP_STORE
                        Label("Monitor can stay connected while locked. Unlock at the Mac to use the desktop.", systemImage: "lock")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        #else
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Unlock from iPhone", systemImage: "lock.open")
                            Text(
                                "With keyboard and mouse access, your iPhone can request an unlock using Face ID or Touch ID and your Mac password. Anyone at this Mac can then use it."
                            )
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            lockCheck
                        }
                        #endif
                    }
                    setting(
                        "Allow lock, sleep and restart", icon: "power",
                        detail:
                            "Requires another biometric check. You may need to sign in on this Mac to reconnect.",
                        value: $options.power)
                } else {
                    Label("Lock, sleep and restart require keyboard and mouse access.", systemImage: "lock")
                        .foregroundStyle(.secondary)
                }
            }.padding(14).background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
        }
        #if !HORIZON_APP_STORE
        private var lockCheck: some View {
            VStack(alignment: .leading, spacing: 6) {
                if let result = LockScreenCheck.lastAttempt(for: options.grant) {
                    Text("Last request · \(result.rawValue)")
                        .accessibilityLabel("Last unlock request. \(result.rawValue)")
                }
                Button(checkingLock ? "Cancel check" : "Check lock screen compatibility…") {
                    checkNote = nil
                    checkingLock.toggle()
                }
                if checkingLock {
                    Text(
                        "Lock this Mac with Control–Command–Q within a minute. Wait five seconds, then unlock it yourself. This checks the password field and sign-in button without reading or entering a password."
                    )
                } else if let checkNote {
                    Text(checkNote)
                }
            }
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .task(id: checkingLock) {
                guard checkingLock else { return }
                let result = await LockScreenCheck.checkNextLock()
                guard !Task.isCancelled else { return }
                switch result {
                case .ready:
                    checkNote = "The password field and sign-in button were available. Sign-in wasn’t tested."
                case .fieldOnly:
                    checkNote = "The password field was available. macOS didn’t expose a default sign-in button during the check."
                case .unverifiedButton:
                    checkNote = "The password field was available. Horizon couldn’t verify which button belongs to it."
                case .disabledButton:
                    checkNote = "The password field was available. The sign-in button was disabled during the check."
                case .inactiveButton:
                    checkNote = "The password field was available. Horizon couldn’t use the sign-in button."
                case .unsupportedField:
                    checkNote = "The password field didn’t support secure entry from Horizon. Unlock at this Mac."
                case .unavailable:
                    checkNote = "macOS didn’t expose a focused password field. Unlock at this Mac."
                case .permissionRequired:
                    checkNote = "Horizon needs Accessibility access to check the lock screen."
                case .asleep:
                    checkNote = "The display was asleep. Run the check again with the display on."
                case .changed:
                    checkNote = "The lock screen changed before the check finished."
                case .timedOut: checkNote = "No lock detected. Start the check again when you’re ready."
                }
                checkingLock = false
            }
        }
        #endif
        private func setting(_ title: String, icon: String, detail: String, value: Binding<Bool>) -> some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).foregroundStyle(HorizonStyle.secondaryText).font(.title3).frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch)
                    .disabled(!enabled && !value.wrappedValue)
            }
        }
    }
#endif
