#if os(macOS)
    @preconcurrency import ApplicationServices
    import SwiftUI

    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    /// Only the Mac owner can decide to allow control. Opening Settings, closing
    /// this sheet and successful pairing never count as permission.
    struct ControlSetup: View {
        enum Context { case general, pairing, device, session }
        var context = Context.general
        @Environment(\.dismiss) private var dismiss
        @State private var desktop = MacControlAccess.current.desktopPermission(
            afterRequest: MacControlAccess.SettingsPane.current == .protection)
        @State private var requested = false
        @State private var feedback: String?
        private let app = Bundle.main.bundleURL
        private let pane = MacControlAccess.SettingsPane.current

        private var appName: String { app.lastPathComponent }
        private var action: MacControlAccess.DesktopPermission.SetupAction {
            let next = desktop.setupAction(in: pane)
            return requested && next == .requestAccess ? .openSettings : next
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Label("Keyboard and Mouse", systemImage: "keyboard").font(.title2.bold())
                if desktop == .permitted {
                    Label("macOS allows keyboard and mouse control", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(HorizonStyle.success).font(.headline)
                    switch context {
                    case .pairing:
                        Text("Close this panel and turn on Allow keyboard and mouse before you confirm the codes.")
                    case .device:
                        Text("Return to Device Settings, turn on Keyboard & mouse and save.")
                    case .session:
                        Text("Return to sharing and check Keyboard and mouse. To verify a click and keystroke, open Connection → Advanced → Test Control.")
                    case .general:
                        Text("In Devices, open Device Settings for the phone or Mac you trust. Turn on Keyboard & mouse and save.")
                        Text("During sharing, use Connection → Advanced → Test Control to check clicks and typing.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    controlGuide
                    if let feedback {
                        Text(feedback).font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(desktop == .permitted ? "Done" : "Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if desktop != .permitted {
                        Button("Check Again") { refresh(manual: true) }
                        switch action {
                        case .openSettings:
                            Button("Open System Settings…") { openSettings() }
                        case .requestAccess:
                            Button("Request Access…") { requestAccess() }
                        case .locateForRelaunch:
                            Button("Show This Copy in Finder", systemImage: "folder") {
                                NSWorkspace.shared.activateFileViewerSelecting([app])
                            }
                        case .none:
                            EmptyView()
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(24).frame(width: 480)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refresh()
            }
            .task {
                while !Task.isCancelled {
                    refresh()
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
        }

        @ViewBuilder private var controlGuide: some View {
            VStack(alignment: .leading, spacing: 6) {
                Label("View only", systemImage: "eye").font(.headline)
                if desktop != .eventsUnavailable {
                    Text("You can monitor this Mac and view its screen without allowing clicks or typing.")
                    #if HORIZON_APP_STORE
                        Text("A subscription won’t change this permission.").foregroundStyle(.secondary)
                    #endif
                }
            }
            if desktop == .eventsUnavailable {
                Text("macOS shows access is granted. This running copy still can’t send clicks or keystrokes.")
                if context == .pairing {
                    Text("Finish pairing in view only first so you can keep this pairing.")
                }
                Text("Quit \(appName) with ⌘Q and reopen this copy once. Quitting ends any active session.")
                Text("Then open Devices → Device Settings and turn on Keyboard & mouse for your device. You don’t need to grant macOS access again.")
                    .foregroundStyle(.secondary)
            } else {
                if desktop == .limited {
                    Text("This copy can access selected apps. macOS still blocks desktop control.")
                }
                if pane == .protection {
                    Label("Allowing control of all apps can let this copy read, change or delete your data and act in signed-in apps. Only allow it if you trust this copy.",
                          systemImage: "lock.shield")
                        .fixedSize(horizontal: false, vertical: true)
                }
                if action == .openSettings {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("In System Settings, open Privacy & Security → \(pane.rawValue).")
                            .fontWeight(.medium)
                        if pane == .protection {
                            Text("Use + to select \(appName) if it’s missing. Review the access macOS describes. You can cancel and stay view only.")
                        } else {
                            Text("Find \(appName) and review its access. If it’s missing, use + to select it.")
                        }
                        DisclosureGroup("Can’t find \(appName)?") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("In the file picker, press Shift-Command-G and paste this path to select the running copy.")
                                Text(app.path(percentEncoded: false))
                                    .font(.caption.monospaced()).textSelection(.enabled)
                                    .foregroundStyle(.secondary)
                                HStack {
                                    Button("Copy App Path", systemImage: "doc.on.doc") {
                                        let board = NSPasteboard.general
                                        board.clearContents()
                                        feedback = board.setString(app.path(percentEncoded: false), forType: .string)
                                            ? "App path copied." : "Select and copy the path above."
                                    }
                                    Button("Show in Finder", systemImage: "folder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([app])
                                    }
                                }
                            }.padding(.top, 4)
                        }
                    }
                } else {
                    Text("Choose Request Access to ask macOS for keyboard and mouse control.")
                }
            }
        }

        private func openSettings() {
            // Launch the system app through AppKit. Do not rely on private pane URLs.
            let workspace = NSWorkspace.shared
            guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") else {
                feedback = "Open System Settings from the Apple menu."
                return
            }
            Task { @MainActor in
                do {
                    _ = try await workspace.openApplication(at: url, configuration: .init())
                    if action == .openSettings { feedback = "In Privacy & Security, open \(pane.rawValue)." }
                } catch {
                    feedback = "Open System Settings from the Apple menu."
                }
            }
        }

        private func refresh(manual: Bool = false) {
            let latest = MacControlAccess.current.desktopPermission(afterRequest: requested || pane == .protection)
            if latest != desktop {
                desktop = latest
                feedback = nil
            }
            if manual {
                if desktop == .eventsUnavailable {
                    feedback = "Already reopened this copy? Stay view only and contact support if control is still unavailable."
                } else if desktop != .permitted {
                    feedback = "Checked just now. This copy still can’t send clicks or keystrokes."
                }
                AccessibilityNotification.Announcement(
                    desktop == .permitted ? "macOS allows keyboard and mouse control." : "Still view only."
                ).post()
            }
        }

        // Earlier releases of macOS may present a prompt. After the first
        // request always offer a manual path if macOS stays silent.
        private func requestAccess() {
            guard pane != .protection, !requested else { return }
            requested = true
            switch MacControlAccess.current {
            case .accessibility:
                #if !HORIZON_APP_STORE
                    let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    _ = AXIsProcessTrustedWithOptions([option: true] as CFDictionary)
                #endif
            case .events:
                _ = CGRequestPostEventAccess()
            case .ready:
                break
            }
            refresh()
        }
    }
#endif
