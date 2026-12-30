#if os(macOS)
    import CryptoKit
    import Foundation
    import Security
    import Synchronization

    // Only the Store host installs a lease. The personal edition continues to
    // load its own configuration. No Apple transaction is written to disk.
    public enum StoreHosting {
        public struct Purchase: Sendable {
            public let account: String
            public let period: UInt64
            public let end: Date
            let environment: String
            let jws: String
            // The environment comes from a verified StoreKit transaction.
            // A test customer and a paying customer never share a route.
            var endpoint: String {
                environment == "Sandbox"
                    ? "https://horizon.x-dream.tech/membership/sandbox"
                    : "https://horizon.x-dream.tech/membership"
            }

            public init?(accountID: String, period: UInt64, end: Date, environment: String,
                         bundle: String, jws: String) {
                guard ["Sandbox", "Production"].contains(environment),
                    accountID.wholeMatch(of: /[!-~]{1,256}/) != nil, !bundle.isEmpty,
                    (64...24576).contains(jws.utf8.count)
                else { return nil }
                let name = environment + "/" + bundle + "/account/" + accountID
                let fingerprint = SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
                self.account = (environment == "Sandbox" ? "test-" : "") + fingerprint
                self.period = period
                self.end = end
                self.environment = environment
                self.jws = jws
            }
        }

        public struct Scope: Sendable, Equatable {
            public let connections: Bool
            public let alerts: Bool
            public init(connections: Bool, alerts: Bool) {
                self.connections = connections
                self.alerts = alerts
            }
            var label: String? {
                if connections { return alerts ? "both" : "connections" }
                return alerts ? "alerts" : nil
            }

            public func missing(from active: Self?) -> Self {
                Self(connections: connections && active?.connections != true,
                     alerts: alerts && active?.alerts != true)
            }

            public var unavailableDescription: String? {
                if connections {
                    return alerts
                        ? "Encrypted Fallback and phone alerts are unavailable. You can still connect directly."
                        : "Encrypted Fallback is unavailable. You can still connect directly."
                }
                return alerts ? "Phone alerts are unavailable. You can still check your Mac in Monitor." : nil
            }
        }

        public enum Failure: Error {
            case denied, offline, unavailable, keychain
            case capacity(seconds: Int)

            public var advice: String {
                switch self {
                case .denied: "Check the Apple Account used for this subscription, then try Restore Purchases."
                case .keychain: "Unlock your Mac’s keychain and check again."
                case .capacity: "The service is busy. We’ll try again automatically."
                case .offline, .unavailable: "We’ll check again automatically."
                }
            }

            /// Don't query an absent service or rejected receipt in a fast
            /// loop. Transient link failures get a shorter first retry.
            public func retryDelay(after failures: Int, jitter: Int = .random(in: 0...15)) -> TimeInterval {
                let minimum: Int
                switch self {
                case .unavailable, .denied: minimum = 300
                case .keychain: minimum = 60
                case .capacity(let seconds): minimum = max(60, min(900, seconds))
                case .offline: minimum = 0
                }
                return TimeInterval(max(minimum, min(600, 10 << max(1, min(6, failures)))) + max(0, min(15, jitter)))
            }
        }

        /// A service throttle applies to the whole Mac, including wake and
        /// route-change retries. It is never an extension of an Apple grant.
        public struct Cooldown: Sendable {
            private var until: ContinuousClock.Instant?
            public init() {}

            public mutating func deferRequests(seconds: Int, jitter: Int = .random(in: 0...15),
                                                now: ContinuousClock.Instant = .now) {
                let delay = max(60, min(900, seconds)) + max(0, min(15, jitter))
                until = max(until ?? now, now + .seconds(delay))
            }
            public func remaining(now: ContinuousClock.Instant = .now) -> Duration {
                max(.zero, now.duration(to: until ?? now))
            }
        }

        static func checkCapacity(_ response: URLResponse) throws {
            guard let http = response as? HTTPURLResponse, http.statusCode == 429 else { return }
            let hint = http.value(forHTTPHeaderField: "Retry-After") ?? ""
            throw Failure.capacity(seconds: Int(hint) ?? 60)
        }

        /// Keep renewal off the last few seconds of a purchase. A StoreKit
        /// transaction update starts a fresh request as soon as it arrives.
        public static func renewalDelay(lease: Date, purchase: Date, now: Date = .now) -> TimeInterval {
            let remaining = min(lease, purchase).timeIntervalSince(now)
            guard remaining > 0 else { return 0 }
            if lease >= purchase { return min(1200, remaining) }
            return min(1200, remaining, max(30, remaining * 0.7))
        }

        /// Route changes and wake can arrive together. Leave healthy approvals
        /// alone and never turn a flapping interface into a purchase retry loop.
        public struct Recovery: Sendable {
            private var next: ContinuousClock.Instant?
            public init() {}

            public mutating func request(needsRenewal: Bool, checking: Bool,
                                         at time: ContinuousClock.Instant = .now) -> Bool {
                guard needsRenewal, !checking, next.map({ time >= $0 }) ?? true else { return false }
                next = time.advanced(by: .seconds(15))
                return true
            }
        }

        public struct Lease: Sendable {
            let account: String
            let signer: P256.Signing.PrivateKey
            public let end: Date
            public let scope: Scope
            public let deadline: ContinuousClock.Instant
            func active(now: Date, tick: ContinuousClock.Instant) -> Bool {
                now < end && tick < deadline
            }
            public var valid: Bool { active(now: .now, tick: .now) }

            /// While a renewal is pending, keep only the requested part of an
            /// existing approval. Neither the signer nor either expiry changes.
            public func retaining(for purchase: Purchase?, requested: Scope,
                                  now: Date = .now, tick: ContinuousClock.Instant = .now) -> Lease? {
                guard let purchase, purchase.account == account, end <= purchase.end,
                      active(now: now, tick: tick) else { return nil }
                let retained = Scope(connections: scope.connections && requested.connections,
                                     alerts: scope.alerts && requested.alerts)
                guard retained.connections || retained.alerts else { return nil }
                return Lease(account: account, signer: signer, end: end, scope: retained, deadline: deadline)
            }
        }

        struct Approval: Decodable {
            let account: String
            let until: Int
            let connections: Bool
            let alerts: Bool

            func lease(for purchase: Purchase, scope: Scope, signer: P256.Signing.PrivateKey,
                       now: Date = .now, tick: ContinuousClock.Instant = .now) throws -> Lease {
                let end = min(purchase.end, Date(timeIntervalSince1970: Double(until)))
                let remaining = end.timeIntervalSince(now)
                guard account == purchase.account, remaining > 0, remaining <= 1845,
                      connections == scope.connections, !alerts || scope.alerts, connections || alerts
                else { throw Failure.denied }
                return Lease(account: account, signer: signer, end: end,
                             scope: Scope(connections: connections, alerts: alerts),
                             deadline: tick.advanced(by: .seconds(remaining)))
            }
        }

        // A cold launch, sign-out or unavailable service must never fall
        // through to the personal edition's hosting credentials.
        private static let state = Mutex<(managed: Bool, lease: Lease?)>((MacControlAccess.storeHost, nil))
        public static func install(_ lease: Lease?) {
            state.withLock { $0 = (true, lease) }
        }
        static var credential: FallbackOffer.HostCredential? {
            state.withLock { value in
                guard value.managed else { return nil }
                guard let lease = value.lease else { return .init() }
                guard lease.active(now: .now, tick: .now) else { return .init(state: .expired) }
                return .init(state: lease.scope.connections ? .active : .none, signer: lease.signer,
                             alerts: lease.scope.alerts, account: lease.account)
            }
        }

        // A distinct device-only key for each Apple account on this Mac.
        // Never overwrite a key if the Keychain is locked or unavailable.
        static func key(for account: String) throws -> P256.Signing.PrivateKey {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecUseDataProtectionKeychain as String: true,
                kSecAttrSynchronizable as String: false,
                kSecAttrService as String: "Horizon.Store.Hosting.v1",
                kSecAttrAccount as String: account
            ]
            for _ in 0..<2 {
                var read = query
                read[kSecReturnData as String] = true
                var result: CFTypeRef?
                let status = SecItemCopyMatching(read as CFDictionary, &result)
                if status == errSecSuccess, let data = result as? Data,
                   let key = try? P256.Signing.PrivateKey(rawRepresentation: data) { return key }
                guard status == errSecItemNotFound else { throw Failure.keychain }
                let key = P256.Signing.PrivateKey()
                var add = query
                add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                add[kSecValueData as String] = key.rawRepresentation
                let saved = SecItemAdd(add as CFDictionary, nil)
                if saved == errSecSuccess { return key }
                if saved != errSecDuplicateItem { throw Failure.keychain }
            }
            throw Failure.keychain
        }

        static func request(_ purchase: Purchase, scope: Scope, signer: P256.Signing.PrivateKey,
                            now: Date, endpoint: URL) throws -> URLRequest {
            guard purchase.end > now, let label = scope.label,
                endpoint.absoluteString == purchase.endpoint
            else { throw Failure.denied }
            let issued = String(Int(now.timeIntervalSince1970))
            let proof = Data(("Horizon/store/1/" + issued + "/" + label + "/" + purchase.jws).utf8)
            var request = URLRequest(url: endpoint, timeoutInterval: 15)
            request.httpMethod = "POST"
            request.httpBody = Data(purchase.jws.utf8)
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.setValue(issued, forHTTPHeaderField: "X-HZ-Time")
            request.setValue(label, forHTTPHeaderField: "X-HZ-Scope")
            request.setValue(signer.publicKey.x963Representation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Registration")
            request.setValue(try signer.signature(for: proof).rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Host")
            return request
        }

        static func validateEndpoint(_ response: URLResponse, for purchase: Purchase,
                                     probe: Bool) throws {
            guard let http = response as? HTTPURLResponse,
                  http.url?.absoluteString == purchase.endpoint else { throw Failure.unavailable }
            try checkCapacity(http)
            if probe {
                guard http.statusCode == 204,
                    http.value(forHTTPHeaderField: "X-HZ-Store") == purchase.environment
                else { throw Failure.unavailable }
            } else {
                if http.statusCode == 403 { throw Failure.denied }
                guard http.statusCode == 200, http.mimeType == "application/json" else { throw Failure.offline }
            }
        }

        public static func renew(_ purchase: Purchase, scope: Scope) async throws -> Lease {
            guard InternetDiscovery.privacyURL?.absoluteString == "https://horizon.x-dream.tech/privacy",
                let url = URL(string: purchase.endpoint),
                scope.label != nil, purchase.end > .now else { throw Failure.unavailable }
            // Don't send a signed purchase to a personal discovery deployment,
            // a static site, a redirect, or the wrong Store environment.
            var probe = URLRequest(url: url, timeoutInterval: 8)
            probe.httpMethod = "HEAD"
            let (probeBytes, availability) = try await InternetDiscovery.serviceClient.bytes(for: probe)
            probeBytes.task.cancel()
            try validateEndpoint(availability, for: purchase, probe: true)
            try Task.checkCancellation()
            let signer = try key(for: purchase.account)
            let post = try request(purchase, scope: scope, signer: signer, now: .now, endpoint: url)
            try Task.checkCancellation()
            let (bytes, response) = try await InternetDiscovery.serviceClient.bytes(for: post)
            defer { bytes.task.cancel() }
            try validateEndpoint(response, for: purchase, probe: false)
            var result = Data()
            for try await byte in bytes {
                guard result.count < 512 else { throw Failure.denied }
                result.append(byte)
            }
            return try JSONDecoder().decode(Approval.self, from: result)
                .lease(for: purchase, scope: scope, signer: signer)
        }
    }
#endif
