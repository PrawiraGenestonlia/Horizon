#if os(macOS)
    import CryptoKit
    import Foundation
    import Testing
    @testable import HorizonKit

    struct StoreHostingTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)
        private let sample = String(repeating: "a", count: 66) + ".b.c"
        private let routes = StoreHosting.Scope(connections: true, alerts: false)

        // Run in a dedicated process with the local workerd fixture. Generate
        // every input here. Never read an Apple receipt, Keychain or device token.
        @Test func nativeStoreRoundTrip() async throws {
            guard let raw = ProcessInfo.processInfo.environment["HORIZON_TEST_STORE_PORT"] else { return }
            let port = try #require(UInt16(raw))
            try #require(port != 0)
            let base = try #require(URL(string: "http://127.0.0.1:\(port)"))
            func post(_ request: URLRequest, to path: String, expecting code: Int) async throws -> Data {
                var fixture = request
                fixture.url = base.appendingPathComponent(path)
                let (data, response) = try await InternetDiscovery.serviceClient.data(for: fixture)
                try #require(response.url == fixture.url)
                try #require((response as? HTTPURLResponse)?.statusCode == code)
                return data
            }

            let signer = P256.Signing.PrivateKey()
            let purchase = try #require(StoreHosting.Purchase(accountID: "native-restore", period: 55,
                end: Date().addingTimeInterval(3600), environment: "Sandbox", bundle: "org.example.host",
                jws: "sample." + String(repeating: "b", count: 72) + ".local"))
            let both = StoreHosting.Scope(connections: true, alerts: true)
            let buy = try StoreHosting.request(purchase, scope: both, signer: signer, now: Date(),
                                               endpoint: #require(URL(string: purchase.endpoint)))
            let data = try await post(buy, to: "native-purchase", expecting: 200)
            let approval = try JSONDecoder().decode(StoreHosting.Approval.self, from: data)
            let lease = try approval.lease(for: purchase, scope: both, signer: signer)
            try #require(lease.scope == both && lease.valid)
            StoreHosting.install(lease)
            defer { StoreHosting.install(nil) }
            try #require(FallbackOffer.canHost && FallbackOffer.taskAlertsEnabled)
            _ = try await post(buy, to: "native-purchase", expecting: 409)

            func alert() throws -> URLRequest {
                let endpoint = try #require(URL(string: "https://horizon.x-dream.tech/alert"))
                var request = URLRequest(url: endpoint)
                var body = Data([1, 1])
                body.put(UInt64(Date().timeIntervalSince1970))
                var nonce = UUID().uuid
                withUnsafeBytes(of: &nonce) { body.append(contentsOf: $0) }
                body.append(Data(repeating: 0x31, count: 32))
                let signature = try signer.signature(for: Data("Horizon/task-alert/1/".utf8) + body)
                request.httpMethod = "POST"
                request.httpBody = body
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                request.setValue(signature.rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Host")
                try FallbackOffer.attachRegistration(to: &request, signer: signer)
                return request
            }
            let initial = try alert()
            _ = try await post(initial, to: "native-alert", expecting: 202)
            _ = try await post(initial, to: "native-alert", expecting: 429)
            var refund = URLRequest(url: base)
            refund.httpMethod = "POST"
            refund.setValue("application/json", forHTTPHeaderField: "Content-Type")
            refund.httpBody = try JSONEncoder().encode(["signedPayload": purchase.jws])
            _ = try await post(refund, to: "native-refund", expecting: 204)
            // Neither the phone nor StoreKit has told this process yet.
            // The server must independently refuse fresh requests.
            _ = try await post(alert(), to: "native-alert", expecting: 403)
            StoreHosting.install(nil)
            #expect(!FallbackOffer.canHost && !FallbackOffer.taskAlertsEnabled)
            #expect(throws: DirectError.self) { try alert() }
        }

        @Test func preflightWithholdsReceiptOnWrongRouteOrEnvironment() throws {
            for environment in ["Production", "Sandbox"] {
                let purchase = try #require(subscription(environment))
                let endpoint = purchase.endpoint
                let other = try #require(subscription(environment == "Sandbox" ? "Production" : "Sandbox"))
                func response(_ path: String, _ code: Int, _ marker: String?, mime: String = "application/json") throws -> HTTPURLResponse {
                    var headers = ["Content-Type": mime]
                    headers["X-HZ-Store"] = marker
                    let url = try #require(URL(string: path))
                    return try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: headers))
                }
                try StoreHosting.validateEndpoint(response(endpoint, 204, environment), for: purchase, probe: true)
                try StoreHosting.validateEndpoint(response(endpoint, 200, nil), for: purchase, probe: false)
                for wrong in [other.endpoint, endpoint + "?test", endpoint + "/",
                              endpoint.replacing("https:", with: "http:"), "https://example.invalid/membership"] {
                    #expect(throws: StoreHosting.Failure.self) {
                        try StoreHosting.validateEndpoint(response(wrong, 204, environment), for: purchase, probe: true)
                    }
                    #expect(throws: StoreHosting.Failure.self) {
                        try StoreHosting.validateEndpoint(response(wrong, 200, nil), for: purchase, probe: false)
                    }
                }
                for invalid in try [response(endpoint, 204, nil), response(endpoint, 204, other.environment),
                                    response(endpoint, 302, environment), response(endpoint, 404, environment),
                                    response(endpoint, 503, environment), response(endpoint, 200, environment, mime: "text/html")] {
                    for probe in [true, false] {
                        #expect(throws: StoreHosting.Failure.self) {
                            try StoreHosting.validateEndpoint(invalid, for: purchase, probe: probe)
                        }
                    }
                }
            }
        }

        @Test func outagesShowOnlyFeaturesTheCustomerRequestedAndLacks() {
            let both = StoreHosting.Scope(connections: true, alerts: true)
            let alerts = StoreHosting.Scope(connections: false, alerts: true)
            let neither = StoreHosting.Scope(connections: false, alerts: false)
            #expect(both.missing(from: routes) == alerts)
            #expect(both.missing(from: alerts) == routes)
            #expect(both.missing(from: nil) == both)
            #expect(routes.missing(from: both).unavailableDescription == nil)
            #expect(neither.missing(from: nil).unavailableDescription == nil)
            #expect(alerts.unavailableDescription?.contains("Fallback") == false)
            #expect(routes.unavailableDescription?.contains("alerts") == false)
        }

        @Test func registrationBackoffAvoidsRetryStormsAndUnboundedDelays() {
            typealias Failure = StoreHosting.Failure
            #expect(Failure.offline.retryDelay(after: 1, jitter: 0) == 20)
            #expect(Failure.keychain.retryDelay(after: 1, jitter: 0) == 60)
            #expect(Failure.denied.retryDelay(after: 1, jitter: 0) == 300)
            #expect(Failure.unavailable.retryDelay(after: Int.min, jitter: -5) == 300)
            #expect(Failure.unavailable.retryDelay(after: Int.max, jitter: 90) == 615)
        }

        @Test func busyServiceLimitsAccountRequestsEvenAcrossDuplicateWakeSignals() throws {
            let start = ContinuousClock.now
            var cooldown = StoreHosting.Cooldown()
            #expect(cooldown.remaining(now: start) == .zero)
            cooldown.deferRequests(seconds: 90, jitter: 10, now: start)
            cooldown.deferRequests(seconds: -1, jitter: 0, now: start + .seconds(1))
            #expect(cooldown.remaining(now: start + .seconds(60)) == .seconds(40))
            #expect(cooldown.remaining(now: start + .seconds(100)) == .zero)
            cooldown.deferRequests(seconds: Int.max, jitter: 300, now: start)
            #expect(cooldown.remaining(now: start) == .seconds(915))
            for (status, hint) in [(200,"90"), (429,"120"), (429,"unavailable"), (503,"120")] {
                let url = try #require(URL(string: "https://example.invalid"))
                let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                    headerFields: ["retry-after": hint]))
                do {
                    try StoreHosting.checkCapacity(response)
                    #expect(status != 429)
                } catch StoreHosting.Failure.capacity(let seconds) {
                    #expect(status == 429)
                    #expect(seconds == (Int(hint) ?? 60))
                }
            }
        }

        @Test func approvalRefreshIsBoundedByThePaidPeriod() {
            func delay(_ seconds: Double, _ paid: Double) -> Double {
                StoreHosting.renewalDelay(lease: now.addingTimeInterval(seconds),
                    purchase: now.addingTimeInterval(paid), now: now)
            }
            #expect(delay(1800, 3600) == 1200)
            #expect(delay(600, 3600) == 420)
            #expect(delay(40, 3600) == 30)
            #expect(delay(15, 3600) == 15)
            #expect(delay(60, 60) == 60)
            #expect(delay(1200, 8) == 8)
            #expect(delay(1800, -1) == 0)
            #expect(delay(-1, 3600) == 0)
        }

        private func subscription(_ environment: String = "Production", user: String = "102",
                                  expires: Double = 3600) -> StoreHosting.Purchase? {
            .init(accountID: user, period: 7, end: now.addingTimeInterval(expires),
                  environment: environment, bundle: "org.example.host", jws: sample)
        }

        @Test func identifiersAreScopedAndLocalReceiptsNeverLeave() throws {
            let account = try #require(subscription()?.account)
            #expect(account == "70a9d63031725fbe513fb4d8c6ca4941a389c92fe329e694892de4a169359175")
            #expect(subscription("Sandbox")?.account != account)
            #expect(subscription("Sandbox")?.account.hasPrefix("test-") == true)
            #expect(subscription(user: "103")?.account != account)
            #expect(subscription(user: "") == nil)
            #expect(subscription("Xcode") == nil)
            #expect(subscription("LocalTesting") == nil)
        }

        @Test func sandboxAndProductionCanNeverExchangePurchaseEndpoints() throws {
            let signer = P256.Signing.PrivateKey()
            let root = try #require(URL(string: "https://horizon.x-dream.tech"))
            let endpoint = root.appendingPathComponent("membership")
            let sandbox = endpoint.appendingPathComponent("sandbox")
            for (name, valid, wrong) in [("Sandbox",sandbox,endpoint),("Production",endpoint,sandbox)] {
                let purchase = try #require(subscription(name))
                #expect(purchase.endpoint == valid.absoluteString)
                let request = try StoreHosting.request(purchase, scope: routes, signer: signer, now: now, endpoint: valid)
                #expect(request.url == valid)
                #expect(throws: StoreHosting.Failure.self) {
                    try StoreHosting.request(purchase, scope: routes, signer: signer, now: now, endpoint: wrong)
                }
            }
        }

        @Test func signedRequestBindsOptionsAndReceiptToMac() throws {
            let key = P256.Signing.PrivateKey()
            let purchase = try #require(subscription())
            let url = try #require(URL(string: "https://horizon.x-dream.tech/membership"))
            func post(_ endpoint: URL, _ scope: StoreHosting.Scope, _ time: Date) throws -> URLRequest {
                try StoreHosting.request(purchase, scope: scope, signer: key, now: time, endpoint: endpoint)
            }
            let request = try post(url, routes, now)
            #expect(request.httpBody == Data(sample.utf8))
            #expect(request.value(forHTTPHeaderField: "X-HZ-Registration") == key.publicKey.x963Representation.base64EncodedString())
            let signature = try #require(request.value(forHTTPHeaderField: "X-HZ-Host"))
            let raw = try #require(Data(base64Encoded: signature))
            let message = Data(("Horizon/store/1/1800000000/connections/" + sample).utf8)
            let sig = try P256.Signing.ECDSASignature(rawRepresentation: raw)
            #expect(key.publicKey.isValidSignature(sig, for: message))
            #expect(throws: StoreHosting.Failure.self) { try post(url.appendingPathComponent("other"), routes, now) }
            #expect(throws: StoreHosting.Failure.self) { try post(url, routes, purchase.end) }
            #expect(throws: StoreHosting.Failure.self) { try post(url, .init(connections: false, alerts: false), now) }
        }

        @Test func wakeAndNetworkChangesCoalesceWithoutDelayingTheFirstRecovery() {
            var recovery = StoreHosting.Recovery()
            func trigger(needsRenewal: Bool, checking: Bool, at instant: ContinuousClock.Instant) -> Bool {
                recovery.request(needsRenewal: needsRenewal, checking: checking, at: instant)
            }
            let t = ContinuousClock.now
            #expect(!trigger(needsRenewal: false, checking: false, at: t))
            #expect(!trigger(needsRenewal: true, checking: true, at: t))
            #expect(trigger(needsRenewal: true, checking: false, at: t))
            #expect(!trigger(needsRenewal: true, checking: false, at: t + .seconds(14)))
            #expect(trigger(needsRenewal: true, checking: false, at: t + .seconds(15)))
            #expect(!trigger(needsRenewal: false, checking: false, at: t + .seconds(86400)))
            #expect(trigger(needsRenewal: true, checking: false, at: t + .seconds(86400)))
        }

        @Test func approvalAndAlertTrafficHasItsOwnDeadlineAndNoPersistentCookies() {
            let config = InternetDiscovery.serviceClient.configuration
            #expect(config.timeoutIntervalForResource == 20)
            #expect(config.httpCookieStorage == nil)
            #expect(config.urlCredentialStorage == nil)
            #expect(config.urlCache == nil)
            #expect(!config.waitsForConnectivity)
            #expect(InternetDiscovery.bridgeClient.configuration.timeoutIntervalForResource == 1900)
        }

        @Test func changingFeaturesPreservesOnlyUnexpiredApprovalsForThisAccount() throws {
            let tick = ContinuousClock.now
            let purchase = try #require(subscription())
            let key = P256.Signing.PrivateKey()
            let both = StoreHosting.Scope(connections: true, alerts: true)
            let alerts = StoreHosting.Scope(connections: false, alerts: true)
            let neither = StoreHosting.Scope(connections: false, alerts: false)
            let approval = StoreHosting.Approval(account: purchase.account, until: 1_800_001_800,
                                                 connections: true, alerts: true)
            let lease = try approval.lease(for: purchase, scope: both, signer: key, now: now, tick: tick)
            for desired in [alerts, routes, both] {
                let reduced = try #require(lease.retaining(for: purchase, requested: desired, now: now, tick: tick))
                #expect(reduced.scope == desired)
                #expect(reduced.signer.publicKey.x963Representation == key.publicKey.x963Representation)
                #expect(reduced.deadline == lease.deadline && reduced.end == lease.end)
                #expect(reduced.retaining(for: purchase, requested: both, now: now, tick: tick)?.scope == desired)
                #expect(reduced.retaining(for: purchase, requested: both.missing(from: desired), now: now, tick: tick) == nil)
            }
            #expect(lease.retaining(for: purchase, requested: neither, now: now, tick: tick) == nil)
            for changed in [nil, subscription(user: "other"), subscription("Sandbox"), subscription(expires: 20)] {
                #expect(lease.retaining(for: changed, requested: both, now: now, tick: tick) == nil)
            }
            #expect(lease.retaining(for: purchase, requested: both, now: lease.end, tick: tick) == nil)
            #expect(lease.retaining(for: purchase, requested: both, now: now, tick: lease.deadline) == nil)
        }

        @Test func leasesCannotOutliveSubscriptionOrGainAlertPermission() throws {
            let start = ContinuousClock.now
            let key = P256.Signing.PrivateKey()
            let purchase = try #require(subscription(expires: 50))
            let response = StoreHosting.Approval(account: purchase.account, until: 1_800_001_800,
                                                connections: true, alerts: false)
            let lease = try response.lease(for: purchase, scope: routes, signer: key, now: now, tick: start)
            #expect(lease.active(now: now, tick: start))
            #expect(!lease.active(now: purchase.end, tick: start))
            #expect(!lease.active(now: now, tick: start.advanced(by: .seconds(50))))
            let other = try #require(subscription(user: "104"))
            #expect(throws: StoreHosting.Failure.self) {
                try response.lease(for: other, scope: routes, signer: key, now: now)
            }
            for (until, alerts) in [(1_800_000_000,false),(1_800_099_999,false),(1_800_000_100,true)] {
                let bad = StoreHosting.Approval(account: other.account, until: until, connections: true, alerts: alerts)
                #expect(throws: StoreHosting.Failure.self) {
                    try bad.lease(for: other, scope: routes, signer: key, now: now)
                }
            }
        }
    }
#endif
