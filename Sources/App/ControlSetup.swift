#if os(macOS)
    @preconcurrency import ApplicationServices
    import SwiftUI

    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    /// A permission request can bring up a system dialog. Never infer consent
    /// from returning to this window, or start a session from this panel.
    struct ControlSetup: View {
        @Environment(\.dismiss) private var dismiss
        @State private var access = MacControlAccess.current
        @State private var requested = false
        private let app = Bundle.main.bundleURL

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Label("Keyboard and Mouse", systemImage: "keyboard").font(.title2.bold())
                if access == .ready {
                    Label("macOS allows input from Horizon", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.headline)
                    Text(
                        "Choose Keyboard and mouse when you compare codes, or enable it while sharing. Saved access applies only to your paired device."
                    )
                } else {
                    Text(
                        "Horizon needs permission to send clicks and keystrokes. You can keep sharing in view-only mode."
                    )
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(
                                access == .accessibility
                                    ? "Accessibility permission needed" : "Keyboard and mouse access pending",
                                systemImage: "lock.shield"
                            ).font(.headline)
                            Text(
                                "In System Settings, open Privacy & Security → Accessibility and turn on Horizon.")
                            Text(
                                "If Horizon is missing, click Show in Finder and drag the selected app into the Accessibility list."
                            )
                            Text(app.path(percentEncoded: false))
                                .font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
                            Button("Show in Finder", systemImage: "folder") {
                                NSWorkspace.shared.activateFileViewerSelecting([app])
                            }
                        }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if requested {
                        Text(
                            "If it’s already on, check that you selected this copy of Horizon. If macOS asks you to quit, end sharing first and reopen this app."
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(access == .ready ? "Done" : "Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if access != .ready {
                        Button("Check Again") { access = .current }
                        Button("Request Access…") { requestAccess() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(24).frame(width: 468)
            .fixedSize(horizontal: false, vertical: true)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                access = .current
            }
            .task {
                while !Task.isCancelled {
                    access = .current
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
        }

        private func requestAccess() {
            requested = true
            switch MacControlAccess.current {
            case .accessibility:
                let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([option: true] as CFDictionary)
            case .events:
                _ = CGRequestPostEventAccess()
            case .ready:
                break
            }
            access = .current
        }
    }
#endif
