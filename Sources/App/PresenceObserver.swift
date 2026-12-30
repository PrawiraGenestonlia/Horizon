import Network
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

import dnssd

    /// DNS-SD announcement only. No socket, inbound listener, or permission change.
    /// A zero SRV port suppresses browsing on macOS. Use a nonzero marker with a
    /// placeholder target. The viewer only reads the name and never resolves it.
    @MainActor
    final class WaitingSignal {
        private var ref: DNSServiceRef?
        private var label: String?
        func refresh(_ pair: PairSecret, nearby: Bool) {
            publish(PairPresence.label(for: pair), nearby: nearby)
        }
        func publish(_ name: String?, nearby: Bool) {
            guard !UserDefaults.standard.bool(forKey: "presenceDisabled"), let next = name
            else {
                stop()
                return
            }
            if next == label { return }
            stop()
            var flags = DNSServiceFlags(kDNSServiceFlagsNoAutoRename)
            if nearby { flags |= DNSServiceFlags(kDNSServiceFlagsIncludeP2P) }
            let err = DNSServiceRegister(
                &ref, flags, 0, next, PairPresence.service, "local.", "unused.local.", UInt16(49183).bigEndian, 0,
                nil,
                { _, _, _, _, _, _, _ in }, nil)
            guard err == 0, let ref, DNSServiceSetDispatchQueue(ref, .main) == 0 else {
                stop()
                return
            }
            label = next
        }
        func stop() {
            if let ref { DNSServiceRefDeallocate(ref) }
            ref = nil
            label = nil
        }
    }

#if os(macOS)
    /// A single passive LAN browser for all saved phones. Only a fresh,
    /// pair-specific answer can defer Internet discovery. Never resolve a
    /// service, store its address or use this signal to authorize anything.
    @MainActor final class LocalViewers {
        static let shared = LocalViewers()
        private var browser: NWBrowser?
        private var names = Set<String>()
        private var retryAfter = ContinuousClock.now

        func nearby(_ pair: PairSecret) -> Bool {
            PairPresence.viewerNearby(names, for: pair)
        }

        func stop() {
            browser?.cancel()
            browser = nil
            names.removeAll()
        }

        func observe(needed: Bool) {
            guard needed, !UserDefaults.standard.bool(forKey: "presenceDisabled") else { stop(); return }
            guard browser == nil, ContinuousClock.now >= retryAfter else { return }
            let params = NWParameters.tcp
            params.prohibitedInterfaceTypes = [.cellular]
            params.includePeerToPeer = false
            let scan = NWBrowser(for: .bonjour(type: PairPresence.service, domain: "local."), using: params)
            browser = scan
            scan.browseResultsChangedHandler = { [weak self, weak scan] results, _ in
                let replies = Set(results.lazy.compactMap { result -> String? in
                    guard case .service(let name, _, _, _) = result.endpoint, name.hasPrefix("hv-"),
                          name.utf8.count == 35 else { return nil }
                    return name
                }.prefix(256))
                Task { @MainActor in
                    guard let self, let scan, self.browser === scan else { return }
                    self.names = replies
                }
            }
            scan.stateUpdateHandler = { [weak self, weak scan] state in
                Task { @MainActor in
                    guard let self, let scan, self.browser === scan else { return }
                    switch state {
                    case .failed, .cancelled:
                        self.stop()
                        self.retryAfter = .now.advanced(by: .seconds(30))
                    case .waiting: self.names.removeAll()
                    default: break
                    }
                }
            }
            scan.start(queue: .main)
        }
    }
#endif

@MainActor @Observable final class PresenceObserver {
    private(set) var seen: Set<String> = []
    private(set) var searching = false
    private(set) var blocked = false
    private var names: Set<String> = []
    private var browser: NWBrowser?

    func run(_ devices: [TrustedDevice]) async {
        let hosts = devices.filter { !$0.isViewer }
        guard !hosts.isEmpty else { return }
        let params = NWParameters.tcp
        params.prohibitedInterfaceTypes = [.cellular]
        params.includePeerToPeer = hosts.contains { $0.key.acceptsRemote }
        let scan = NWBrowser(for: .bonjour(type: PairPresence.service, domain: "local."), using: params)
        browser = scan
        searching = true
        blocked = false
        names = []
        seen = []
        scan.browseResultsChangedHandler = { [weak self, weak scan] results, _ in
            let names = Set(
                results.compactMap { item -> String? in
                    guard case .service(let name, _, _, _) = item.endpoint, name.hasPrefix("hz-"),
                        name.utf8.count == 35
                    else { return nil }
                    return name
                }.prefix(256))
            Task { @MainActor in
                guard let scan, self?.browser === scan else { return }
                self?.names = names
            }
        }
        scan.stateUpdateHandler = { [weak self, weak scan] state in
            Task { @MainActor in
                guard let scan, self?.browser === scan else { return }
                switch state {
                case .waiting, .failed:
                    self?.blocked = true
                    self?.names = []
                case .ready: self?.blocked = false
                default: break
                }
            }
        }
        scan.start(queue: .main)
        #if os(iOS)
            // A reply lives only as long as this active, visible discovery task.
            // Each task owns its signals so cancellation cannot erase a newer scan.
            let replies = hosts.map { _ in WaitingSignal() }
            defer { for reply in replies { reply.stop() } }
        #endif
        defer {
            scan.cancel()
            if browser === scan {
                browser = nil
                names = []
                seen = []
                searching = false
                blocked = false
            }
        }
        let start = ContinuousClock.now
        while !Task.isCancelled, browser === scan {
            let matches = Set(hosts.filter { PairPresence.seen(names, by: $0.key) }.map(\.id))
            #if os(iOS)
                let local = !blocked && !matches.isEmpty && !Nearby.pairingAddresses.isEmpty
                for (host, reply) in zip(hosts, replies) {
                    let tag = local && host.key.acceptsRemote && matches.contains(host.id)
                        ? PairPresence.viewerLabel(for: host.key, recognizing: names) : nil
                    reply.publish(tag, nearby: false)
                }
            #endif
            if matches != seen { seen = matches }
            if searching && start.duration(to: .now) >= .seconds(3) { searching = false }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}
