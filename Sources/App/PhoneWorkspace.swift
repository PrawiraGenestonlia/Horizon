#if os(macOS)
    import AppKit
    import ApplicationServices
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    /// Temporary covers only. Never change brightness, display arrangements or power settings.
    @MainActor private final class ScreenCovers: ObservableObject {
        @Published private(set) var active = false
        private var panels: [NSPanel] = []

        func reveal() {
            for panel in panels { panel.orderOut(nil) }
            panels.removeAll()
            active = false
        }
        func dim(excluding workspace: CGDirectDisplayID) {
            reveal()
            guard CGDisplayIsActive(workspace) == 1, CGDisplayIsInMirrorSet(workspace) == 0 else { return }
            for screen in NSScreen.screens {
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                    number.uint32Value != workspace
                else { continue }
                let panel = NSPanel(
                    contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false
                panel.hidesOnDeactivate = false
                panel.level = .floating
                panel.backgroundColor = .black
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                panel.contentView = NSHostingView(
                    rootView: Button { [weak self] in
                        self?.reveal()
                    } label: {
                        VStack(spacing: 12) {
                            Label("Sharing Phone Workspace", systemImage: "iphone").font(.headline)
                            Text("Click anywhere to show this screen").font(.callout)
                        }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black).contentShape(Rectangle())
                    }.buttonStyle(.plain))
                panel.orderFrontRegardless()
                panels.append(panel)
            }
            active = !panels.isEmpty
        }
    }

    struct PhoneWorkspaceControls: View {
        let id: CGDirectDisplayID
        let session: PrivateSession
        let control: Bool
        @StateObject private var covers = ScreenCovers()
        @State private var moving = false
        @State private var seconds = 4
        @State private var issue: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 9) {
                Text("A separate display in your Mac account. Remote control can affect other windows.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if moving {
                    Text("Click the window to move within \(seconds) seconds.").monospacedDigit()
                    Button("Cancel Move") { moving = false }
                } else {
                    ViewThatFits {
                        HStack { actions }
                        VStack(alignment: .leading) { actions }
                    }
                }
                if let issue { Text(issue).foregroundStyle(.secondary).font(.callout) }
            }
            .task(id: control) {
                guard control else {
                    covers.reveal()
                    return
                }
                while !Task.isCancelled {
                    if let command = session.takeWorkspaceAction(), StandbyAccess.ready,
                        AXIsProcessTrusted(), session.workspaceAvailable
                    {
                        switch command {
                        case .dim: covers.dim(excluding: id)
                        case .reveal: covers.reveal()
                        case .moveFrontWindow:
                            issue = moveFocusedWindow() ? nil : "Select an app window and try again."
                        }
                    }
                    do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                }
            }
            .task(id: moving) {
                guard moving else { return }
                defer { moving = false }
                for n in (1...4).reversed() {
                    seconds = n
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
                guard moving, !Task.isCancelled, StandbyAccess.unlocked else { return }
                if !moveFocusedWindow() {
                    issue = "This window couldn’t move. Drag it to Phone Workspace instead."
                }
            }
            .onDisappear {
                covers.reveal()
                moving = false
            }
        }

        @ViewBuilder private var actions: some View {
            Button("Move a Window…", systemImage: "macwindow") {
                issue = nil
                guard AXIsProcessTrusted() else {
                    issue = "Allow Accessibility to move a window."
                    return
                }
                covers.reveal()
                moving = true
            }
            Button(covers.active ? "Show Screens" : "Dim Other Screens", systemImage: "sun.min") {
                if covers.active { covers.reveal() } else { covers.dim(excluding: id) }
            }
        }

        private func moveFocusedWindow() -> Bool {
            guard CGDisplayIsActive(id) == 1, CGDisplayIsInMirrorSet(id) == 0, AXIsProcessTrusted(),
                let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
                app.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else { return false }
            let target = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(target, 0.4)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(target, kAXFocusedWindowAttribute as CFString, &value) == .success,
                let value, CFGetTypeID(value) == AXUIElementGetTypeID()
            else { return false }
            let window = value as! AXUIElement
            AXUIElementSetMessagingTimeout(window, 0.4)
            var point = CGDisplayBounds(id).origin
            point.y += 36
            guard let position = AXValueCreate(.cgPoint, &point) else { return false }
            return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position) == .success
        }
    }
#endif
