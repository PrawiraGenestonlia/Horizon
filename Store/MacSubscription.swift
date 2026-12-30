import Foundation
import Observation
import StoreKit
#if os(macOS) && HORIZON_APP_STORE
    import HorizonKit
#endif

/// This source belongs to the sandboxed Mac target and the isolated test bundle only.
/// Subscription state never creates a pairing, permission or biometric credential.
@MainActor @Observable
final class MacSubscription {
    static let shared = MacSubscription()
    static let ids = ["horizon.mac.monthly", "horizon.mac.annual"]

    // The storefront controls local prices and introductory eligibility.
    // Never silently sell only the more expensive period if a product is missing.
    static func offer(_ loaded: [Product]) -> [Product]? {
        let ordered = ids.compactMap { id in loaded.first { $0.id == id } }
        guard ordered.count == 2, loaded.count == ordered.count,
            ordered.allSatisfy({ $0.type == .autoRenewable && $0.price > 0 }),
            ordered[0].priceFormatStyle.currencyCode == ordered[1].priceFormatStyle.currencyCode,
            let monthly = ordered[0].subscription, let annual = ordered[1].subscription,
            !monthly.subscriptionGroupID.isEmpty,
            monthly.subscriptionGroupID == annual.subscriptionGroupID,
            monthly.subscriptionPeriod.value == 1, monthly.subscriptionPeriod.unit == .month,
            annual.subscriptionPeriod.value == 1, annual.subscriptionPeriod.unit == .year
        else { return nil }
        return ordered
    }

    // A storefront or Apple Account can change while the sheet is visible.
    // Compare the actual terms again before handing control to StoreKit.
    static func sameTerms(_ shown: Product, trial: Bool, current: Product, eligible: Bool) -> Bool {
        shown.id == current.id && shown.type == current.type && trial == eligible
            && shown.price == current.price && shown.displayPrice == current.displayPrice
            && shown.priceFormatStyle.currencyCode == current.priceFormatStyle.currencyCode
            && shown.subscription?.subscriptionGroupID == current.subscription?.subscriptionGroupID
    }

    static func trialEligible(_ products: [Product]) async -> Bool {
        guard let periods = offer(products), let group = periods.first?.subscription else { return false }
        for product in periods {
            guard let intro = product.subscription?.introductoryOffer,
                intro.paymentMode == .freeTrial, intro.periodCount == 1,
                (intro.period.unit == .week && intro.period.value == 2)
                    || (intro.period.unit == .day && intro.period.value == 14)
            else { return false }
        }
        return await group.isEligibleForIntroOffer
    }

    struct Access: Equatable {
        let transactionID: UInt64
        let product: String
        let until: Date
        let grace: Bool
        let renewing: Bool?
        var testPurchase = false

        // Keep the existing SwiftUI session mounted through a verified
        // auto-renewal boundary. This is *only* a presentation decision.
        func keepsDashboard(at now: Date) -> Bool {
            now < until || renewalWait(at: now) > 0
        }

        // Bound teardown of an existing host, never the right to start a new
        // session. Count from the verified deadline even after a long sleep.
        func renewalWait(at now: Date) -> TimeInterval {
            guard renewing == true, !grace, now >= until else { return 0 }
            return max(0, until.addingTimeInterval(15).timeIntervalSince(now))
        }

        // A delayed renewal may arrive without another notification. Skip
        // missed checks after waking, and never restart the window on refresh.
        func remainingChecks(at now: Date) -> [TimeInterval] {
            guard renewing == true, !grace, now >= until else { return [] }
            let elapsed = now.timeIntervalSince(until)
            return [20.0, 30, 45, 60].compactMap { $0 > elapsed ? $0 - elapsed : nil }
        }
    }

    private(set) var access: Access?
    private(set) var checked = false
    private enum RestorePhase { case idle, syncing, waiting, rechecking }
    private var restorePhase: RestorePhase = .idle
    @ObservationIgnored private var restoreID: UUID?
    var restoring: Bool { restorePhase == .syncing || restorePhase == .rechecking }
    var restoreInFlight: Bool { restorePhase != .idle }
    var restoreTitle: String {
        switch restorePhase {
        case .idle: "Restore Purchases"
        case .syncing: "Restoring…"
        case .waiting: "Check Again"
        case .rechecking: "Checking…"
        }
    }
    var restoreDisabled: Bool { restoring || checkingOut || confirmingPurchase }
    private(set) var checkingOut = false
    var confirmingPurchase: Bool { processing > 0 || delivery != nil }
    var canSubscribe: Bool {
        access == nil && !checkingRenewal && !checkingOut && !restoreInFlight && !confirmingPurchase
    }
    func beginCheckout() -> Bool {
        guard canSubscribe else { return false }
        checkingOut = true
        return true
    }
    func endCheckout() { checkingOut = false }
    private var resultNotice: String?
    private(set) var notice: String? {
        get {
            if let resultNotice { return resultNotice }
            guard restorePhase == .waiting, !available else { return nil }
            return "Waiting for Apple. Finish any App Store sign-in prompt, then check again. There’s no need to subscribe again."
        }
        set { resultNotice = newValue }
    }
    // Only available authorizes a new connection. Removing Home from the
    // window also detaches a live desktop, so that decision is separate.
    var available: Bool { access.map { $0.until > Date() } ?? false }
    var showsDashboard: Bool { access?.keepsDashboard(at: .now) == true }
    var checkingRenewal: Bool { expiryCheck != nil || lateCheck != nil }
    private(set) var expiredTestPeriod: Date?
    @ObservationIgnored private var withdrawn: Set<UInt64> = []
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var recovery: Task<Void, Never>?
    private var processing = 0
    @ObservationIgnored private var finishing: Set<UInt64> = []
    #if DEBUG
        var processingUpdate: Bool { processing > 0 }
        var checkingLaunchPeriod: Bool { launchCandidate != nil }
        func receivedRefund(_ id: UInt64) -> Bool { withdrawn.contains(id) }
    #endif
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var statusObserver: Task<Void, Never>?
    @ObservationIgnored private var reconciliation: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    private var expiryCheck: Task<Void, Never>?
    private var lateCheck: Task<Void, Never>?
    @ObservationIgnored private var settlement: Task<Void, Never>?
    private var delivery: Task<Void, Never>?
    @ObservationIgnored private var startupDeadline: ContinuousClock.Instant?
    @ObservationIgnored private var launchCandidate: (id: UInt64, recheck: ContinuousClock.Instant)?
    @ObservationIgnored private var changed: (Bool) -> Void = { _ in }

    func start(changed: @escaping (Bool) -> Void) {
        guard observer == nil else { return }
        startupDeadline = .now.advanced(by: .seconds(4))
        self.changed = changed
        observer = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self, !Task.isCancelled else { return }
                await consume(update)
            }
        }
        // Auto-renewal and billing recovery can change without a new sale,
        // including when there are no windows open. Never grant on a hint.
        statusObserver = Task { [weak self] in
            for await status in Product.SubscriptionInfo.Status.updates {
                guard let self, !Task.isCancelled else { return }
                // A status update may arrive before the transaction observer.
                // Only signed negative evidence can change access here.
                if case .verified(let item) = status.transaction {
                    recordWithdrawal(item)
                }
                await refresh()
            }
        }
        // Reconcile an interrupted checkout after relaunch even if Apple
        // does not send another update for the original transaction.
        recovery = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await refresh()
            for await item in Transaction.unfinished {
                guard !Task.isCancelled else { return }
                await consume(item)
            }
        }
    }

    func stop() {
        revision += 1
        restoreID = nil
        restorePhase = .idle
        notice = nil
        recovery?.cancel()
        recovery = nil
        observer?.cancel()
        observer = nil
        statusObserver?.cancel()
        statusObserver = nil
        reconciliation?.cancel()
        reconciliation = nil
        timer?.cancel()
        timer = nil
        lateCheck?.cancel()
        lateCheck = nil
        expiredTestPeriod = nil
        expiryCheck?.cancel()
        expiryCheck = nil
        settlement?.cancel()
        settlement = nil
        delivery?.cancel()
        delivery = nil
        startupDeadline = nil
        launchCandidate = nil
        checked = false
        access = nil
        #if os(macOS) && HORIZON_APP_STORE
            if self === Self.shared { StoreRegistration.shared.update(nil) }
        #endif
        withdrawn.removeAll()
        changed = { _ in }
    }

    private static func recognized(_ item: Transaction) -> Bool {
        guard ids.contains(item.productID), item.productType == .autoRenewable, item.ownershipType == .purchased,
            item.appBundleID == Bundle.main.bundleIdentifier
        else { return false }
        #if DEBUG
            if item.environment == .xcode { return true }
        #endif
        return item.environment == .production || item.environment == .sandbox
    }

    private static func grant(_ item: Transaction) async -> Access? {
        guard recognized(item), item.revocationDate == nil, !item.isUpgraded,
            let end = item.expirationDate
        else { return nil }
        let current = await item.subscriptionStatus
        if let current {
            guard current.state == .subscribed || current.state == .inGracePeriod,
                case .verified(let reported) = current.transaction, reported.revocationDate == nil,
                reported.id == item.id, !reported.isUpgraded
            else { return nil }
        }
        if end > Date(), current?.state != .inGracePeriod {
            var renewing: Bool?
            if let current, case .verified(let info) = current.renewalInfo,
                info.originalTransactionID == item.originalID
            { renewing = info.willAutoRenew }
            return Access(transactionID: item.id, product: item.productID, until: end, grace: false,
                          renewing: renewing, testPurchase: item.environment == .sandbox)
        }
        guard let status = current, status.state == .inGracePeriod,
            case .verified(let transaction) = status.transaction, transaction.id == item.id,
            case .verified(let renewal) = status.renewalInfo,
            renewal.originalTransactionID == item.originalID,
            let grace = renewal.gracePeriodExpirationDate, grace > Date()
        else { return nil }
        return Access(transactionID: item.id, product: item.productID, until: grace, grace: true,
                      renewing: nil, testPurchase: item.environment == .sandbox)
    }

    func refresh() async {
        revision += 1
        // All callers wait for the same final snapshot. A concurrent status
        // callback must not cause a purchase to finish against an old grant.
        if let reconciliation { return await reconciliation.value }
        let task = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let ticket = revision
                await readEntitlements(ticket: ticket)
                guard !Task.isCancelled else { return }
                if ticket == revision {
                    reconciliation = nil
                    return
                }
            }
        }
        reconciliation = task
        await task.value
    }

    private func hasUndeliveredPurchase() async -> Bool {
        for await result in Transaction.unfinished {
            guard !Task.isCancelled else { return false }
            if case .verified(let sale) = result, Self.recognized(sale),
                !withdrawn.contains(sale.id), sale.revocationDate == nil, !sale.isUpgraded,
                let end = sale.expirationDate, end > Date() { return true }
        }
        return false
    }

    // The latest signed transaction can carry a refund even after StoreKit
    // has removed it from currentEntitlements and the unfinished queue. Never
    // restore from history. Only use it to reject the exact withdrawn period.
    private func recordWithdrawal(_ item: Transaction) {
        guard Self.recognized(item), item.revocationDate != nil || item.isUpgraded,
              withdrawn.insert(item.id).inserted else { return }
        if access?.transactionID == item.id {
            revision += 1
            setAccess(nil)
        }
    }

    private func readEntitlements(ticket: Int) async {
        var newest: Access?
        #if os(macOS) && HORIZON_APP_STORE
            var purchase: StoreHosting.Purchase?
        #endif
        var invalid = false
        if !checked, startupDeadline != nil {
            // The unfinished queue can already contain a refund while both
            // the latest record and currentEntitlements still show a sale.
            for await result in Transaction.unfinished {
                guard ticket == revision, !Task.isCancelled else { return }
                if case .verified(let item) = result { recordWithdrawal(item) }
            }
        }
        var testExpiry: Date?
        for id in Self.ids {
            let result = await Transaction.latest(for: id)
            guard ticket == revision, !Task.isCancelled else { return }
            if case .verified(let latest) = result, latest.productID == id {
                recordWithdrawal(latest)
                // Explain accelerated periods on the development Mac only.
                // A historical transaction can never start the host.
                if Self.recognized(latest), latest.environment == .sandbox, !withdrawn.contains(latest.id),
                    let end = latest.expirationDate, end <= Date(), end > (testExpiry ?? .distantPast)
                {
                    testExpiry = end
                }
            }
        }
        for await receipt in Transaction.currentEntitlements {
            guard ticket == revision, !Task.isCancelled else { return }
            switch receipt {
            case .unverified(let item, _):
                if Self.ids.contains(item.productID) { invalid = true }
            case .verified(let item):
                recordWithdrawal(item)
                if !withdrawn.contains(item.id), let candidate = await Self.grant(item),
                    candidate.until > (newest?.until ?? .distantPast)
                {
                    newest = candidate
                    #if os(macOS) && HORIZON_APP_STORE
                        purchase = StoreHosting.Purchase(
                            accountID: item.appTransactionID, period: item.id, end: candidate.until,
                            environment: item.environment.rawValue, bundle: item.appBundleID,
                            jws: receipt.jwsRepresentation)
                    #endif
                }
            }
        }
        guard ticket == revision, !Task.isCancelled else { return }
        // StoreKit can replay a cached, still-signed positive snapshot on
        // launch, then deliver a refund on a later turn. Keep the host closed
        // until a second read confirms the same period after the observers
        // have started. A timer alone never grants an entitlement.
        if !checked, startupDeadline != nil, let candidate = newest {
            if launchCandidate?.id != candidate.transactionID {
                launchCandidate = (candidate.transactionID, .now.advanced(by: .seconds(2)))
            }
            if let wait = launchCandidate, ContinuousClock.now < wait.recheck {
                do { try await Task.sleep(until: wait.recheck, clock: .continuous) } catch { return }
                if ticket == revision { revision += 1 }
                return
            }
        }
        // On a cold launch the transaction queue can be ahead of the current
        // entitlement. Stay on Checking instead of flashing a second checkout.
        // The queue cannot grant access. The same deadline spans all callbacks.
        if !checked, newest == nil, !invalid, let deadline = startupDeadline,
            ContinuousClock.now < deadline, await hasUndeliveredPurchase() {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            if ticket == revision { revision += 1 }
            return
        }
        guard ticket == revision, !Task.isCancelled else { return }
        startupDeadline = nil
        launchCandidate = nil
        // Renewal updates and the previous period's expiration can arrive
        // out of order. Only keep a running session during the bounded check.
        // available stays false for new admissions until receipt verification.
        if newest == nil, !invalid, awaitingRenewal() { return }
        expiredTestPeriod = newest == nil && !invalid ? testExpiry : nil
        if newest == nil, !invalid, let current = access, current.until <= Date() {
            expireIfNeeded(at: .now)
            return
        }
        if access != newest || !checked || timer == nil { setAccess(newest) }
        #if os(macOS) && HORIZON_APP_STORE
            if self === Self.shared, available { StoreRegistration.shared.update(purchase) }
        #endif
        if available {
            notice = nil
        } else if invalid {
            notice = "Apple couldn’t verify this subscription. Try Restore Purchases."
        }
    }

    private func setAccess(_ value: Access?) {
        expiryCheck?.cancel()
        expiryCheck = nil
        timer?.cancel()
        let previouslyActive = access != nil
        let previouslyChecked = checked
        access = value.flatMap { $0.until > Date() ? $0 : nil }
        if available {
            lateCheck?.cancel()
            lateCheck = nil
            expiredTestPeriod = nil
            delivery?.cancel()
            delivery = nil
        }
        #if os(macOS) && HORIZON_APP_STORE
            if self === Self.shared, access == nil { StoreRegistration.shared.update(nil) }
        #endif
        checked = true
        if !previouslyChecked || previouslyActive != available { changed(available) }
        // Status changes sometimes precede the unfinished transaction. Only
        // settle a verified delivery for the current period. This check reads
        // StoreKit's queue and never initiates a purchase.
        settlement?.cancel()
        settlement = nil
        if let id = access?.transactionID {
            settlement = Task { [weak self] in
                for delay in [150, 850, 2000] {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    guard let self, !Task.isCancelled, access?.transactionID == id, available else { return }
                    for await item in Transaction.unfinished {
                        guard !Task.isCancelled else { return }
                        guard case .verified(let sale) = item, sale.id == id, Self.recognized(sale),
                            access?.transactionID == id, available else { continue }
                        recordWithdrawal(sale)
                        if !Task.isCancelled { await finish(sale) }
                    }
                }
            }
        }
        // Expiration must also take effect when the window is hidden, offline
        // or asleep. Updates and foreground refreshes supersede this timer.
        timer = Task { [weak self, until = access?.until] in
            let remaining = max(0, until?.timeIntervalSinceNow ?? 900)
            // Check for renewal before expiry, including with the window closed.
            let delay = remaining > 65 ? min(900, remaining - 60) : remaining
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            timer = nil
            if let until, until > Date() {
                setAccess(access)
            } else if !awaitingRenewal() {
                expireIfNeeded(at: Date())
            }
            await refresh()
        }
    }

    // Either the status callback or the timer can be first at the boundary.
    // Keep one independent deadline even when StoreKit reads are slow.
    private func awaitingRenewal() -> Bool {
        guard let current = access, !withdrawn.contains(current.transactionID) else { return false }
        let wait = current.renewalWait(at: Date())
        guard wait > 0 else { return false }
        if expiryCheck == nil {
            let deadline = ContinuousClock.now.advanced(by: .seconds(wait))
            expiryCheck = Task { [weak self] in
                // A StoreKit notification can precede the matching entitlement.
                // Check again during the existing window without extending it.
                for delay in [1, 2, 4, 3, 2, 2] {
                    let tick = ContinuousClock.now.advanced(by: .seconds(delay))
                    guard tick < deadline else { break }
                    do { try await Task.sleep(until: tick, clock: .continuous) } catch { return }
                    guard let self, !Task.isCancelled, access == current else { return }
                    // Do not block the hard deadline on a StoreKit read.
                    Task { [weak self] in
                        guard let self, access == current, expiryCheck != nil else { return }
                        await refresh()
                    }
                }
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard let self, !Task.isCancelled, access == current else { return }
                expireIfNeeded(at: Date())
                await refresh()
            }
        }
        return true
    }

    func expireIfNeeded(at now: Date) {
        guard let access, access.until <= now else { return }
        revision += 1
        setAccess(nil)
        // The hosting deadline is final. StoreKit can deliver a renewal
        // later without another callback. Re-read only, with checkout held
        // briefly and no access, no sync prompt and no automatic purchase.
        let checks = access.remainingChecks(at: now)
        guard !checks.isEmpty, !withdrawn.contains(access.transactionID), lateCheck == nil else { return }
        let start = ContinuousClock.now
        lateCheck = Task { [weak self] in
            for delay in checks {
                let tick = start.advanced(by: .seconds(delay))
                do { try await Task.sleep(until: tick, clock: .continuous) } catch { return }
                guard let self, !Task.isCancelled, self.access == nil else { return }
                if withdrawn.contains(access.transactionID) {
                    lateCheck = nil
                    return
                }
                if delay == checks.last || Date() >= access.until.addingTimeInterval(60) {
                    // Checkout still verifies access afresh before any purchase.
                    lateCheck = nil
                    await refresh()
                    return
                }
                if let next = checks.first(where: { $0 > delay }),
                    start.advanced(by: .seconds(next)) <= .now { continue }
                Task { [weak self] in
                    guard let self, lateCheck != nil, self.access == nil else { return }
                    await refresh()
                }
            }
        }
    }

    func restore() async {
        await restore(after: .seconds(12)) { try await AppStore.sync() }
    }

    // An Apple sign-in prompt can outlive the window that requested it. While
    // that single sync is outstanding, Check Again only reads signed access.
    // Keep checkout locked until the original request settles.
    func restore(after delay: Duration, sync: @MainActor () async throws -> Void) async {
        guard !restoreDisabled else { return }
        if let id = restoreID {
            restorePhase = .rechecking
            let feedback = restoreFeedback(id, after: delay)
            defer { feedback.cancel() }
            await refresh()
            guard restoreID == id, restorePhase == .rechecking else { return }
            restorePhase = .waiting
            if !available, resultNotice == nil {
                notice = "Still waiting for Apple. Finish any App Store sign-in prompt. If none appears, reopen Horizon and restore purchases."
            }
            return
        }
        let id = UUID()
        restoreID = id
        restorePhase = .syncing
        notice = nil
        let feedback = restoreFeedback(id, after: delay)
        defer {
            feedback.cancel()
            if restoreID == id {
                restoreID = nil
                restorePhase = .idle
            }
        }
        do {
            try await sync()
            guard restoreID == id else { return }
            feedback.cancel()
            restorePhase = .syncing
            let verifying = restoreFeedback(id, after: delay)
            defer { verifying.cancel() }
            notice = nil
            await refresh()
            guard restoreID == id else { return }
            if !available && resultNotice == nil {
                notice = "No active Horizon subscription was found for this Apple Account."
            }
        } catch StoreKitError.userCancelled {
            if restoreID == id { notice = "Restore canceled. You can restore purchases again when you’re ready." }
        } catch {
            guard restoreID == id else { return }
            notice = "Couldn’t restore purchases. Check the App Store and try again."
        }
    }

    private func restoreFeedback(_ id: UUID, after delay: Duration) -> Task<Void, Never> {
        Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, restoreID == id, restoring else { return }
            restorePhase = .waiting
        }
    }

    func consume(_ receipt: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = receipt, Self.recognized(transaction) else {
            notice = "Apple couldn’t verify this purchase. Try Restore Purchases."
            return
        }
        processing += 1
        defer { processing -= 1 }
        recordWithdrawal(transaction)
        await refresh()
        guard !Task.isCancelled else { return }
        // Never finish a new paid transaction until access was delivered.
        if access?.transactionID == transaction.id || transaction.revocationDate != nil || transaction.isUpgraded
            || (transaction.expirationDate ?? .distantFuture) <= Date()
        {
            await finish(transaction)
        } else if !withdrawn.contains(transaction.id) {
            guard delivery == nil else { return }
            notice = "Checking your purchase with Apple…"
            // A relaunch can see an unfinished sale before currentEntitlements
            // catches up. Re-read the verified state only. Never replay checkout.
            delivery = Task { [weak self] in
                for delay in [250, 750, 1500, 3000, 6000] {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    guard let self, !Task.isCancelled else { return }
                    if withdrawn.contains(transaction.id) { break }
                    await refresh()
                    guard !Task.isCancelled else { return }
                    if access?.transactionID == transaction.id && available { break }
                }
                guard let self, !Task.isCancelled else { return }
                delivery = nil
                if !available { notice = "Apple hasn’t confirmed access yet. Try Restore Purchases." }
            }
        }
    }

    private func finish(_ transaction: Transaction) async {
        guard finishing.insert(transaction.id).inserted else { return }
        defer { finishing.remove(transaction.id) }
        await transaction.finish()
    }

    func purchaseFinished(_ outcome: Result<Product.PurchaseResult, Error>) async {
        switch outcome {
        case .success(.success(let transaction)): await consume(transaction)
        case .success(.pending): notice = "Waiting for Apple to approve your purchase."
        case .success(.userCancelled): notice = nil
        case .failure, .success:
            notice = "Couldn’t confirm a subscription. Check your purchases before trying again."
        }
    }
}
