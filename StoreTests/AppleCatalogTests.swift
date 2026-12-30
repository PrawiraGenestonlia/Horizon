#if os(macOS) && DEBUG
    @testable import Horizon
    import AppKit
    import CoreGraphics
    import HorizonKit
    import StoreKit
    import XCTest

    // A separate test bundle keeps every simulated purchase and test catalog
    // out of the process that queries Apple's storefront.
    @MainActor
    final class AppleCatalogTests: XCTestCase {
        // Explicit diagnostic only. Confine both events and observation to
        // this test process. Never post into the desktop's global event tap.
        func testTaggedLocalInput() async throws {
            try XCTSkipUnless(ProcessInfo.processInfo.environment["HORIZON_LOCAL_INPUT_TEST"] == "1",
                              "Run the signed sandbox diagnostic explicitly with --test-local-input.")
            guard ProcessInfo.processInfo.environment["HORIZON_APPLE_CATALOG_TEST"] == "1",
                  CommandLine.arguments.contains("--store-test"), MacControlAccess.storeHost,
                  MacControlAccess.current == .ready else {
                return XCTFail("The signed Store test host has no event permission.")
            }
            let state = ControlDelivery()
            let tag = state.begin()
            defer { state.end(tag) }
            let monitor = try XCTUnwrap(NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .leftMouseUp, .keyDown, .keyUp]) { event in
                guard let cg = event.cgEvent, cg.getIntegerValueField(.eventSourceUserData) == tag else {
                    return event
                }
                if event.type == .leftMouseDown { state.receive(.click, marker: tag) }
                if event.type == .keyDown && !event.isARepeat && event.keyCode == 4 {
                    state.receive(.type, marker: tag)
                }
                return nil
            })
            defer { NSEvent.removeMonitor(monitor) }
            let source = try XCTUnwrap(CGEventSource(stateID: .privateState))
            let cursor = try XCTUnwrap(CGEvent(source: source)).location
            func send(_ event: CGEvent?) throws {
                let event = try XCTUnwrap(event)
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: tag)
                event.postToPid(getpid())
            }
            func delivered(_ target: ControlDelivery.Step) async throws -> Bool {
                for _ in 0..<80 {
                    if state.step(tag) == target { return true }
                    try await Task.sleep(for: .milliseconds(25))
                }
                return false
            }
            try send(CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: cursor, mouseButton: .left))
            try send(CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: cursor, mouseButton: .left))
            guard try await delivered(.type) else { return XCTFail("No tagged click reached the test host.") }
            try send(CGEvent(keyboardEventSource: source, virtualKey: 4, keyDown: true))
            try send(CGEvent(keyboardEventSource: source, virtualKey: 4, keyDown: false))
            guard try await delivered(.confirmed) else { return XCTFail("No tagged keystroke reached the test host.") }
            print("Horizon sandbox received both tagged events in its own process")
        }

        // Read-only diagnostic for accelerated subscription renewals. Never print
        // receipts, account identifiers or exact purchase times. History is not access.
        func testSandboxRenewalTiming() async throws {
            let env = ProcessInfo.processInfo.environment
            try XCTSkipUnless(env["HORIZON_APPLE_CATALOG_TEST"] == "1" && CommandLine.arguments.contains("--store-test"))
            guard let group = env["HORIZON_EXPECTED_GROUP"], group.wholeMatch(of: /[1-9][0-9]{0,18}/) != nil,
                group != env["HORIZON_SAMPLE_GROUP"], let bundle = Bundle.main.bundleIdentifier,
                !bundle.hasPrefix("org.example."), MacControlAccess.storeHost
            else { return XCTFail("Use the registered test host and the Apple subscription group.") }

            func matches(_ item: Transaction) -> Bool {
                item.environment == .sandbox && item.appBundleID == bundle && item.subscriptionGroupID == group
                    && MacSubscription.ids.contains(item.productID) && item.productType == .autoRenewable
                    && item.ownershipType == .purchased
            }
            var periods: [Transaction] = []
            for await result in Transaction.all {
                if case .verified(let item) = result, matches(item), item.expirationDate != nil {
                    periods.append(item)
                }
            }
            periods.sort { $0.purchaseDate < $1.purchaseDate }
            guard let last = periods.last else { throw XCTSkip("No verified Horizon test periods on this Mac.") }
            let same = periods.filter {
                $0.appTransactionID == last.appTransactionID && $0.originalID == last.originalID
            }
            let recent = same.lastIndex { $0.reason == .purchase } ?? same.startIndex
            let run = same[recent...]
            let gaps = zip(run, run.dropFirst()).compactMap { earlier, later in
                earlier.expirationDate.map { Int(later.purchaseDate.timeIntervalSince($0)) }
            }
            let latest = try XCTUnwrap(last.expirationDate)
            let seconds = Int(latest.timeIntervalSince(last.purchaseDate))
            print("Horizon timing monthly=\(last.productID == MacSubscription.ids[0]) lastSeconds=\(seconds) renewals=\(run.filter { $0.reason == .renewal }.count) maxGapSeconds=\(max(0, gaps.max() ?? 0))")
            if let status = await last.subscriptionStatus, case .verified(let item) = status.transaction,
                matches(item), item.id == last.id, case .verified(let renewal) = status.renewalInfo,
                renewal.originalTransactionID == last.originalID
            {
                print("Horizon timing expired=\(status.state == .expired) retry=\(status.state == .inBillingRetryPeriod) renews=\(renewal.willAutoRenew)")
            }
            var current = false
            for await result in Transaction.currentEntitlements {
                if case .verified(let item) = result, matches(item), item.revocationDate == nil, !item.isUpgraded {
                    current = true
                }
            }
            print("Horizon timing current=\(current)")
        }

        func testPublishedPlanTerms() async throws {
            let environment = ProcessInfo.processInfo.environment
            try XCTSkipUnless(environment["HORIZON_APPLE_CATALOG_TEST"] == "1",
                              "Use HorizonSandbox to check the App Store Connect catalog.")
            // Never trigger checkout, restore or input. Only the explicit
            // hosted test may use a verified test purchase with our service.
            XCTAssertTrue(MacControlAccess.storeHost)
            let canPost = CGPreflightPostEventAccess()
            XCTAssertEqual(MacControlAccess.current, canPost ? .ready : .events)
            print("Registered host input preflight", canPost ? "permitted" : "view only")
            guard let group = environment["HORIZON_EXPECTED_GROUP"],
                group.wholeMatch(of: /[1-9][0-9]{0,18}/) != nil,
                let sampleGroup = environment["HORIZON_SAMPLE_GROUP"],
                sampleGroup.wholeMatch(of: /[1-9][0-9]{0,18}/) != nil, group != sampleGroup
            else { return XCTFail("Missing Apple subscription group.") }
            guard CommandLine.arguments.contains("--store-test"),
                let id = Bundle.main.bundleIdentifier, !id.hasPrefix("org.example."),
                let contents = Bundle.main.builtInPlugInsURL?.deletingLastPathComponent(),
                FileManager.default.fileExists(atPath: contents.appendingPathComponent("embedded.provisionprofile").path)
            else { return XCTFail("A registered, signed Mac test host is required.") }
            let contentsPaths = try FileManager.default.subpathsOfDirectory(atPath: contents.path)
            guard !contentsPaths.contains(where: { $0.hasSuffix(".storekit") || $0.hasSuffix("StoreHostTests.xctest") })
            else { return XCTFail("Unexpected simulator resources in the test host.") }

            let products = try await Product.products(for: MacSubscription.ids)
            let plans = try XCTUnwrap(MacSubscription.offer(products),
                                      "Storefront did not return both plans. Check product availability.")
            let current = await Storefront.current
            let storefront = try XCTUnwrap(current)
            for (index, plan) in plans.enumerated() {
                let details = try XCTUnwrap(plan.subscription)
                guard details.subscriptionGroupID != sampleGroup else {
                    return XCTFail("Sample subscription group returned.")
                }
                guard details.subscriptionGroupID == group else {
                    return XCTFail("Unexpected subscription group. Check for simulated data.")
                }
                XCTAssertFalse(plan.displayName.isEmpty)
                XCTAssertFalse(plan.displayPrice.isEmpty)
                let trial = try XCTUnwrap(details.introductoryOffer, "Missing introductory offer.")
                XCTAssertEqual(trial.paymentMode, .freeTrial)
                XCTAssertEqual(trial.periodCount, 1)
                XCTAssertTrue(trial.period.unit == .week && trial.period.value == 2
                    || trial.period.unit == .day && trial.period.value == 14)
                if storefront.countryCode == "USA" {
                    XCTAssertEqual(plan.priceFormatStyle.currencyCode, "USD")
                    XCTAssertEqual(plan.price, Decimal(index == 0 ? 499 : 4999) / 100)
                } else if storefront.countryCode == "SGP" {
                    XCTAssertEqual(plan.priceFormatStyle.currencyCode, "SGD")
                    XCTAssertEqual(plan.price, Decimal(index == 0 ? 698 : 6998) / 100)
                }
            }
            print("Horizon catalog storefront \(storefront.countryCode)")
            if let start = UInt64(environment["HORIZON_MONTHLY_SINCE"] ?? ""), start > 0 {
                await verifyMonthly(since: Date(timeIntervalSince1970: TimeInterval(start)), bundle: id, group: group,
                                    checkHosting: environment["HORIZON_TEST_HOSTING"] == "1")
                return
            }
            let start = try XCTUnwrap(UInt64(environment["HORIZON_TRIAL_SINCE"] ?? ""))
            guard start > 0 else { return }
            // Accelerated subscriptions can renew before the next test runs.
            // Look for the initial trial in history, never infer it from access.
            let since = Date(timeIntervalSince1970: TimeInterval(start))
            var trial: Transaction?
            var renewals: [(original: UInt64, product: String, date: Date)] = []
            for await result in Transaction.all {
                guard case .verified(let sale) = result,
                    sale.environment == .sandbox, sale.appBundleID == id,
                    sale.subscriptionGroupID == group, MacSubscription.ids.contains(sale.productID),
                    sale.productType == .autoRenewable, sale.ownershipType == .purchased,
                    sale.purchaseDate >= since, sale.purchaseDate <= Date(),
                    let expiration = sale.expirationDate, expiration > sale.purchaseDate,
                    sale.revocationDate == nil
                else { continue }
                if sale.id == sale.originalID, sale.reason == .purchase,
                    sale.offer?.type == .introductory, sale.offer?.paymentMode == .freeTrial {
                    guard trial == nil else { return XCTFail("Several trials matched. Use a more recent start time.") }
                    trial = sale
                } else if sale.id != sale.originalID, sale.reason == .renewal {
                    renewals.append((sale.originalID, sale.productID, sale.purchaseDate))
                }
            }
            guard let trial else { return XCTFail("No verified Apple sandbox trial since the requested time.") }
            print("Horizon verified sandbox trial \(trial.productID)")
            // StoreKit may return the renewal before the original transaction.
            if renewals.contains(where: {
                $0.original == trial.id && $0.product == trial.productID && $0.date > trial.purchaseDate
            }) {
                print("Horizon verified sandbox renewal \(trial.productID)")
            }
            // Read only. Starting the normal app observer may finish transactions.
            var active = false
            for await result in Transaction.currentEntitlements {
                guard case .verified(let current) = result, current.environment == .sandbox,
                    current.appBundleID == id, current.originalID == trial.id,
                    current.productID == trial.productID, current.subscriptionGroupID == group,
                    current.ownershipType == .purchased, current.productType == .autoRenewable,
                    current.revocationDate == nil, !current.isUpgraded, current.purchaseDate <= Date(),
                    let expiration = current.expirationDate, expiration > Date()
                else { continue }
                print("Horizon verified sandbox access \(current.productID)")
                active = true
                if current.id == trial.id {
                    print("Horizon trial seconds remaining \(max(0, Int(expiration.timeIntervalSinceNow)))")
                }
                break
            }
            // Absence from currentEntitlements alone is never proof of expiry.
            // Match the latest signed period to the test account and trial.
            if !active, let status = await trial.subscriptionStatus, status.state == .expired,
                case .verified(let expired) = status.transaction,
                expired.environment == .sandbox, expired.appBundleID == id,
                expired.originalID == trial.id, expired.productID == trial.productID,
                expired.subscriptionGroupID == group, expired.appTransactionID == trial.appTransactionID,
                expired.productType == .autoRenewable, expired.ownershipType == .purchased,
                !expired.isUpgraded, expired.revocationDate == nil,
                let end = expired.expirationDate, end > expired.purchaseDate, end <= Date(),
                expired.purchaseDate >= trial.purchaseDate
            {
                print("Horizon verified sandbox expiry \(expired.productID)")
            }
            if !(await MacSubscription.trialEligible(plans)) {
                print("Horizon repeat trial unavailable")
            }
        }

        // A customer who already used the annual trial can buy a month without
        // another trial. An old renewal or an annual transaction is not evidence
        // of the new checkout. Keep all purchase identifiers in this process.
        private func verifyMonthly(since: Date, bundle: String, group: String, checkHosting: Bool) async {
            func valid(_ item: Transaction) -> Bool {
                item.environment == .sandbox && item.appBundleID == bundle
                    && item.subscriptionGroupID == group && item.productID == "horizon.mac.monthly"
                    && item.productType == .autoRenewable && item.ownershipType == .purchased
                    && item.purchaseDate >= since && item.purchaseDate <= Date()
                    && (item.expirationDate ?? .distantPast) > item.purchaseDate && item.revocationDate == nil
            }
            var purchase: Transaction?
            var renewals = [Transaction]()
            for await result in Transaction.all {
                guard case .verified(let item) = result, valid(item) else { continue }
                if item.reason == .purchase {
                    guard purchase == nil else { return XCTFail("Multiple monthly purchases in the selected interval.") }
                    purchase = item
                } else if item.reason == .renewal {
                    renewals.append(item)
                }
            }
            guard let purchase else {
                // Diagnose a missing record without logging transactions, account
                // identifiers, prices, raw errors or signed data.
                guard let result = await Transaction.latest(for: "horizon.mac.monthly") else {
                    return XCTFail("No monthly record returned by Apple.")
                }
                guard case .verified(let latest) = result, latest.environment == .sandbox,
                    latest.appBundleID == bundle, latest.subscriptionGroupID == group,
                    latest.productID == "horizon.mac.monthly" else {
                    return XCTFail("No matching verified monthly test record.")
                }
                guard latest.purchaseDate >= since else {
                    return XCTFail("Only older monthly records returned by Apple.")
                }
                return XCTFail("No verified monthly sandbox purchase in the selected interval.")
            }
            print("Horizon monthly sandbox purchase verified")
            if renewals.contains(where: {
                $0.originalID == purchase.originalID && $0.appTransactionID == purchase.appTransactionID
                    && $0.purchaseDate > purchase.purchaseDate && $0.id != purchase.id
            }) {
                print("Horizon monthly sandbox renewal verified")
            }
            for await result in Transaction.currentEntitlements {
                guard case .verified(let current) = result, valid(current), current.originalID == purchase.originalID,
                    current.appTransactionID == purchase.appTransactionID,
                    current.purchaseDate >= purchase.purchaseDate, !current.isUpgraded,
                    let expiration = current.expirationDate, expiration > Date()
                else { continue }
                print("Horizon monthly sandbox access verified")
                if checkHosting {
                    await verifyHosting(current, signed: result.jwsRepresentation, end: expiration)
                }
                return
            }
            if let status = await purchase.subscriptionStatus, status.state == .expired,
                case .verified(let latest) = status.transaction, valid(latest), !latest.isUpgraded,
                latest.originalID == purchase.originalID, latest.appTransactionID == purchase.appTransactionID,
                latest.purchaseDate >= purchase.purchaseDate,
                let end = latest.expirationDate, end <= Date() {
                print("Horizon monthly sandbox expiry verified")
            }
        }

        // One test request through the actual client. No alert, no listener,
        // no installed grant and no output of receipts or account identifiers.
        private func verifyHosting(_ sale: Transaction, signed: String, end: Date) async {
            guard sale.environment == .sandbox, end > Date(), FallbackOffer.enabled,
                  let test = StoreHosting.Purchase(accountID: sale.appTransactionID, period: sale.id,
                        end: end, environment: sale.environment.rawValue, bundle: sale.appBundleID, jws: signed)
            else { return XCTFail("Sandbox hosting prerequisites missing.") }
            let scope = StoreHosting.Scope(connections: true, alerts: false)
            do {
                let granted = try await StoreHosting.renew(test, scope: scope)
                guard granted.valid, granted.scope == scope, granted.end <= end else {
                    return XCTFail("Sandbox hosting grant mismatch.")
                }
                print("Horizon monthly sandbox hosting verified")
            } catch StoreHosting.Failure.denied {
                XCTFail("Sandbox hosting denied.")
            } catch StoreHosting.Failure.capacity {
                XCTFail("Sandbox hosting at capacity.")
            } catch StoreHosting.Failure.keychain {
                XCTFail("Sandbox hosting keychain unavailable.")
            } catch StoreHosting.Failure.unavailable {
                XCTFail("Sandbox hosting route unavailable.")
            } catch {
                XCTFail("Sandbox hosting response unconfirmed.")
            }
        }
    }
#endif
