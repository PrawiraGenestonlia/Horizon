#if os(macOS) && HORIZON_APP_STORE
    import Foundation
    import HorizonKit
    import Observation

    /// StoreKit decides local hosting. The service can only add delivery routes.
    /// Its response never edits trusted devices, passwords or control grants.
    @MainActor @Observable final class StoreRegistration {
        static let shared = StoreRegistration()
        private(set) var issue: String?
        private(set) var checking = false
        private(set) var throttled = false
        @ObservationIgnored private var purchase: StoreHosting.Purchase?
        @ObservationIgnored private var scope: StoreHosting.Scope?
        @ObservationIgnored private var work: Task<Void, Never>?
        @ObservationIgnored private var expiry: Task<Void, Never>?
        @ObservationIgnored private var generation = UUID()
        @ObservationIgnored private var lease: StoreHosting.Lease?
        @ObservationIgnored private var recovery = StoreHosting.Recovery()
        @ObservationIgnored private var cooldown = StoreHosting.Cooldown()
        @ObservationIgnored private var refresh: Task<Void, Never>?

        private var requested: StoreHosting.Scope {
            .init(connections: FallbackOffer.enabled,
                  alerts: TaskAlerts.production == true && UserDefaults.standard.bool(forKey: "allowTaskAlerts")
                    && UserDefaults.standard.bool(forKey: "shareTaskOutcome"))
        }

        func preferencesChanged() { update(purchase) }

        func routeRestored() {
            let want = requested
            guard want.connections || want.alerts, purchase != nil,
                want.alerts || !HomeServer.shared.localViewersOnly,
                recovery.request(needsRenewal: lease?.valid != true || issue != nil,
                                 checking: checking || refresh != nil)
            else { return }
            retry()
        }

        func retry() {
            guard !checking, refresh == nil, cooldown.remaining() == .zero else { return }
            let ticket = generation
            refresh = Task {
                defer { refresh = nil }
                await MacSubscription.shared.refresh()
                // A new entitlement or account may already have started its
                // own registration. Never cancel it to replay an older request.
                if ticket == generation && !checking { update(purchase, force: true) }
            }
        }

        func update(_ value: StoreHosting.Purchase?, force: Bool = false) {
            let want = requested
            let sameAccount = value?.account == purchase?.account
            let same = sameAccount && value?.period == purchase?.period
                && value?.end == purchase?.end && scope == want
            purchase = value
            // Repeated entitlement callbacks must not cancel an in-flight
            // renewal or defeat the retry delay during a service outage.
            if same && !force && work != nil && (value?.end ?? .distantPast) > .now { return }
            generation = UUID()
            work?.cancel()
            work = nil
            checking = false
            throttled = false
            issue = nil
            // Revoking one feature must not tear down the other feature's
            // listeners or discard an active task's phone subscriptions.
            let retained = lease?.retaining(for: value, requested: want)
            if !sameAccount || value == nil || retained?.scope != lease?.scope {
                apply(retained)
            }
            scope = want
            guard let value, value.end > Date(), want.connections || want.alerts else { return }
            let ticket = generation
            work = Task { [weak self] in
                defer {
                    if self?.generation == ticket { self?.work = nil }
                }
                var failures = 0
                // A manual retry applies to one attempt, not future renewals.
                var retryNow = force
                while let self, ticket == self.generation, !Task.isCancelled {
                    guard self.requested == want else { self.preferencesChanged(); return }
                    guard let current = self.purchase, current.end > .now else {
                        self.checking = false
                        self.throttled = false
                        self.issue = nil
                        self.apply(nil)
                        return
                    }
                    // Let unused leases expire normally. Keep checking the
                    // signed purchase locally and never interrupt phone alerts.
                    if !retryNow && !want.alerts && HomeServer.shared.localViewersOnly {
                        self.checking = false
                        self.throttled = false
                        self.issue = nil
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        continue
                    }
                    let remaining = self.cooldown.remaining()
                    if remaining > .zero {
                        self.throttled = true
                        self.report(.capacity(seconds: 60))
                        let wait = min(remaining, Duration.seconds(max(0, current.end.timeIntervalSinceNow)))
                        do { try await Task.sleep(for: wait) } catch { return }
                        continue
                    }
                    self.throttled = false
                    self.checking = true
                    retryNow = false
                    let delay: TimeInterval
                    do {
                        let renewed = try await StoreHosting.renew(current, scope: want)
                        guard !Task.isCancelled, ticket == self.generation else { return }
                        guard self.requested == want else { self.preferencesChanged(); return }
                        guard renewed.valid else { throw StoreHosting.Failure.denied }
                        self.apply(renewed)
                        self.issue = want.missing(from: renewed.scope).unavailableDescription
                        failures = 0
                        delay = StoreHosting.renewalDelay(lease: renewed.end, purchase: current.end)
                    } catch {
                        guard !Task.isCancelled, ticket == self.generation else { return }
                        if case StoreHosting.Failure.denied = error { self.apply(nil) }
                        if let lease = self.lease, !lease.valid { self.apply(nil) }
                        let failure = error as? StoreHosting.Failure ?? .offline
                        self.report(failure)
                        failures = min(failures + 1, 6)
                        if case .capacity(let seconds) = failure {
                            self.cooldown.deferRequests(seconds: seconds)
                            self.throttled = true
                            self.checking = false
                            continue
                        }
                        delay = min(failure.retryDelay(after: failures), max(1, self.lease?.end.timeIntervalSinceNow ?? 900),
                                    max(0, current.end.timeIntervalSinceNow))
                    }
                    self.checking = false
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
            }
        }

        private func report(_ failure: StoreHosting.Failure) {
            let current = lease?.valid == true ? lease?.scope : nil
            let summary = requested.missing(from: current).unavailableDescription
                ?? "Couldn’t renew service access yet."
            issue = summary + " " + failure.advice
        }

        private func apply(_ next: StoreHosting.Lease?) {
            let alertsBefore = TaskAlerts.configured
            let connectionsBefore = FallbackOffer.canHost
            let alertsChanged = lease?.scope.alerts != next?.scope.alerts
            let connectionsChanged = (lease?.scope.connections == true) != (next?.scope.connections == true)
            expiry?.cancel()
            expiry = nil
            lease = next
            StoreHosting.install(next)
            if let next {
                // A capacity hold or slow reply can outlast the old grant.
                // Retire its listeners without waiting for network activity.
                expiry = Task { [weak self] in
                    do { try await Task.sleep(until: next.deadline, clock: .continuous) } catch { return }
                    guard !Task.isCancelled, let self, self.lease?.deadline == next.deadline else { return }
                    self.apply(nil)
                    if let purchase = self.purchase, purchase.end > .now,
                       self.requested.alerts || !HomeServer.shared.localViewersOnly { self.report(.offline) }
                }
            }
            if connectionsChanged || connectionsBefore != FallbackOffer.canHost { HomeServer.shared.hostedAccessChanged() }
            if alertsChanged || alertsBefore != TaskAlerts.configured { TaskWatch.shared.refreshPhoneAlerts() }
        }
    }
#endif
