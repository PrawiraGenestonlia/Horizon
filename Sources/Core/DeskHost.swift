#if os(macOS)
    import AppKit
    import ApplicationServices
    import IOKit.ps

    // Only the worker queue touches selections and AX objects. A slow app cannot
    // block the media pipeline, the main actor or connection heartbeats.
    final class DeskHost: @unchecked Sendable {
        private enum Target {
            case app(URL)
            case running(NSRunningApplication)
            case command(pid_t, AXUIElement, String, String)
            case window(pid_t, AXUIElement)
        }
        private let queue = DispatchQueue(label: "Horizon.actions", qos: .userInitiated)
        private var choices = DeskSelections<Target>()
        private var pending: [DeskRow] = []
        private var continuation: UUID?
        private var owner: UUID?
        private var front = ""
        private var expires = ContinuousClock.now

        func clear() {
            queue.async { [self] in
                choices = .init()
                pending = []
                continuation = nil
                owner = nil
            }
        }

        func handle(
            _ query: DeskQuery, grant: UUID, display: CGDirectDisplayID, healthApproval: UUID?,
            allowed: @escaping @Sendable () -> Bool, reply: @escaping @Sendable (DeskPage) -> Void
        ) {
            queue.async { [self] in
                let check = { @Sendable in
                    guard allowed(), CGDisplayIsActive(display) != 0, CGDisplayIsAsleep(display) == 0,
                        MacControlAccess.current == .ready,
                        let state = CGSessionCopyCurrentDictionary() as? [String: Any],
                        state[kCGSessionOnConsoleKey as String] as? Bool == true,
                        state[kCGSessionLoginDoneKey as String] as? Bool == true,
                        state["CGSSessionScreenIsLocked"] as? Bool != true,
                        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                    else { return false }
                    return !["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.SecurityAgent"]
                        .contains(current)
                }
                guard check(), !MacControlAccess.storeHost || (query != .menu && query != .windows) else {
                    reply(.init(result: .denied))
                    return
                }
                if query == .health {
                    // Avoid listing apps or invalidating pending menu selections on each refresh.
                    reply(.healthOnly(HealthSharing.controllerSummary(for: healthApproval)))
                    return
                }
                if case .use(let key) = query {
                    guard let target = choices.take(key, grant: grant) else {
                        reply(.init(result: .changed))
                        return
                    }
                    pending = []
                    continuation = nil
                    perform(target, display: display, check: check, reply: reply)
                    return
                }
                if case .more(let token) = query {
                    guard token == continuation, owner == grant, ContinuousClock.now < expires
                    else {
                        reply(.init(result: .changed))
                        return
                    }
                    reply(page())
                    return
                }
                let app = NSWorkspace.shared.frontmostApplication
                if query == .focus {
                    let editable = !MacControlAccess.storeHost && (app.map { isEditable($0, display: display) } ?? false)
                    let region = app.flatMap {
                        MacControlAccess.storeHost ? visibleRegion($0, display: display) : focusedRegion($0, display: display)
                    }
                    guard check(), let app, app.isActive else { reply(.init(result: .changed)); return }
                    reply(.init(editable: editable, focusedWindow: region))
                    return
                }
                choices.begin(grant)
                pending = []
                owner = grant
                expires = .now.advanced(by: .seconds(60))
                front = ""
                if query == .apps {
                    // The phone can only select an instance returned by this Mac.
                    // Never launch third-party binaries or reopen arbitrary files.
                    var presented = Set<String>()
                    for current in NSWorkspace.shared.runningApplications.sorted(by: {
                        ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "")
                            == .orderedAscending
                    })
                    where current.activationPolicy == .regular && !current.isTerminated
                        && current.processIdentifier != getpid()
                    {
                        guard let name = current.localizedName, let bundle = current.bundleIdentifier,
                            let path = current.bundleURL?.resolvingSymlinksInPath().path,
                            path.hasPrefix("/Applications/") || path.hasPrefix("/System/Applications/"),
                            presented.count < 28, presented.insert(bundle).inserted
                        else { continue }
                        add(DeskRow(name, current.isActive ? "Active now" : "Switch to app"), .running(current))
                    }
                    // Fixed, system-owned locations. Never resolve peer-provided bundle IDs or URLs.
                    for title in [
                        "Finder", "Safari", "Notes", "Calendar", "Reminders", "Mail", "Messages", "Music",
                        "Photos", "Preview", "TextEdit", "Calculator", "Maps", "Activity Monitor",
                        "System Settings", "Terminal",
                    ] {
                        let base =
                            switch title {
                            case "Finder": "/System/Library/CoreServices"
                            case "Safari": "/Applications"
                            case "Activity Monitor", "Terminal": "/System/Applications/Utilities"
                            default: "/System/Applications"
                            }
                        let url = URL(fileURLWithPath: base).appendingPathComponent(title + ".app")
                        let systemURL = url.resolvingSymlinksInPath()
                        guard systemURL.path.hasPrefix("/System/"),
                            let bundle = Bundle(url: systemURL),
                            let identifier = bundle.bundleIdentifier, identifier.hasPrefix("com.apple."),
                            !presented.contains(identifier)
                        else { continue }
                        add(DeskRow(title, "Open app"), .app(systemURL))
                    }
                } else if query == .windows {
                    let deadline = ContinuousClock.now.advanced(by: .milliseconds(900))
                    for app in NSWorkspace.shared.runningApplications
                    where app.activationPolicy == .regular && app.processIdentifier != getpid() {
                        if .now > deadline || pending.count >= 80 { break }
                        let root = AXUIElementCreateApplication(app.processIdentifier)
                        guard let name = app.localizedName else { continue }
                        let windows: [AXUIElement] = read(root, kAXWindowsAttribute) ?? []
                        for (index, window) in windows.prefix(10).enumerated() {
                            guard isWindow(window) else { continue }
                            let here = onScreen(window, display)
                            add(
                                DeskRow(name, "Window \(index + 1) · " + (here ? "Show" : "Move here")),
                                .window(app.processIdentifier, window))
                        }
                    }
                } else if let app, app.processIdentifier != getpid() {
                    let root = AXUIElementCreateApplication(app.processIdentifier)
                    if focusedOnScreen(root, display), let bar = element(root, kAXMenuBarAttribute) {
                        front = DeskRow.clean(app.localizedName ?? "", 72)
                        let deadline = ContinuousClock.now.advanced(by: .milliseconds(950))
                        // Do not list Recent Items, document names, or the Apple menu.
                        for parent in children(bar).dropFirst().prefix(18) {
                            if .now > deadline { break }
                            guard let category: String = read(parent, kAXTitleAttribute),
                                let menu = children(parent).first
                            else { continue }
                            for item in children(menu).prefix(80) {
                                if .now > deadline || pending.count >= 160 { break }
                                guard let keys = keyLabel(item), let title: String = read(item, kAXTitleAttribute),
                                    read(item, kAXEnabledAttribute) == true
                                else { continue }
                                add(
                                    DeskRow(title, category, keys),
                                    .command(app.processIdentifier, item, title, keys))
                            }
                        }
                    }
                }
                var answer = page()
                if query == .apps { answer.health = HealthSharing.controllerSummary(for: healthApproval) }
                reply(check() && answer.valid ? answer : .init(result: .denied))
            }
        }

        private func add(_ row: DeskRow, _ target: Target) {
            guard !row.title.isEmpty else { return }
            choices.add(row, target)
            pending.append(row)
        }
        private func page() -> DeskPage {
            var result = DeskPage(name: front, next: UUID())
            if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue()
            {
                result.plugged = source as String == kIOPSACPowerValue
                let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] ?? []
                for item in sources {
                    guard
                        let info = IOPSGetPowerSourceDescription(snapshot, item)?.takeUnretainedValue()
                            as? [String: Any],
                        info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                        let value = info[kIOPSCurrentCapacityKey] as? Int,
                        let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0, (0...maximum).contains(value)
                    else { continue }
                    result.battery = Int((Double(value) * 100 / Double(maximum)).rounded())
                }
            }
            while let row = pending.first, result.append(row) { pending.removeFirst() }
            if pending.isEmpty { result.next = nil }
            continuation = result.next
            return result
        }

        private func read<T>(_ item: AXUIElement, _ key: String) -> T? {
            AXUIElementSetMessagingTimeout(item, 0.08)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
            return value as? T
        }
        private func children(_ item: AXUIElement) -> [AXUIElement] { read(item, kAXChildrenAttribute) ?? [] }
        private func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
            guard let value: CFTypeRef = read(item, key), CFGetTypeID(value) == AXUIElementGetTypeID() else {
                return nil
            }
            return (value as! AXUIElement)
        }
        private func frame(of window: AXUIElement) -> CGRect? {
            var point = CGPoint.zero
            var size = CGSize.zero
            guard let p: CFTypeRef = read(window, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
                let s: CFTypeRef = read(window, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
                AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size)
            else { return nil }
            return CGRect(origin: point, size: size)
        }
        // Fit only the first normal window of the foreground app. Never
        // substitute another window when the front one is off the shared screen.
        private func visibleRegion(_ app: NSRunningApplication, display: CGDirectDisplayID) -> CGRect? {
            guard app.isActive, CGPreflightScreenCaptureAccess(),
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                         kCGNullWindowID) as? [[String: Any]]
            else { return nil }
            return Self.visibleRegion(windows, owner: app.processIdentifier, on: CGDisplayBounds(display))
        }

        static func visibleRegion(_ windows: [[String: Any]], owner: pid_t, on screen: CGRect) -> CGRect? {
            guard let front = windows.first(where: {
                $0[kCGWindowOwnerPID as String] as? pid_t == owner &&
                $0[kCGWindowLayer as String] as? Int == 0 &&
                ($0[kCGWindowAlpha as String] as? Double ?? 0) > 0
            }), let bounds = front[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return DesktopCoordinates.window(rect, on: screen)
        }

        private func focusedRegion(_ app: NSRunningApplication, display: CGDirectDisplayID) -> CGRect? {
            guard app.processIdentifier != getpid(),
                let window = element(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute),
                isWindow(window), let region = frame(of: window) else { return nil }
            return DesktopCoordinates.window(region, on: CGDisplayBounds(display))
        }
        private func onScreen(_ window: AXUIElement, _ display: CGDirectDisplayID) -> Bool {
            guard let rect = frame(of: window) else { return false }
            return CGDisplayBounds(display).contains(CGPoint(x: rect.midX, y: rect.midY))
        }
        private func focusedOnScreen(_ root: AXUIElement, _ display: CGDirectDisplayID) -> Bool {
            guard let window = element(root, kAXFocusedWindowAttribute) else { return false }
            return onScreen(window, display)
        }
        private func isWindow(_ window: AXUIElement) -> Bool {
            read(window, kAXSubroleAttribute) == kAXStandardWindowSubrole
                && read(window, kAXMinimizedAttribute) == false
        }
        private func isEditable(_ app: NSRunningApplication, display: CGDirectDisplayID) -> Bool {
            guard app.processIdentifier != getpid() else { return false }
            let root = AXUIElementCreateApplication(app.processIdentifier)
            guard focusedOnScreen(root, display), let field = element(root, kAXFocusedUIElementAttribute),
                let role: String = read(field, kAXRoleAttribute),
                [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
                read(field, kAXSubroleAttribute) != kAXSecureTextFieldSubrole,
                read(field, kAXEnabledAttribute) == true
            else { return false }
            var editable: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(field, kAXValueAttribute as CFString, &editable) == .success
                && editable.boolValue
        }

        private func keyLabel(_ item: AXUIElement) -> String? {
            guard let key: String = read(item, kAXMenuItemCmdCharAttribute), key.count == 1,
                let flags: Int = read(item, kAXMenuItemCmdModifiersAttribute), (0..<8).contains(flags)
            else { return nil }
            return (flags & 4 != 0 ? "⌃" : "") + (flags & 2 != 0 ? "⌥" : "") + (flags & 1 != 0 ? "⇧" : "") + "⌘"
                + key.uppercased()
        }

        private func perform(
            _ target: Target, display: CGDirectDisplayID, check: @escaping @Sendable () -> Bool,
            reply: @escaping @Sendable (DeskPage) -> Void
        ) {
            switch target {
            case .running(let app):
                guard !app.isTerminated, app.activationPolicy == .regular,
                    NSRunningApplication(processIdentifier: app.processIdentifier) == app, check()
                else {
                    reply(.init(result: .changed))
                    return
                }
                reply(.init(result: app.activate() ? .done : .failed))
            case .app(let url):
                guard check() else {
                    reply(.init(result: .denied))
                    return
                }
                NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, error in
                    reply(.init(result: app != nil && error == nil ? .done : .failed))
                }
            case .command(let pid, let item, let title, let keys):
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                    focusedOnScreen(AXUIElementCreateApplication(pid), display),
                    read(item, kAXTitleAttribute) == title,
                    keyLabel(item) == keys, read(item, kAXEnabledAttribute) == true, check()
                else {
                    reply(.init(result: .changed))
                    return
                }
                reply(
                    .init(
                        result: AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                            ? .done : .failed))
            case .window(let pid, let item):
                guard let app = NSRunningApplication(processIdentifier: pid), isWindow(item), check()
                else {
                    reply(.init(result: .changed))
                    return
                }
                if !onScreen(item, display) {
                    let rect = CGDisplayBounds(display)
                    var point = CGPoint(x: rect.minX + 10, y: rect.minY + 36)
                    guard let position = AXValueCreate(.cgPoint, &point), check(),
                        AXUIElementSetAttributeValue(item, kAXPositionAttribute as CFString, position) == .success
                    else {
                        reply(.init(result: .failed))
                        return
                    }
                    var size = CGSize(width: max(320, rect.width - 20), height: max(240, rect.height - 90))
                    if let fit = AXValueCreate(.cgSize, &size), check() {
                        AXUIElementSetAttributeValue(item, kAXSizeAttribute as CFString, fit)
                    }
                }
                guard check() else {
                    reply(.init(result: .denied))
                    return
                }
                let raised = AXUIElementPerformAction(item, kAXRaiseAction as CFString) == .success
                if check() { app.activate() }
                reply(.init(result: raised ? .done : .failed))
            }
        }
    }
#endif
