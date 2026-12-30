#if os(macOS) && HORIZON_UPDATES
    import Sparkle
    import SwiftUI

    /// Direct distribution only. Never interrupt an active remote session
    /// or relaunch while the lid helper is protecting a closed Mac.
    @MainActor final class MacUpdates: NSObject, SPUUpdaterDelegate {
        static let shared = MacUpdates()
        private var controller: SPUStandardUpdaterController?
        private var idle: Bool {
            HomeServer.shared.idle && HomeServer.shared.monitoringPeers.isEmpty && HostStatus.shared.session == nil
                && !PluggedInAwake.shared.closed
        }
        var canCheck: Bool { idle && controller != nil }
        var automatic: Bool {
            get {
                guard let updater = controller?.updater else { return false }
                return updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates
            }
            set {
                controller?.updater.automaticallyChecksForUpdates = newValue
                controller?.updater.automaticallyDownloadsUpdates = newValue
            }
        }
        func start() {
            guard controller == nil else { return }
            controller = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        }
        func check() {
            guard canCheck, let controller, controller.updater.canCheckForUpdates else { return }
            controller.checkForUpdates(nil)
        }
        func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool { idle }
        func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
            guard idle else {
                throw NSError(
                    domain: "Horizon.Updates", code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Finish your session and turn off closed-lid hosting before updating."
                    ])
            }
        }
    }
#endif
