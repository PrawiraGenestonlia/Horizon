#if os(iOS)
    import SwiftUI

    /// The lock prompt is checked before a password field is presented. A fresh
    /// Monitor reading is the only confirmation that the Mac became unlocked.
    struct MacUnlockSheet: View {
        let mac: String
        let session: PrivateSession
        let tag: String
        let pair: PairSecret
        let openDesktop: (DesktopApproval?) -> Bool
        @State private var approval: DesktopApproval?
        @State private var useSaved = false
        @State private var remember = false
        @State private var openAfter = false
        @State private var saveFailed = false
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var phase
        @Environment(\.isSceneCaptured) private var captured
        @State private var password = ""
        @State private var state = Stage.checking
        @State private var work: Task<Void, Never>?
        @State private var submittedAt: ContinuousClock.Instant?
        @State private var observed: Date?
        @State private var unconfirmedRequest = false
        @State private var fieldOnly = false
        @State private var mode: MacUnlockMode = .unlockOnly
        @State private var waitingForDisplay = false
        @State private var desktopHold: ServerVitals.DesktopHold?
        @State private var confirmedAction: MacSignInAction?
        @FocusState private var focused: Bool

        private enum Stage: Equatable {
            case checking
            case ready(Data)
            case verifying, submitting, waiting, unlocked, stillLocked, noUpdate
            case ended(String)
        }

        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        MacIdentity(name: mac) { EmptyView() }
                        switch state {
                        case .checking:
                            ProgressView(
                                waitingForDisplay ? "Checking for your saved display…" : "Checking the Mac’s lock screen…"
                            )
                        case .ready(let nonce):
                            if fieldOnly {
                                Label("The Mac hasn’t shown a sign-in button yet. You may need to unlock it in person.",
                                      systemImage: "exclamationmark.triangle")
                                    .font(.callout).foregroundStyle(HorizonStyle.warning)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            MacLoginForm(
                                password: $password, remember: $remember, useSaved: $useSaved,
                                focused: $focused, biometricName: BiometricAccess.title ?? "biometrics", mode: mode
                            ) {
                                confirm(nonce, connect: $0)
                            }
                        case .verifying:
                            ProgressView("Verifying your identity…")
                        case .submitting:
                            ProgressView("Sending your request…")
                        case .waiting:
                            ProgressView("Checking whether your Mac unlocked…")
                            Text(
                                unconfirmedRequest
                                    ? "Sign-in wasn’t confirmed. Checking your Mac without sending your password again."
                                    : "The Mac received your request. Horizon won’t send it again."
                            )
                            .foregroundStyle(.secondary)
                        case .unlocked:
                            Label("Mac unlocked", systemImage: "checkmark.circle.fill")
                                .font(.title2.bold()).foregroundStyle(HorizonStyle.success)
                            if saveFailed {
                                Text("Your Mac unlocked, but the password couldn’t be saved on this device.")
                            }
                            if desktopHold == .display {
                                Text("Your saved display is still unavailable. Stay in Monitor to see when it returns.")
                            } else if let desktopHold {
                                Text(desktopHold.action)
                            } else {
                                Text("Verify your identity to open the desktop.")
                                Button("Open Desktop", systemImage: "display") {
                                    guard phase == .active, !captured, confirmed else {
                                        state = .noUpdate
                                        return
                                    }
                                    if !openDesktop(nil) { state = .noUpdate }
                                }.buttonStyle(.borderedProminent).controlSize(.large)
                            }
                            Button("Keep Monitoring") { close() }
                        case .stillLocked:
                            Label("Mac is still locked", systemImage: "lock")
                                .font(.title2.bold())
                            if unconfirmedRequest {
                                Text("Your Mac is still locked. Horizon couldn’t confirm whether macOS processed the request.")
                            } else {
                                switch confirmedAction {
                                case .field:
                                    Text("macOS confirmed the password field, but didn’t finish signing in. Horizon couldn’t verify a separate sign-in button.")
                                case .defaultButton:
                                    Text("macOS accepted the sign-in button press, but the screen stayed locked. macOS didn’t give a reason.")
                                case nil:
                                    Text("The request reached the Mac, but macOS still reports a locked screen.")
                                }
                            }
                            Text("Unlock at the Mac to continue. Horizon won’t send your password again.")
                                .foregroundStyle(.secondary)
                            Button("Back to Monitor") { close() }.buttonStyle(.borderedProminent)
                        case .noUpdate:
                            Label("No recent lock status", systemImage: "questionmark.circle")
                                .font(.title2.bold())
                            Text("Check Monitor for the latest status. Horizon won’t resend your password.")
                            Button("Back to Monitor") { close() }.buttonStyle(.borderedProminent)
                        case .ended(let message):
                            Text(message).fixedSize(horizontal: false, vertical: true)
                            Button("Back to Monitor") { close() }.buttonStyle(.borderedProminent)
                        }
                        if let observed, state == .unlocked || state == .stillLocked {
                            Label {
                                Text("Checked \(observed, format: .dateTime.hour().minute().second())")
                                    .monospacedDigit()
                            } icon: {
                                Image(systemName: "clock")
                            }.font(.footnote).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }.background(HorizonStyle.canvas)
                    .navigationTitle("Unlock Mac").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(closeLabel) { close() }
                        }
                    }
            }
            .horizonTheme()
            .overlay {
                if captured || phase == .background || (phase == .inactive && state != .verifying) {
                    SessionPrivacyCover()
                }
            }
            .task {
                guard !captured, phase == .active else {
                    close()
                    return
                }
                let reply = await session.prepareMacUnlock()
                guard !Task.isCancelled, phase == .active, !captured else {
                    session.cancelMacUnlock()
                    if !Task.isCancelled { close() }
                    return
                }
                if let challenge = reply.challenge {
                    let nonce = challenge.nonce
                    fieldOnly = challenge.fieldOnly
                    // Preparation may have woken a sleeping monitor. Await one
                    // new reading, never a second prompt or a password retry.
                    if session.macUnlockMode == .unlockOnly {
                        waitingForDisplay = true
                        let start = ContinuousClock.now
                        while let reading = session.reading, reading.observedAt <= start,
                            session.macUnlockMode == .unlockOnly, ContinuousClock.now - start < .seconds(4)
                        {
                            do { try await Task.sleep(for: .milliseconds(125)) } catch { return }
                        }
                        waitingForDisplay = false
                    }
                    guard !Task.isCancelled, phase == .active, !captured, session.pairedWith(pair),
                        let available = session.macUnlockMode
                    else {
                        session.cancelMacUnlock()
                        close()
                        return
                    }
                    mode = available
                    useSaved = MacLoginKeychain.hasSaved(tag)
                    state = .ready(nonce)
                    focused = !useSaved
                    let expires = ContinuousClock.now + .seconds(50)
                    while state == .ready(nonce) && ContinuousClock.now < expires {
                        // A local unlock or loss of permission invalidates a
                        // form in progress, but must not hide a submitted result.
                        guard let current = session.macUnlockMode else {
                            close()
                            return
                        }
                        // Never change an unlock-only prompt to an automatic
                        // desktop handoff while someone is entering a password.
                        if current == .unlockOnly && mode != .unlockOnly { mode = .unlockOnly }
                        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                    }
                    if !Task.isCancelled, state == .ready(nonce) {
                        password = ""
                        session.cancelMacUnlock()
                        state = .ended("The request expired. Close this sheet and choose Unlock Mac again.")
                    }
                } else if reply == .noReply || reply == .notSent {
                    state = .ended(
                        "No lock screen reply. Check the Monitor connection and try again. No password was sent.")
                } else if reply == .received(.limited) {
                    state = .ended("An unlock was already attempted. Unlock at the Mac before trying again.")
                } else {
                    state = .ended(
                        "macOS didn’t make a secure password field available. Unlock at the Mac to continue. You can still use Monitor."
                    )
                }
            }
            .task(id: submittedAt) {
                guard let submittedAt else { return }
                // A late reading may update the label, never save or open automatically.
                while !Task.isCancelled {
                    let current = observation(since: submittedAt)
                    let next: Stage =
                        switch current {
                        case .waiting: .waiting
                        case .unlocked: .unlocked
                        case .stillLocked: .stillLocked
                        case .noUpdate: .noUpdate
                        }
                    let reading = session.reading
                    let time = reading?.received
                    if time != observed { observed = time }
                    if desktopHold != reading?.sample.desktopHold { desktopHold = reading?.sample.desktopHold }
                    if let action = approval, next != .waiting {
                        if current.permitsContinuation(
                            acknowledged: !unconfirmedRequest,
                            foreground: phase == .active, captured: captured, since: submittedAt),
                            session.pairedWith(pair)
                        {
                            let saved = await action.confirm()
                            guard !Task.isCancelled else {
                                action.cancel()
                                return
                            }
                            saveFailed = remember && !saved
                            if openAfter, saved, phase == .active, !captured, confirmed,
                                session.pairedWith(pair), openDesktop(action)
                            {
                                approval = nil
                                return
                            }
                            // Lock or access can change while Keychain is busy.
                            // Keep checking live state instead of stranding the sheet.
                            action.cancel()
                            approval = nil
                            if !confirmed { continue }
                        } else {
                            // A timeout is not a password rejection. Keep the
                            // saved credential and never submit it again here.
                            action.cancel()
                            approval = nil
                        }
                    }
                    if state != next { state = next }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
            }
            .onChange(of: phase) {
                if phase == .background { close() }
            }
            .onChange(of: captured) { if captured { close() } }
            .onDisappear {
                work?.cancel()
                approval?.cancel()
                session.cancelMacUnlock()
                password = ""
            }
        }

        private func observation(since submitted: ContinuousClock.Instant) -> MacUnlockObservation {
            let reading = session.reading
            return .resolve(
                since: submitted, received: reading?.observedAt,
                locked: reading?.sample.desktopLocked,
                live: MacUnlockHandoff.canObserve(
                    live: reading?.live == true && session.checkingStatus, permitted: session.pairedWith(pair),
                    hasSample: reading != nil, hold: reading?.sample.desktopHold))
        }

        private var confirmed: Bool {
            guard let submittedAt else { return false }
            return observation(since: submittedAt) == .unlocked
        }

        private var closeLabel: String {
            switch state {
            case .ended, .waiting, .submitting, .unlocked, .noUpdate, .stillLocked: "Done"
            default: "Cancel"
            }
        }

        private func close() {
            password = ""
            approval?.cancel()
            work?.cancel()
            dismiss()
        }

        private func confirm(_ nonce: Data, connect: Bool) {
            guard state == .ready(nonce), !captured, phase == .active else { return }
            guard mode.allows(openDesktop: connect), session.pairedWith(pair),
                session.macUnlockMode?.allows(openDesktop: connect) == true
            else {
                password = ""
                session.cancelMacUnlock()
                state = .ended("The lock screen changed. Check Monitor before trying again.")
                return
            }
            let entered = useSaved ? nil : MacUnlock.envelope(password)
            guard useSaved || entered != nil else {
                password = ""
                session.cancelMacUnlock()
                state = .ended("This password can’t be submitted. Unlock at the Mac.")
                return
            }
            password = ""
            focused = false
            state = .verifying
            let action = DesktopApproval(tag: tag, pair: pair)
            approval = action
            openAfter = connect
            work = Task {
                defer {
                    if submittedAt == nil || unconfirmedRequest { action.cancel() }
                }
                do {
                    let (envelope, proof) = try await action.authorize(
                        nonce: nonce, entered: entered,
                        save: remember, connect: connect)
                    for _ in 0..<20 where phase == .inactive {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    try Task.checkCancellation()
                    guard phase == .active, !captured, session.pairedWith(pair),
                        session.macUnlockMode?.allows(openDesktop: connect) == true
                    else {
                        session.cancelMacUnlock()
                        state = .ended("The lock screen changed. Your password stayed on this device.")
                        return
                    }
                    state = .submitting
                    let reply = await session.requestMacUnlock(envelope: envelope, proof: proof)
                    guard !Task.isCancelled else { return }
                    switch reply.outcome {
                    case .submitted:
                        if case .submittedVia(let action) = reply { confirmedAction = action }
                        state = .waiting
                        submittedAt = .now
                    case .limited:
                        state = .ended("An unlock was already attempted. Unlock at the Mac before trying again.")
                    case .unavailable:
                        state = .ended(
                            "The Mac’s secure login screen was unavailable. Unlock at the Mac to continue.")
                    case .notSent:
                        session.cancelMacUnlock()
                        state = .ended(
                            "The connection changed before Horizon could send your password. Open Monitor again.")
                    case .expired:
                        state = .ended(
                            "The Mac declined the request before sign-in. Check that this Mac is still locked and start a new check in Monitor."
                        )
                    case .unknown:
                        // A lost reply or uncertain system action grants no
                        // automatic handoff. Watch the live desktop state only.
                        unconfirmedRequest = true
                        state = .waiting
                        submittedAt = .now
                    }
                } catch is DesktopApproval.LoginUnavailable {
                    _ = MacLoginKeychain.remove(tag)
                    session.cancelMacUnlock()
                    state = .ended("The saved password is unavailable. Choose Unlock Mac again to type it.")
                } catch {
                    if !Task.isCancelled {
                        session.cancelMacUnlock()
                        state = .ended("Verification cancelled. Your password stayed on this device.")
                    }
                }
            }
        }
    }

    struct MacLoginForm: View {
        @Binding var password: String
        @Binding var remember: Bool
        @Binding var useSaved: Bool
        @FocusState.Binding var focused: Bool
        let biometricName: String
        let mode: MacUnlockMode
        let submit: (Bool) -> Void
        @Environment(\.scenePhase) private var phase
        @Environment(\.isSceneCaptured) private var captured

        private var ready: Bool {
            phase == .active && !captured
                && (useSaved || (!password.isEmpty && password.utf8.count < MacUnlock.length))
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                if mode == .unlockOnly {
                    Label("Your saved display hasn’t returned. Unlocking won’t open a desktop.",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(HorizonStyle.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Anyone at this Mac can use it once unlocked.")
                if useSaved {
                    Label("Password saved on this device", systemImage: "key")
                        .foregroundStyle(.secondary).font(.callout)
                } else {
                    SecureField("Mac login password", text: $password)
                        .privacySensitive().focused($focused).textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .submitLabel(.continue).onSubmit {
                            if mode == .unlockAndOpen { submit(true) } else { focused = false }
                        }
                    if password.utf8.count >= MacUnlock.length {
                        Text("This password is too long for remote unlock. Unlock at the Mac.").font(.callout)
                    }
                    Toggle("Save password on this device", isOn: $remember)
                    Text(
                        remember
                            ? "After a confirmed unlock, Keychain will protect it with \(biometricName). Remove it in this Mac’s menu."
                            : "Your password travels over the encrypted connection for one attempt."
                    )
                    .foregroundStyle(.secondary).font(.callout)
                }
                VStack(spacing: 12) {
                    Button {
                        submit(mode == .unlockAndOpen)
                    } label: {
                        Label(
                            mode == .unlockOnly ? "Unlock Only"
                                : useSaved ? "Open with \(biometricName)" : "Unlock and Open Desktop",
                            systemImage: biometricName == "Touch ID" ? "touchid" : "faceid"
                        )
                        .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .tint(HorizonStyle.action)
                        .foregroundStyle(ready ? HorizonStyle.primaryInk : HorizonStyle.secondaryText)
                }
                .disabled(!ready)
                if useSaved {
                    Menu("Other options") {
                        Button("Use Password Instead", systemImage: "keyboard") {
                            useSaved = false
                            focused = true
                        }
                        if mode == .unlockAndOpen {
                            Button("Unlock Only", systemImage: "lock.open") { submit(false) }
                        }
                    }.frame(maxWidth: .infinity, minHeight: 44)
                } else if mode == .unlockAndOpen {
                    Button("Unlock Only") { submit(false) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(!ready)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .tint(HorizonStyle.action)
        }
    }
#endif
