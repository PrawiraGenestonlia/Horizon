#if os(iOS)
    import AppIntents
    import Observation

    @MainActor @Observable final class ShortcutLaunch {
        static let shared = ShortcutLaunch()
        var request: ContinuousClock.Instant?
        var monitoring = false
    }

    struct ConnectSavedMac: AppIntent {
        static let title: LocalizedStringResource = "Connect to Saved Mac"
        static let description = IntentDescription(
            "Reconnect to your saved desktop or favorite after verifying your identity.")
        static var supportedModes: IntentModes { .foreground }
        static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

        @MainActor
        func perform() async throws -> some IntentResult {
            ShortcutLaunch.shared.monitoring = false
            ShortcutLaunch.shared.request = .now
            return .result()
        }
    }

    struct MonitorSavedMac: AppIntent {
        static let title: LocalizedStringResource = "Check Mac Health"
        static let description = IntentDescription(
            "Check your favorite server’s health without opening the desktop. Verify your identity first.")
        static var supportedModes: IntentModes { .foreground }
        static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

        @MainActor func perform() async throws -> some IntentResult {
            ShortcutLaunch.shared.monitoring = true
            ShortcutLaunch.shared.request = .now
            return .result()
        }
    }

    struct HorizonShortcuts: AppShortcutsProvider {
        static var appShortcuts: [AppShortcut] {
            AppShortcut(
                intent: MonitorSavedMac(),
                phrases: ["Check Mac health with \(.applicationName)", "Monitor my Mac in \(.applicationName)"],
                shortTitle: "Check Mac Health", systemImageName: "waveform.path.ecg")
            AppShortcut(
                intent: ConnectSavedMac(),
                phrases: [
                    "Connect to my Mac with \(.applicationName)",
                    "Open my Mac in \(.applicationName)",
                ], shortTitle: "Connect to Mac", systemImageName: "desktopcomputer")
        }
    }
#endif
