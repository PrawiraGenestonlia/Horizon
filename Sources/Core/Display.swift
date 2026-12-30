#if os(macOS)
    import AppKit
    #if HORIZON_LOCAL_DISPLAY
        import LocalDisplay
    #endif
    import ScreenCaptureKit
    import IOKit.pwr_mgt
    import os
    import ColorSync

    /// Select a future display without creating a stream or reading pixels.
    @MainActor public final class AccessDisplayPicker: NSObject, SCContentSharingPickerObserver {
        private var callback: ((UUID?) -> Void)?

        public func present(_ completion: @escaping (UUID?) -> Void) {
            guard callback == nil else { return }
            callback = completion
            let picker = SCContentSharingPicker.shared
            var configuration = SCContentSharingPickerConfiguration()
            configuration.allowedPickerModes = [.singleDisplay]
            configuration.allowsChangingSelectedContent = false
            picker.defaultConfiguration = configuration
            picker.add(self)
            picker.isActive = true
            picker.present(using: .display)
        }

        public func stop() {
            guard callback != nil else { return }
            callback = nil
            SCContentSharingPicker.shared.remove(self)
            SCContentSharingPicker.shared.isActive = false
        }

        private func finish(_ display: UUID?) {
            let completed = callback
            stop()
            completed?(display)
        }

        nonisolated public func contentSharingPicker(
            _ picker: SCContentSharingPicker, didCancelFor stream: SCStream?
        ) {
            Task { @MainActor in self.finish(nil) }
        }
        nonisolated public func contentSharingPickerStartDidFailWithError(_ error: Error) {
            Task { @MainActor in self.finish(nil) }
        }
        nonisolated public func contentSharingPicker(
            _ picker: SCContentSharingPicker,
            didUpdateWith filter: SCContentFilter, for stream: SCStream?
        ) {
            let display: UUID?
            if stream == nil, filter.style == .display, filter.includedDisplays.count == 1,
                let screen = filter.includedDisplays.first
            {
                display = DisplayPicker.identifier(screen.displayID)
            } else {
                display = nil
            }
            Task { @MainActor in self.finish(display) }
        }
    }

    /// WindowServer sends a global layout notification even when only a
    /// physical monitor changed. Retain a workspace only if its own surface
    /// is still live, separate and exactly the size the phone negotiated.
    struct WorkspaceSurface: Equatable, Sendable {
        let id: CGDirectDisplayID
        let identity: UUID
        let width, height: Int
        func matches(_ current: Self?, active: Bool, mirrored: Bool, unlocked: Bool) -> Bool {
            unlocked && active && !mirrored && current == self
        }
        static func current(_ id: CGDirectDisplayID) -> Self? {
            guard let identity = DisplayPicker.identifier(id) else { return nil }
            let mode = CGDisplayCopyDisplayMode(id)
            return Self(
                id: id, identity: identity,
                width: mode?.pixelWidth ?? CGDisplayPixelsWide(id),
                height: mode?.pixelHeight ?? CGDisplayPixelsHigh(id))
        }
        var usable: Bool {
            matches(
                Self.current(id),
                active: CGDisplayIsOnline(id) != 0 && CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0,
                mirrored: CGDisplayIsInMirrorSet(id) != 0, unlocked: HostConsole.access == .desktop)
        }

        // Only a virtual workspace is encoded at the exact surface size.
        // A restored display may be downscaled by the video quality policy.
        func acceptsFrame(width: Int, height: Int, virtual: Bool) -> Bool {
            StreamQuality.format(width: width, height: height) != nil
                && (!virtual || self.width == width && self.height == height)
        }
    }

    /// Resolve the original physical display again after wake. A missing, mirrored
    /// or ambiguous display is never permission to share a different screen.
    struct SavedScreen: Equatable, Sendable {
        let id: CGDirectDisplayID
        let identity: UUID
        let asleep: Bool
        let active: Bool
        let mirrored: Bool
        var builtIn = false

        static func isSinglePanel(_ identity: UUID, screens: [Self]?) -> Bool {
            guard let screens, identity != ViewerSettings.phoneWorkspace else { return false }
            let matches = screens.filter { $0.identity == identity }
            return matches.count == 1 && matches[0].builtIn && !matches[0].mirrored
        }

        static func builtInBackup(excluding primary: UUID, screens: [Self]) -> UUID? {
            let panels = screens.filter(\.builtIn)
            guard primary != ViewerSettings.phoneWorkspace, panels.count == 1, let panel = panels.first,
                panel.identity != primary, panel.identity != ViewerSettings.phoneWorkspace,
                !screens.contains(where: \.mirrored),
                screens.filter({ $0.identity == panel.identity }).count == 1
            else { return nil }
            return panel.identity
        }

        /// Only a complete inventory with the primary absent may select a
        /// previously approved backup. A sleeping primary is still present.
        static func preferred(
            primary: UUID, backup: UUID?, screens: [Self]?, workspaceSupported: Bool
        ) -> UUID {
            guard let backup, let screens, !screens.contains(where: { $0.identity == primary }),
                validatesBackup(backup, primary: primary, screens: screens, workspaceSupported: workspaceSupported)
            else { return primary }
            return backup
        }

        enum Step: Equatable {
            case unavailable, wake, wait
            case capture(CGDirectDisplayID)
        }

        /// WindowServer and ScreenCaptureKit publish different snapshots during a
        /// hot-plug. Wait briefly for an absent panel without ever substituting
        /// the main display. A normal restore is still immediate.
        struct Restore {
            let identity: UUID
            let graceEnd: ContinuousClock.Instant
            private var settling = false
            private var candidate: CGDirectDisplayID?

            init(_ identity: UUID, now: ContinuousClock.Instant = .now) {
                self.identity = identity
                graceEnd = now + .seconds(2)
            }

            mutating func next(
                _ screens: [SavedScreen]?, authorized: Bool, requested: Bool, displaySleep: Bool,
                allowWakeProbe: Bool = false,
                now: ContinuousClock.Instant = .now
            ) -> Step {
                guard authorized, identity != ViewerSettings.phoneWorkspace else { return .unavailable }
                // A login item can start after a powered-down monitor has
                // vanished. Only a new authenticated Desktop request may
                // make this one attempt. A failed enumeration isn't empty.
                if allowWakeProbe && !requested && screens?.isEmpty == true {
                    settling = true
                    candidate = nil
                    return .wake
                }
                let step = screens.map {
                    SavedScreen.restoreStep(
                        for: identity, among: $0, desktopAllowed: true, wakeRequested: requested,
                        displaySleep: requested || displaySleep)
                } ?? .wait
                if case .capture(let id) = step {
                    guard !settling || candidate == id else {
                        candidate = id
                        return .wait
                    }
                    return step
                }
                candidate = nil
                settling = true
                if step == .unavailable, now < graceEnd, let screens,
                    !screens.contains(where: { $0.identity == identity || $0.mirrored }) {
                    return .wait
                }
                return step
            }
        }

        /// The host's one-second availability poll and the capture picker
        /// must agree about an in-flight wake. This never authorizes capture.
        struct Wake: Equatable, Sendable {
            let identity: UUID
            let deadline: ContinuousClock.Instant

            func pending(for saved: UUID?, now: ContinuousClock.Instant = .now) -> Bool {
                saved == identity && identity != ViewerSettings.phoneWorkspace && now < deadline
            }
        }

        static func step(
            for saved: UUID, among screens: [Self], desktopAllowed: Bool, wakeRequested: Bool
        ) -> Step {
            guard desktopAllowed, saved != ViewerSettings.phoneWorkspace else { return .unavailable }
            let matches = screens.filter { $0.identity == saved }
            guard matches.count == 1, let screen = matches.first, !screen.mirrored else { return .unavailable }
            if screen.asleep { return wakeRequested ? .wait : .wake }
            return screen.active ? .capture(screen.id) : .wait
        }

        /// A sleeping external display can leave both AppKit and Core Graphics.
        /// A power event permits one wake attempt, never capture of a substitute.
        /// The final capture check always uses step(), with no grace period.
        static func restoreStep(
            for saved: UUID, among screens: [Self], desktopAllowed: Bool, wakeRequested: Bool,
            displaySleep: Bool = false
        ) -> Step {
            guard desktopAllowed, saved != ViewerSettings.phoneWorkspace else { return .unavailable }
            if !screens.contains(where: { $0.identity == saved }) {
                // A cold launch can miss the sleep notification and have no main display.
                // An empty inventory alone is not evidence that anything is asleep.
                let sleeping = displaySleep || (!screens.isEmpty && screens.allSatisfy(\.asleep))
                if wakeRequested && (screens.isEmpty || sleeping) { return .wait }
                if sleeping, !screens.contains(where: { $0.active && !$0.asleep }) { return .wake }
                return .unavailable
            }
            let next = step(for: saved, among: screens, desktopAllowed: true, wakeRequested: wakeRequested)
            if next == .wait, !wakeRequested { return .wake }
            return next
        }

        static func hold(
            for saved: UUID, screens: [Self], displaySleep: Bool, workspaceSupported: Bool
        ) -> ServerVitals.DesktopHold? {
            if saved == ViewerSettings.phoneWorkspace { return workspaceSupported ? nil : .workspace }
            if screens.contains(where: { $0.identity == saved && $0.mirrored }) { return .mirror }
            let next = restoreStep(
                for: saved, among: screens, desktopAllowed: true, wakeRequested: false, displaySleep: displaySleep)
            return next == .unavailable ? .display : nil
        }

        /// A pinned built-in backup must remain a physical built-in panel even
        /// after wake. A returning primary never moves an ongoing session.
        static func validatesBackup(
            _ candidate: UUID, primary: UUID, screens: [Self]?, workspaceSupported: Bool
        ) -> Bool {
            guard let screens, candidate != primary, primary != ViewerSettings.phoneWorkspace,
                !screens.contains(where: \.mirrored) else { return false }
            if candidate == ViewerSettings.phoneWorkspace { return workspaceSupported }
            return builtInBackup(excluding: primary, screens: screens) == candidate
        }

        static func externalDisplay(in screens: [Self]?, matching identity: UUID? = nil) -> Bool {
            guard let screens else { return false }
            let candidates = screens.filter { identity == nil || $0.identity == identity }
            guard identity == nil || candidates.count == 1 else { return false }
            return candidates.contains {
                !$0.builtIn && $0.active && !$0.asleep && !$0.mirrored && $0.identity != ViewerSettings.phoneWorkspace
            }
        }

        /// A failed or partial enumeration isn't proof that the saved screen is gone.
        static var inventory: [Self]? {
            var ids = [CGDirectDisplayID](repeating: 0, count: 64)
            var count: UInt32 = 0
            guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
                Int(count) < ids.count
            else { return nil }
            var screens: [Self] = []
            for id in ids.prefix(Int(count)) {
                guard let identity = DisplayPicker.identifier(id), CGDisplayIsOnline(id) != 0 else { return nil }
                screens.append(Self(
                    id: id, identity: identity, asleep: CGDisplayIsAsleep(id) != 0,
                    active: CGDisplayIsActive(id) != 0, mirrored: CGDisplayIsInMirrorSet(id) != 0,
                    builtIn: CGDisplayIsBuiltin(id) != 0))
            }
            return screens
        }
    }

    /// Display availability narrows an existing grant. A missing monitor may return
    /// after sign-in. It never authorizes an alternate screen or a desktop handoff.
    struct MonitorDisplayCheck: Equatable, Sendable {
        let hold: ServerVitals.DesktopHold?
        let allowsUnlock: Bool
        var backup: ServerVitals.DesktopBackup? = nil
        var mayTryWake = false

        static let busy = Self(hold: .busy, allowsUnlock: false)

        static func resolve(
            saved: UUID?, screens: [SavedScreen]?, busy: Bool, workspaceSupported: Bool,
            displaySleep: Bool, locked: Bool, recording: Bool, backup: UUID? = nil
        ) -> Self {
            guard !busy else { return .busy }
            guard let primary = saved else { return Self(hold: nil, allowsUnlock: false) }
            guard recording else { return Self(hold: .recording, allowsUnlock: false) }
            let saved = SavedScreen.preferred(
                primary: primary, backup: backup, screens: screens, workspaceSupported: workspaceSupported)
            if saved == ViewerSettings.phoneWorkspace {
                guard workspaceSupported else { return Self(hold: .workspace, allowsUnlock: false) }
            } else {
                guard let screens else { return Self(hold: .display, allowsUnlock: false) }
                if !locked && screens.isEmpty && !displaySleep {
                    return Self(hold: .display, allowsUnlock: false, mayTryWake: true)
                }
                // A wake hint is sufficient for a desktop restore attempt only
                // after unlock. The phone must know if the display is missing now.
                if locked && !screens.contains(where: { $0.identity == saved }) {
                    return Self(hold: .display, allowsUnlock: !screens.contains(where: \.mirrored))
                }
                if let hold = SavedScreen.hold(
                    for: saved, screens: screens, displaySleep: displaySleep, workspaceSupported: workspaceSupported)
                {
                    return Self(hold: hold, allowsUnlock: false)
                }
            }
            return Self(
                hold: nil, allowsUnlock: locked,
                backup: saved == primary ? nil : (saved == ViewerSettings.phoneWorkspace ? .workspace : .builtIn))
        }
    }

    // First selection always uses the system picker. Restore only an explicitly saved display.
    public final class DisplayPicker: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate,
        @unchecked Sendable
    {
        private weak var session: PrivateSession?
        private let converter = PCMEncoder()
        @MainActor private var shareSound = false
        @MainActor public private(set) var privateWindow = false
        @MainActor public private(set) var workspaceID: CGDirectDisplayID?
        @MainActor public var isWorkspace: Bool { workspaceID != nil }
        private let surface = OSAllocatedUnfairLock<WorkspaceSurface?>(initialState: nil)
        // Manually picked windows and replacement displays never inherit
        // a previous display's approval to resume after a gap.
        private let restoredScreen = OSAllocatedUnfairLock<WorkspaceSurface?>(initialState: nil)
        private let currentStream = OSAllocatedUnfairLock<ObjectIdentifier?>(initialState: nil)
        @MainActor private var startingWorkspace = false
        @MainActor private var waitingForSelection = false
        // Select once while the comparison code is visible. The filter is held
        // on this picker only. It cannot start a stream or expose its title.
        @MainActor private var preparation: ((Bool) -> Void)?
        @MainActor private var preparedFilter: SCContentFilter?
        @MainActor private var awaitingApproval = false

        @MainActor public func prepare(window: Bool, sound: Bool, completion: @escaping (Bool) -> Void) {
            guard session?.phase == .approval, !installed, !choosing else {
                completion(false)
                return
            }
            awaitingApproval = true
            preparation = completion
            privateWindow = window
            install(sound: sound && !window)
            SCContentSharingPicker.shared.present(using: window ? .window : .display)
        }

        @MainActor public func startPrepared(askedToSave: Bool) -> Bool {
            guard let session, session.canChooseDisplay, installed, awaitingApproval, preparation == nil,
                let filter = preparedFilter,
                PairSource.mayStart(askedToSave: askedToSave, response: session.pairing)
            else { return false }
            // Stay gated until that exact filter is consumed on the main actor.
            apply(Selection(value: filter, target: nil), confirmed: true)
            return true
        }
        @MainActor public var choosing: Bool { startingWorkspace || waitingForSelection }
        #if HORIZON_LOCAL_DISPLAY
            @MainActor private var workspace: HZPhoneDisplay?
            public static let supportsWorkspace = true
        #else
            public static let supportsWorkspace = false
        #endif

        @MainActor public func chooseWindow() {
            guard session?.canChooseDisplay == true, !installed, !choosing else { return }
            privateWindow = true
            install(sound: false)
            SCContentSharingPicker.shared.present(using: .window)
        }

        @MainActor public func startWorkspace() async -> Bool {
            #if HORIZON_LOCAL_DISPLAY
                guard HostConsole.access == .desktop, !choosing, !installed, session?.canChooseDisplay == true,
                    CGPreflightScreenCaptureAccess()
                else { return false }
                startingWorkspace = true
                defer { startingWorkspace = false }
                for _ in 0..<8 where session?.supportsPortrait != true {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                guard !Task.isCancelled, let link = session, link.canChooseDisplay, HostConsole.access == .desktop
                else { return false }
                let preset = link.workspaceQuality
                guard
                    let monitor = HZPhoneDisplay(
                        pixelWidth: UInt32(preset.width), pixelHeight: UInt32(preset.height))
                else { return false }
                let id = monitor.displayID
                // Wait for the WindowServer and capture inventory to agree. Never
                // capture the default screen or a display mirroring another screen.
                let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                while ContinuousClock.now < deadline {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return false }
                    guard !Task.isCancelled, session?.canChooseDisplay == true, !installed,
                        HostConsole.access == .desktop, CGPreflightScreenCaptureAccess()
                    else { return false }
                    guard let target = WorkspaceSurface.current(id), target.usable,
                        target.width == preset.width, target.height == preset.height,
                        let content = try? await SCShareableContent.excludingDesktopWindows(
                            true, onScreenWindowsOnly: true),
                        let display = content.displays.first(where: { $0.displayID == id }),
                        !Task.isCancelled, ContinuousClock.now < deadline,
                        session?.canChooseDisplay == true, target.usable, CGPreflightScreenCaptureAccess()
                    else { continue }
                    surface.withLock { $0 = target }
                    workspace = monitor
                    workspaceID = id
                    quality = preset
                    install(sound: false)
                    contentSharingPicker(
                        .shared, didUpdateWith: SCContentFilter(display: display, excludingWindows: []), for: nil)
                    return true
                }
            #endif
            return false
        }
        private let output = DispatchQueue(label: "Horizon.capture", qos: .userInteractive)
        // Never queue a 10 ms audio callback behind work on a 4K frame.
        // This serial queue is the sole owner of the streaming PCM converter.
        private let audioOutput = DispatchQueue(label: "Horizon.capture.audio", qos: .userInitiated)
        @MainActor private var stream: SCStream?
        @MainActor private var installed = false

        @MainActor public private(set) var selectedID: UUID?
        @MainActor private var configuration: SCStreamConfiguration?
        @MainActor private var changingSound = false
        @MainActor public func updateSound(_ enabled: Bool) async throws {
            guard !privateWindow, let stream, let configuration, !changingSound, session?.showingDisplay == true
            else {
                throw Failure.invalid("Wait for display sharing to start.")
            }
            changingSound = true
            defer { changingSound = false }
            if enabled && !shareSound {
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioOutput)
            }
            configuration.capturesAudio = enabled
            if !enabled { session?.shareAudio(false) }
            do {
                try await stream.updateConfiguration(configuration)
                if !enabled && shareSound { try stream.removeStreamOutput(self, type: .audio) }
                shareSound = enabled
                session?.shareAudio(enabled)
            } catch {
                end()
                throw error
            }
        }
        fileprivate static func identifier(_ id: CGDirectDisplayID) -> UUID? {
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
            return UUID(uuidString: CFUUIDCreateString(nil, uuid) as String)
        }
        /// A hint, never an access grant. Retain it briefly while macOS rebuilds
        /// its display list after the wake notification.
        @MainActor private static var displaySleep = false
        @MainActor private static var wakingUntil: ContinuousClock.Instant?
        @MainActor public static func screenPowerChanged(sleeping: Bool) {
            displaySleep = sleeping
            wakingUntil = sleeping ? nil : .now.advanced(by: .seconds(12))
        }
        @MainActor private static var recentlyAsleep: Bool {
            if displaySleep || wakingUntil.map({ .now < $0 }) == true { return true }
            // A login item or an update can start after the display went to
            // sleep. The notification isn't replayed to a new app process.
            let main = CGMainDisplayID()
            return main != kCGNullDirectDisplay && CGDisplayIsAsleep(main) != 0
        }

        @MainActor public static func builtInBackup(excluding primary: UUID) -> UUID? {
            guard let screens = SavedScreen.inventory else { return nil }
            return SavedScreen.builtInBackup(excluding: primary, screens: screens)
        }

        @MainActor public static func isBuiltIn(_ id: UUID) -> Bool {
            SavedScreen.isSinglePanel(id, screens: SavedScreen.inventory)
        }

        @MainActor public static func hasExternalDisplay(matching identity: UUID? = nil) -> Bool {
            SavedScreen.externalDisplay(in: SavedScreen.inventory, matching: identity)
        }

        @MainActor public static func preferredDisplay(_ primary: UUID, backup: UUID?) -> UUID {
            guard let backup else { return primary }
            return SavedScreen.preferred(
                primary: primary, backup: backup, screens: SavedScreen.inventory, workspaceSupported: supportsWorkspace)
        }

        /// Read topology only for a saved desktop. A missing or ambiguous
        /// display must never turn into a grant for a different one.
        @MainActor public static func desktopHold(
            for saved: UUID?, busy: Bool, backup: UUID? = nil
        ) -> ServerVitals.DesktopHold? {
            guard let saved else { return nil }
            return monitorDisplay(for: saved, busy: busy, backup: backup).hold
        }

        @MainActor public static func mayTryDisplayWake(for saved: UUID, backup: UUID?) -> Bool {
            HostConsole.access == .desktop && monitorDisplay(for: saved, busy: false, backup: backup).mayTryWake
        }

        @MainActor static func monitorDisplay(
            for saved: UUID, busy: Bool, backup: UUID? = nil
        ) -> MonitorDisplayCheck {
            guard !busy else { return .busy }
            let access = HostConsole.access
            return .resolve(
                saved: saved, screens: saved == ViewerSettings.phoneWorkspace ? [] : SavedScreen.inventory,
                busy: busy, workspaceSupported: supportsWorkspace, displaySleep: recentlyAsleep,
                locked: access == .locked, recording: access != .desktop || CGPreflightScreenCaptureAccess(),
                backup: backup)
        }

        @MainActor public static func savedDisplayLabel(_ id: UUID) -> String? {
            // Core Graphics may see an awakened display before AppKit has
            // published its NSScreen. Still require a unique, unmirrored UUID.
            guard let screens = SavedScreen.inventory else { return nil }
            return switch SavedScreen.restoreStep(
                for: id, among: screens, desktopAllowed: true, wakeRequested: false,
                displaySleep: recentlyAsleep)
            {
            case .wake: "Saved display asleep"
            case .capture: "Saved display"
            case .wait, .unavailable: nil
            }
        }

        @MainActor public func resume(_ id: UUID, sound: Bool) async -> Bool {
            guard id != ViewerSettings.phoneWorkspace, !choosing, !installed,
                let link = session, link.canChooseDisplay, link.displayWake == nil, HostConsole.access == .desktop,
                CGPreflightScreenCaptureAccess()
            else { return false }
            // Only an authenticated desktop request reaches this point. Discovery,
            // read-only Monitor and virtual workspaces never wake physical displays.
            var activity = IOPMAssertionID(0)
            var requested = false
            var restore = SavedScreen.Restore(id)
            let allowWakeProbe = link.canProbeMissingDisplay && link.approvedDesktop() == id
            let deadline = ContinuousClock.now.advanced(by: .seconds(12))
            link.displayWake = SavedScreen.Wake(identity: id, deadline: deadline)
            defer {
                link.displayWake = nil
                if requested { IOPMAssertionRelease(activity) }
            }
            func authorized() -> Bool {
                !Task.isCancelled && !installed && !choosing && session === link
                    && link.canChooseDisplay && HostConsole.access == .desktop
            }
            while !Task.isCancelled && ContinuousClock.now < deadline {
                switch restore.next(
                    SavedScreen.inventory, authorized: authorized(), requested: requested,
                    displaySleep: Self.recentlyAsleep, allowWakeProbe: allowWakeProbe)
                {
                case .unavailable: return false
                case .wake:
                    guard !requested else { return false }
                    guard
                        IOPMAssertionDeclareUserActivity(
                            "Open the saved display for a paired device" as CFString,
                            kIOPMUserActiveRemote, &activity) == kIOReturnSuccess
                    else { return false }
                    requested = true
                case .wait: break
                case .capture(let target):
                    if let content = try? await SCShareableContent.excludingDesktopWindows(
                        true, onScreenWindowsOnly: true),
                        let screen = content.displays.first(where: { $0.displayID == target }),
                        ContinuousClock.now < deadline, authorized(), CGPreflightScreenCaptureAccess(),
                        link.approvedDesktop() == id, let screens = SavedScreen.inventory,
                        SavedScreen.step(for: id, among: screens, desktopAllowed: true, wakeRequested: requested)
                            == .capture(target)
                    {
                        install(sound: sound)
                        apply(
                            Selection(value: SCContentFilter(display: screen, excludingWindows: []), target: nil),
                            restoring: id)
                        return true
                    }
                }
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return false }
            }
            return false
        }
        @MainActor public private(set) var quality: StreamQuality
        @MainActor public var nativeQuality: StreamQuality {
            guard let selectedID else { return .uhd }
            for screen in NSScreen.screens {
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                    Self.identifier(number.uint32Value) == selectedID,
                    let mode = CGDisplayCopyDisplayMode(number.uint32Value)
                else { continue }
                return .bestLocal(width: mode.pixelWidth, height: mode.pixelHeight, logical: screen.frame.size)
            }
            return .uhd
        }
        // Serialize configuration updates with sound changes. During the switch
        // ScreenCaptureKit can still deliver a queued frame at the previous size.
        @MainActor public func setQuality(_ target: StreamQuality) async throws {
            guard !isWorkspace, !privateWindow, target != quality, !changingSound, let configuration, let stream,
                session?.showingDisplay == true
            else { return }
            changingSound = true
            defer { changingSound = false }
            configuration.width = target.width
            configuration.height = target.height
            configuration.captureResolution = target != .hd ? .best : .automatic
            do {
                try await stream.updateConfiguration(configuration)
                quality = target
            } catch {
                configuration.width = quality.width
                configuration.height = quality.height
                configuration.captureResolution = quality != .hd ? .best : .automatic
                throw error
            }
        }
        @MainActor public init(session: PrivateSession) {
            self.session = session
            self.quality = session.quality
        }

        @MainActor public func choose(sound: Bool = false) {
            guard !isWorkspace, !privateWindow, !choosing else { return }
            if let stream, session?.showingDisplay == true {
                session?.allowControl(false)
                SCContentSharingPicker.shared.present(for: stream, using: .display)
                return
            }
            guard session?.canChooseDisplay == true, !installed else { return }
            install(sound: sound)
            SCContentSharingPicker.shared.present(using: .display)
        }
        @MainActor private func install(sound: Bool) {
            shareSound = sound
            let picker = SCContentSharingPicker.shared
            var config = SCContentSharingPickerConfiguration()
            waitingForSelection = true
            config.allowedPickerModes = privateWindow ? [.singleWindow] : [.singleDisplay]
            config.allowsChangingSelectedContent = !privateWindow && !isWorkspace
            picker.defaultConfiguration = config
            picker.add(self)
            picker.isActive = true
            installed = true
            let center = NSWorkspace.shared.notificationCenter
            for name in [
                NSWorkspace.willSleepNotification,
                NSWorkspace.sessionDidResignActiveNotification,
            ] {
                center.addObserver(self, selector: #selector(end), name: name, object: nil)
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(layoutChanged),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)

        }

        @objc private func layoutChanged() {
            // Display wake can deliver a second layout event after capture starts.
            // Ignore it only if the exact approved surface is still safe to share.
            let target = surface.withLock { $0 } ?? restoredScreen.withLock { $0 }
            guard let target, target.usable else {
                end()
                return
            }
        }

        @objc private func end() { session?.stop() }

        @MainActor public func stop() {
            guard installed else { return }
            installed = false
            currentStream.withLock { $0 = nil }
            preparation = nil
            preparedFilter = nil
            awaitingApproval = false
            waitingForSelection = false
            privateWindow = false
            surface.withLock { $0 = nil }
            restoredScreen.withLock { $0 = nil }
            workspaceID = nil
            #if HORIZON_LOCAL_DISPLAY
                workspace = nil
            #endif
            NSWorkspace.shared.notificationCenter.removeObserver(self)
            NotificationCenter.default.removeObserver(self)
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            stream?.stopCapture(completionHandler: nil)
            stream = nil
        }

        public func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
            Task { @MainActor in
                guard self.stream == nil else { return }
                let callback = self.preparation
                let waiting = self.awaitingApproval
                self.stop()
                if let callback { callback(false) } else if waiting { self.end() }
            }
        }
        public func contentSharingPickerStartDidFailWithError(_ error: Error) { end() }

        // Pass the picker-provided filter to the main actor exactly once. The
        // delegate does not access it again and the app never mutates it.
        private struct Selection: @unchecked Sendable {
            let value: SCContentFilter
            let target: SCStream?
        }
        public func contentSharingPicker(
            _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
        ) {
            apply(Selection(value: filter, target: stream))
        }

        private func apply(_ selection: Selection, confirmed: Bool = false, restoring: UUID? = nil) {
            Task { @MainActor in
                let filter = selection.value
                guard self.installed else { return }
                if confirmed {
                    guard self.awaitingApproval, self.preparedFilter === filter, self.preparation == nil,
                        self.session?.canChooseDisplay == true
                    else {
                        self.end()
                        return
                    }
                    self.awaitingApproval = false
                    self.preparedFilter = nil
                } else if self.awaitingApproval {
                    guard let callback = self.preparation, self.session?.phase == .approval,
                        selection.target == nil, self.preparedFilter == nil,
                        self.privateWindow
                            ? filter.style == .window && filter.includedWindows.count == 1
                            : filter.style == .display && filter.includedDisplays.count == 1
                    else {
                        self.end()
                        return
                    }
                    self.preparedFilter = filter
                    self.preparation = nil
                    callback(true)
                    return
                }
                guard self.session?.phase == .active else { return }
                let display = filter.includedDisplays.first
                if (restoring != nil || self.workspaceID != nil), let session = self.session,
                    !session.canStartPinnedBackup(restoring ?? ViewerSettings.phoneWorkspace)
                {
                    self.end()
                    return
                }
                if let restoring {
                    guard let display, let screens = SavedScreen.inventory,
                        SavedScreen.step(
                            for: restoring, among: screens,
                            desktopAllowed: HostConsole.access == .desktop, wakeRequested: true)
                            == .capture(display.displayID),
                        let target = WorkspaceSurface.current(display.displayID),
                        target.identity == restoring, target.usable
                    else {
                        self.end()
                        return
                    }
                    self.restoredScreen.withLock { $0 = target }
                }
                if self.privateWindow {
                    guard self.stream == nil, filter.style == .window, filter.includedWindows.count == 1
                    else {
                        self.end()
                        return
                    }
                } else {
                    guard filter.style == .display, filter.includedDisplays.count == 1, let display
                    else {
                        self.end()
                        return
                    }
                    if let id = self.workspaceID {
                        guard self.stream == nil, display.displayID == id,
                            self.surface.withLock({ $0 })?.usable == true
                        else {
                            self.end()
                            return
                        }
                    }
                }
                if let active = self.stream {
                    guard let display, selection.target === active, self.session?.showingDisplay == true else {
                        return
                    }
                    self.session?.allowControl(false)
                    self.restoredScreen.withLock { $0 = nil }
                    do {
                        try await active.updateContentFilter(filter)
                        guard self.installed, self.stream === active else { return }
                        self.selectedID = Self.identifier(display.displayID)
                        self.session?.selectDisplay(
                            display.displayID, sound: self.shareSound, workspace: self.isWorkspace)
                    } catch { self.end() }
                    return
                }
                guard selection.target == nil, self.session?.canChooseDisplay == true else { return }
                if self.privateWindow, let window = filter.includedWindows.first, let link = self.session {
                    self.quality = link.privateWindowQuality(for: window.frame.size)
                }
                let config = SCStreamConfiguration()
                config.width = quality.width
                config.height = quality.height
                config.captureResolution = quality != .hd ? .best : .automatic
                config.scalesToFit = true
                config.preservesAspectRatio = true
                config.backgroundColor = .black
                config.showsCursor = !self.privateWindow
                config.includeChildWindows = false
                config.ignoreShadowsSingleWindow = self.privateWindow
                config.queueDepth = 4
                // Let capture deliver the hardware encoder's native input on
                // 4K starts. Keep the negotiated pixel format for the stream's lifetime.
                config.pixelFormat =
                    quality != .hd ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange : kCVPixelFormatType_32BGRA
                if quality != .hd { config.colorMatrix = kCVImageBufferYCbCrMatrix_ITU_R_709_2 }
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.capturesAudio = self.shareSound
                config.excludesCurrentProcessAudio = true
                config.sampleRate = 48000
                config.channelCount = 2
                config.captureMicrophone = false
                config.streamName = "Horizon"
                let capture = SCStream(filter: filter, configuration: config, delegate: self)
                self.configuration = config
                self.stream = capture
                let captureID = ObjectIdentifier(capture)
                self.currentStream.withLock { $0 = captureID }
                do {
                    if self.privateWindow {
                        self.selectedID = nil
                        self.session?.selectPrivateWindow()
                    } else if let display {
                        self.selectedID =
                            self.isWorkspace ? ViewerSettings.phoneWorkspace : Self.identifier(display.displayID)
                        self.session?.selectDisplay(
                            display.displayID, sound: self.shareSound, workspace: self.isWorkspace)
                    } else {
                        self.end()
                        return
                    }
                    if self.shareSound {
                        try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.audioOutput)
                    }
                    try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.output)
                    try await capture.startCapture()
                    self.waitingForSelection = false
                    if !self.installed || self.session?.phase != .active { try? await capture.stopCapture() }
                } catch { self.end() }
            }
        }

        private func isCurrent(_ stream: SCStream) -> Bool {
            let id = ObjectIdentifier(stream)
            return currentStream.withLock { $0 == id }
        }
        public func stream(_ stream: SCStream, didStopWithError error: Error) {
            if isCurrent(stream) { end() }
        }
        // Never restart a stopped stream. Pause input and media for at most
        // two seconds, then require the same stream, surface and fresh frame.
        private func interrupted(_ stream: SCStream) {
            guard isCurrent(stream) else { return }
            let workspace = surface.withLock { $0 }
            guard let target = workspace ?? restoredScreen.withLock({ $0 }),
                target.usable, CGPreflightScreenCaptureAccess()
            else {
                end()
                return
            }
            session?.pauseWorkspaceFrames(virtual: workspace != nil)
        }
        public func streamDidBecomeInactive(_ stream: SCStream) { interrupted(stream) }
        public func stream(
            _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
        ) {
            guard isCurrent(stream) else { return }
            if type == .audio {
                guard session?.workspacePaused != true,
                    var description = sampleBuffer.formatDescription?.audioStreamBasicDescription,
                    let format = AVAudioFormat(streamDescription: &description)
                else { return }
                try? sampleBuffer.withAudioBufferList { list, _ in
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer)
                    else { return }
                    converter.encode(buffer) { session?.sendSound($0) }
                }
                return
            }
            guard type == .screen, sampleBuffer.isValid,
                let entries = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                let raw = entries.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
            else {
                end()
                return
            }
            if status == .idle || status == .started { return }
            if status == .blank || status == .suspended {
                interrupted(stream)
                return
            }
            guard status == .complete, let buffer = sampleBuffer.imageBuffer,
                StreamQuality.format(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
                    != nil
            else {
                end()
                return
            }
            if session?.workspacePaused == true {
                let workspace = surface.withLock { $0 }
                guard let target = workspace ?? restoredScreen.withLock({ $0 }),
                    target.usable, CGPreflightScreenCaptureAccess(),
                    target.acceptsFrame(
                        width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                        virtual: workspace != nil)
                else {
                    end()
                    return
                }
                session?.resumeWorkspaceFrames()
            }
            session?.updateDisplay(Frame(buffer: buffer, id: 0, stamp: now()))
        }
    }
#endif
