#if os(macOS)
    import SwiftUI

    /// Intercept only a normal dashboard close. Quit, sleep and lock keep their
    /// existing behavior. SwiftUI retains control over all other delegate methods.
    struct DashboardCloseGuard: NSViewRepresentable {
        final class Anchor: NSView, NSWindowDelegate {
            // NSObject forwarding hooks are nonisolated. Access stays on the main
            // thread, where AppKit invokes the window delegate.
            nonisolated(unsafe) private weak var previous: (any NSWindowDelegate)?
            private var asking = false
            override func viewWillMove(toWindow next: NSWindow?) {
                if let window, window.delegate === self { window.delegate = previous }
                super.viewWillMove(toWindow: next)
            }
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                guard let window, window.delegate !== self else { return }
                previous = window.delegate
                window.delegate = self
            }
            nonisolated override func responds(to selector: Selector!) -> Bool {
                if super.responds(to: selector) { return true }
                guard Thread.isMainThread else { return false }
                return MainActor.assumeIsolated { previous?.responds(to: selector) == true }
            }
            nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
                guard Thread.isMainThread else { return nil }
                return previous
            }
            func windowShouldClose(_ sender: NSWindow) -> Bool {
                let status = HostStatus.shared
                guard sender.attachedSheet == nil,
                    HomeServer.shared.running
                        && (status.session != nil || status.readyCount > 0 || status.standbyOn
                            || !HomeServer.shared.monitoringPeers.isEmpty
                            || PluggedInAwake.shared.enabled
                            || HomeServer.shared.devices.contains { $0.isViewer && $0.key.remoteAccessOn })
                else { return previous?.windowShouldClose?(sender) ?? true }
                guard !asking else { return false }
                asking = true
                let prompt = NSAlert()
                prompt.messageText = "Keep this Mac available?"
                prompt.informativeText =
                    "Keep running to stay available in the menu bar. Stop Hosting ends active sessions and releases the keep-awake request until you reopen the dashboard."
                prompt.addButton(withTitle: "Keep Running in Menu Bar")
                prompt.addButton(withTitle: "Stop Hosting and Close")
                prompt.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
                prompt.beginSheetModal(for: sender) { [weak self, weak sender] answer in
                    guard let self, let sender else { return }
                    asking = false
                    if answer == .alertFirstButtonReturn {
                        NSApp.hide(nil)
                    } else if answer == .alertSecondButtonReturn,
                        previous?.windowShouldClose?(sender) != false
                    {
                        HomeServer.shared.stop()
                        sender.close()
                    }
                }
                return false
            }
        }
        func makeNSView(context: Context) -> Anchor { Anchor() }
        func updateNSView(_ nsView: Anchor, context: Context) {}
    }
#endif
