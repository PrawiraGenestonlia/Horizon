import Network
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

@MainActor @Observable final class Discovery {
    var results: [String: String] = [:]
    var error: String?
    private var browser: NWBrowser?
    func start() {
        stop()
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: Nearby.service, domain: "local."), using: parameters)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            var items: [String: String] = [:]
            for result in results {
                guard case .service(let name, _, _, _) = result.endpoint,
                    case .bonjour(let record) = result.metadata,
                    let address = record.dictionary["address"], IPv4Address(address) != nil
                else { continue }
                items[address] = name
            }
            Task { @MainActor [items] in self?.results = items }
        }
        browser.stateUpdateHandler = { [weak self] status in
            if case .failed = status {
                Task { @MainActor in
                    self?.error = "Discovery unavailable. Check Local Network access or enter an address."
                }
            }
        }
        browser.start(queue: .main)
    }
    func stop() {
        browser?.cancel()
        browser = nil
        results = [:]
    }
}
