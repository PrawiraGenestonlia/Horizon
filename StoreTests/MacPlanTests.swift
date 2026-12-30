#if (targetEnvironment(simulator) || os(macOS)) && DEBUG
    #if os(macOS)
        @testable import Horizon
        import HorizonKit
        import SwiftUI
    #endif
    import StoreKit
    import StoreKitTest
    import XCTest

    // No storefront, product lookup or purchase code is included in the companion.
    @MainActor
    final class MacPlanTests: XCTestCase {
        #if os(macOS)
            func testSandboxHostReportsOnlyEventPermission() {
                XCTAssertTrue(MacControlAccess.storeHost)
                let allowed = CGPreflightPostEventAccess()
                XCTAssertEqual(MacControlAccess.current, allowed ? .ready : .events)
                print("Store host input preflight", allowed ? "permitted" : "view only")
            }

            override func setUpWithError() throws {
                try super.setUpWithError()
                // Abort before constructing a test session. A skipped suite could
                // otherwise make an incorrectly signed simulation look green.
                guard Bundle.main.bundleIdentifier == "org.example.Horizon.StoreSimulation" else {
                    throw NSError(domain: "MacPlanTests", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "Local StoreKit simulations require the separate Debug app identifier."
                    ])
                }
            }
        #endif

        func testCheckoutIsExclusiveAcrossWindows() async {
            let state = MacSubscription()
            XCTAssertTrue(state.beginCheckout())
            XCTAssertFalse(state.beginCheckout())
            await state.restore()
            XCTAssertFalse(state.restoring)
            XCTAssertNil(state.notice)
            state.endCheckout()
            XCTAssertTrue(state.beginCheckout())
            state.endCheckout()
        }

        func testDelayedRestoreRechecksWithoutAnotherSignIn() async throws {
            let state = MacSubscription()
            let (gate, reply) = AsyncStream<Void>.makeStream()
            var requests = 0
            let task = Task {
                await state.restore(after: .milliseconds(10)) {
                    requests += 1
                    for await _ in gate { break }
                    throw StoreKitError.userCancelled
                }
            }
            defer { reply.finish(); task.cancel(); state.stop() }
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while state.restoreTitle != "Check Again", ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(state.restoreTitle, "Check Again")
            XCTAssertNotNil(state.notice)
            XCTAssertFalse(state.restoreDisabled)
            XCTAssertFalse(state.beginCheckout())
            await state.restore(after: .seconds(1)) { requests += 1 }
            XCTAssertEqual(requests, 1)
            XCTAssertTrue(state.checked)
            XCTAssertTrue(state.restoreInFlight)
            XCTAssertFalse(state.beginCheckout())
            reply.finish()
            await task.value
            XCTAssertFalse(state.restoreInFlight)
            XCTAssertEqual(state.restoreTitle, "Restore Purchases")
            XCTAssertTrue(state.notice?.hasPrefix("Restore canceled") == true)
            XCTAssertTrue(state.beginCheckout())
            state.endCheckout()
        }

        func testOldRestoreCannotOverwriteNextRequest() async throws {
            let state = MacSubscription()
            let (gate, reply) = AsyncStream<Void>.makeStream()
            let task = Task {
                await state.restore(after: .seconds(10)) {
                    for await _ in gate { break }
                }
            }
            defer { reply.finish(); task.cancel(); state.stop() }
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while !state.restoring, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(state.restoreDisabled)
            await state.restore(after: .seconds(10)) { XCTFail("Duplicate restore") }
            state.stop()
            await state.restore(after: .seconds(10)) { throw StoreKitError.networkError(URLError(.notConnectedToInternet)) }
            XCTAssertFalse(state.restoreInFlight)
            let issue = try XCTUnwrap(state.notice)
            reply.finish()
            await task.value
            XCTAssertEqual(state.notice, issue)
            XCTAssertFalse(state.checked)
            XCTAssertFalse(state.available)
        }

        // buyProduct and the local StoreKit queue do not update atomically.
        // Keep the host stopped until this exact sale is visible for replay.
        private func waitForUndeliveredPurchase(_ id: UInt64, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(6))
            repeat {
                for await item in Transaction.unfinished {
                    if case .verified(let sale) = item, sale.id == id { return }
                }
                try await Task.sleep(for: .milliseconds(50))
            } while ContinuousClock.now < deadline
            XCTFail("The verified sale never appeared in the unfinished queue.", line: line)
        }

        // Only the app's launch path should reconcile this purchase.
        private func expectRestoredAtLaunch(_ id: UInt64, line: UInt = #line) async throws {
            let plan = MacSubscription.shared
            let deadline = ContinuousClock.now.advanced(by: .seconds(6))
            repeat {
                if plan.checked && plan.available && plan.access?.transactionID == id { return }
                try await Task.sleep(for: .milliseconds(50))
            } while ContinuousClock.now < deadline
            XCTFail("The relaunched app didn't restore the verified purchase on its own.", line: line)
        }

        // Do not wipe the test store while a verified update is being
        // finished. Require StoreKit to retire the matching transaction.
        private func waitForDelivery(_ id: UInt64, refund: Bool = false, line: UInt = #line) async throws {
            let plan = MacSubscription.shared
            let deadline = ContinuousClock.now.advanced(by: .seconds(6))
            while ContinuousClock.now < deadline {
                var unfinished = false
                for await item in Transaction.unfinished {
                    if case .verified(let transaction) = item, transaction.id == id { unfinished = true }
                }
                if !unfinished && !plan.processingUpdate && (!refund || plan.receivedRefund(id)) { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTFail("Test store still has an undelivered update.", line: line)
        }

        // StoreKit can deliver the transaction and its entitlement change on separate turns.
        private func expectPlan(_ expected: Bool, line: UInt = #line) async throws {
            let end = ContinuousClock.now.advanced(by: .seconds(6))
            let plan = MacSubscription.shared
            while true {
                await plan.refresh()
                if plan.checked && plan.available == expected { return }
                guard ContinuousClock.now < end else {
                    for await result in Transaction.currentEntitlements {
                        guard case .verified(let transaction) = result else { continue }
                        let state = await transaction.subscriptionStatus?.state
                        print(
                            "Local catalog state", transaction.productID, String(describing: state), "expired",
                            (transaction.expirationDate ?? .distantPast) <= Date())
                    }
                    XCTFail("Unexpected Mac plan entitlement", line: line)
                    return
                }
                try await Task.sleep(for: .milliseconds(100))
            }
        }

        #if os(macOS)
            // Check the SwiftUI controls in this test panel only.
            private func find(_ id: String, in element: AnyObject) -> AnyObject? {
                if element.accessibilityIdentifier?() == id { return element }
                for child in element.accessibilityChildren?() ?? [] {
                    if let match = find(id, in: child as AnyObject) { return match }
                }
                return nil
            }

            func testLocalDashboardActions() async throws {
                var requests = 0
                let plans = Binding(get: { false }, set: { if $0 { requests += 1 } })
                let controller = NSHostingController(
                    rootView: LocalStoreDashboard(plans: plans)
                        .horizonTheme().environment(\.accessibilityEnabled, true))
                let panel = NSPanel(
                    contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
                    styleMask: [.borderless], backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false
                controller.view.frame = panel.contentLayoutRect
                panel.contentView = controller.view
                defer {
                    panel.contentView = nil
                    panel.close()
                }
                try await Task.sleep(for: .milliseconds(850))
                controller.view.layoutSubtreeIfNeeded()
                let locked = try XCTUnwrap(find("sidebar.Remote Access", in: controller.view))
                XCTAssertEqual(locked.isAccessibilityEnabled?(), false)
                let original = try XCTUnwrap(find("subscription.plans", in: controller.view)?.accessibilityFrame?())
                XCTAssertGreaterThan(original.height, 28)
                let activity = try XCTUnwrap(find("sidebar.Activity", in: controller.view))
                XCTAssertEqual(activity.isAccessibilityEnabled?(), true)
                XCTAssertEqual(activity.accessibilityPerformPress?(), true)
                try await Task.sleep(for: .milliseconds(300))
                let restore = try XCTUnwrap(find("subscription.restore", in: controller.view))
                XCTAssertEqual(restore.isAccessibilityEnabled?(), true)
                XCTAssertEqual(requests, 0)
                let review = try XCTUnwrap(find("subscription.plans", in: controller.view))
                XCTAssertEqual(review.accessibilityFrame?(), original)
                XCTAssertEqual(review.isAccessibilityEnabled?(), true)
                XCTAssertEqual(review.accessibilityPerformPress?(), true)
                await Task.yield()
                XCTAssertEqual(requests, 1)
                XCTAssertFalse(MacSubscription.shared.checkingOut)

                // The same sidebar must route normally when the host supplies
                // its actions. Navigating to Devices must not itself start pairing.
                var page = ServerSection.overview.rawValue
                let unexpected = { XCTFail("Navigation must not initiate a connection.") }
                let active = ServerDashboard(
                    devices: [], available: [], local: false, issue: nil,
                    hosting: DashboardHosting(
                        pair: unexpected, scan: unexpected,
                        connectHost: { _ in unexpected() }, configureDisplay: { _ in unexpected() }),
                    present: { _ in unexpected() }, showDiagnostics: .constant(false),
                    selection: Binding(get: { page }, set: { page = $0 })
                ) { Text("Devices") }
                let host = NSHostingController(rootView: active.horizonTheme().environment(\.accessibilityEnabled, true))
                host.view.frame = panel.contentLayoutRect
                panel.contentView = host.view
                try await Task.sleep(for: .milliseconds(850))
                host.view.layoutSubtreeIfNeeded()
                let devices = try XCTUnwrap(find("sidebar.Remote Access", in: host.view))
                XCTAssertEqual(devices.isAccessibilityEnabled?(), true)
                XCTAssertEqual(devices.accessibilityPerformPress?(), true)
                await Task.yield()
                XCTAssertEqual(page, ServerSection.remote.rawValue)
                XCTAssertNil(find("subscription.plans", in: host.view))
                XCTAssertFalse(HomeServer.shared.running)
            }

            func testDeviceDashboardAndSettings() async throws {
                var draft = ViewerSettings()
                draft.name = "iPhone 17 Pro Max"
                draft.fastConnect = true
                draft.sound = true
                draft.control = true
                draft.display = UUID()
                let device = TrustedDevice(peer: String(repeating: "A", count: 64), key: PairSecret(), settings: draft)
                let unexpected = { XCTFail("Rendering settings must never start a connection or change access.") }
                let row = TrustedCard(device: device, inputReady: false, ready: true, primary: unexpected,
                            checkStatus: unexpected, manage: unexpected, forget: unexpected, refresh: unexpected)
                let dashboard = ServerDashboard(
                    devices: [device], available: [], local: true, issue: nil,
                    hosting: DashboardHosting(pair: unexpected, scan: unexpected,
                        connectHost: { _ in unexpected() }, configureDisplay: { _ in unexpected() }),
                    present: { _ in unexpected() }, showDiagnostics: .constant(false),
                    selection: .constant(ServerSection.remote.rawValue)
                ) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Devices").font(.title.bold())
                        row
                    }
                }
                let panel = NSPanel(
                    contentRect: NSRect(x: 0, y: 0, width: 1120, height: 724),
                    styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                    backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false
                panel.titleVisibility = .hidden
                panel.toolbar = NSToolbar(identifier: "DashboardLayout")
                let controller = NSHostingController(rootView: dashboard.horizonTheme()
                    .toolbar(removing: .title).environment(\.accessibilityEnabled, true))
                panel.contentViewController = controller
                panel.setContentSize(NSSize(width: 1120, height: 724))
                defer {
                    panel.contentViewController = nil
                    panel.close()
                }
                try await Task.sleep(for: .milliseconds(600))
                controller.view.layoutSubtreeIfNeeded()
                let brand = try XCTUnwrap(find("sidebar.server", in: controller.view)?.accessibilityFrame?())
                let safe = panel.convertToScreen(panel.contentLayoutRect)
                XCTAssertLessThanOrEqual(brand.maxY, safe.maxY)
                XCTAssertGreaterThan(brand.height, 0)
                // Offscreen split views only expose the active accessibility
                // column. Measure the actual row at the same detail width.
                let host = NSHostingController(rootView: row.frame(width: 820).horizonTheme()
                    .environment(\.accessibilityEnabled, true))
                host.view.frame = panel.contentLayoutRect
                panel.contentView = host.view
                try await Task.sleep(for: .milliseconds(450))
                let settingsID = "device.settings"
                let before = try XCTUnwrap(find(settingsID, in: host.view)?.accessibilityFrame?())
                XCTAssertGreaterThan(before.width, 60)
                try XCTSkipIf(HomeServer.shared.running, "Do not interrupt an active server.")
                HomeServer.shared.editing = true
                defer { HomeServer.shared.editing = false }
                try await Task.sleep(for: .milliseconds(250))
                host.view.layoutSubtreeIfNeeded()
                let during = try XCTUnwrap(find(settingsID, in: host.view)?.accessibilityFrame?())
                XCTAssertEqual(before, during)
                HomeServer.shared.editing = false
                try await recordLayout(dashboard, name: "Devices", width: 1120, height: 724)
                try await recordLayout(dashboard, name: "DevicesNarrow", width: 760, height: 520)
                let settings = RememberViewer(
                    device: draft.name, fingerprint: device.peer, saved: true, display: draft.display, desktop: true,
                    hasBiometricGrant: true, approval: UUID(), enabled: true, managed: device,
                    save: { _ in unexpected(); return false }, remove: { unexpected(); return false }, draft: draft)
                try await recordLayout(settings, name: "DeviceSettings", width: 536, height: 660)
                let now = Date(timeIntervalSince1970: 3600)
                let hour = (0..<60).map {
                    MinuteReading(date: now - Double(60 - $0) * 60, mark: .pass, name: "Mac health")
                }
                let detail = VStack(spacing: 0) {
                    MinuteHistory(entries: hour, now: now, selected: .constant(hour[10])).padding(24)
                    HostingNotice(message: "Encrypted Fallback is unavailable. You can still connect directly. The service is busy. We’ll try again automatically.",
                        icon: "exclamationmark.triangle") { Button("Check Again", action: unexpected) }
                }.frame(width: 450, height: 320).background(HorizonStyle.canvas)
                try await recordLayout(detail, name: "SelectedMinute", width: 450, height: 320)
            }

            func testDashboardWithoutHosting() async throws {
                ServerWatch.shared.start()
                let items = ServerSection.main
                XCTAssertEqual(ServerSection.overview.neighbor(in: items, direction: .down, hosting: false), .activity)
                XCTAssertEqual(ServerSection.activity.neighbor(in: items, direction: .up, hosting: false), .overview)
                XCTAssertEqual(ServerSection.overview.neighbor(in: items, direction: .down, hosting: true), .remote)
                XCTAssertNil(ServerSection.overview.neighbor(in: items, direction: .up, hosting: false))
                for section in ServerSection.allCases {
                    let paid = [.remote, .network, .readiness].contains(section)
                    XCTAssertEqual(section.isAvailable(hosting: false), !paid)
                    XCTAssertEqual(section.restored(hosting: false), paid ? .overview : section)
                    XCTAssertTrue(section.isAvailable(hosting: true))
                    XCTAssertEqual(section.restored(hosting: true), section)
                }
                XCTAssertFalse(HomeServer.shared.running)
                try await recordLayout(
                    LocalStoreDashboard(plans: .constant(false)), name: "MacLocalCompact", width: 560, height: 400)
                try await recordLayout(
                    LocalStoreDashboard(plans: .constant(false)), name: "MacLocal", width: 1120, height: 724)
                try await recordLayout(
                    HomePanelSheet(devices: [], local: false, topic: .savedDevices),
                    name: "MacSavedDevices", width: 500, height: 476)
                XCTAssertNotNil(ServerWatch.shared.latest)
                XCTAssertFalse(HomeServer.shared.running)
                XCTAssertFalse(MacSubscription.shared.checkingOut)
            }

            func testSharingHighlightMeetsThePanelEdges() {
                let bounds = CGRect(x: 0, y: 0, width: 512, height: 40)
                for first in [true, false] {
                    for last in [true, false] {
                        let row = DashboardRowStyle.Placement.grouped(first: first, last: last)
                        let path = row.shape.path(in: bounds)
                        XCTAssertEqual(path.boundingRect, bounds)
                        for x: CGFloat in [1, 511] {
                            XCTAssertTrue(path.contains(CGPoint(x: x, y: 20)))
                            XCTAssertEqual(path.contains(CGPoint(x: x, y: 1)), !first)
                            XCTAssertEqual(path.contains(CGPoint(x: x, y: 39)), !last)
                        }
                    }
                }
            }

            func testSharingDashboardLayout() async throws {
                XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
                var viewer = ViewerSettings()
                viewer.name = "Living room iPhone"
                viewer.control = true
                viewer.sound = true
                let noop = { @MainActor in XCTFail("Rendering must not act on a session") }
                func session(desktop: Bool = true, away: Bool = false) -> MacSession {
                    MacSession(
                        desktop: desktop, control: desktop, sound: desktop, voice: false, startingVoice: false,
                        preferences: viewer, metrics: LinkMetrics(), fingerprint: "layout", remembered: true,
                        local: false, frames: 42, chooseDisplay: noop, changeControl: noop, changeVoice: noop,
                        changeSound: noop, remember: noop, stop: noop, quality: .uhd, screenTitle: "Studio Display",
                        viewerAway: away, standby: true, automatic: true, shareText: noop)
                }
                try await recordLayout(session(), name: "Sharing", width: 1276, height: 788)
                try await recordLayout(session(), name: "SharingStore", width: 1280, height: 800)
                viewer.name = "A very long name for the iPhone in the living room"
                try await recordLayout(session(away: true), name: "Sharing-Paused", width: 900, height: 590)
                try await recordLayout(session(desktop: false), name: "Sharing-Choose", width: 560, height: 400)
                try await recordLayout(
                    session().environment(\.layoutDirection, .rightToLeft),
                    name: "Sharing-RTL", width: 740, height: 688)
            }

            func testHealthSectionsAtCompactWidth() async throws {
                XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
                for pane in ServerHealth.Pane.allCases {
                    let health = ServerHealth(pane: pane, embedded: true)
                    try await recordLayout(
                        health.padding(20), name: "Health-" + pane.rawValue, width: 418, height: 548)
                }
                try await recordLayout(
                    ServerHealth(
                        dashboard: HealthNavigation(.tasks),
                        checks: HomeChecksPanel(devices: [], permissions: {}, page: .constant(.list))
                    )
                    .padding(24), name: "Checks-Dashboard", width: 610, height: 552)
            }

            func testAppPickerSavesOnceAndReopens() async throws {
                XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
                let suite = "horizon.checks.test." + UUID().uuidString
                let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                defer { defaults.removePersistentDomain(forName: suite) }
                let list = Watchlist(defaults: defaults)
                let apps: [AddHomeCheck.AppChoice] = [
                    .init(id: "org.example.Recorder", name: "Recorder", icon: nil),
                    .init(id: "org.example.Player", name: "Media Player", icon: nil),
                ]
                var choice = AddHomeCheck.Choice()
                XCTAssertNil(choice.save(nil, to: list))
                choice.select(apps[0].name, .app(apps[0].id))
                choice.filterChanged("player")
                XCTAssertNil(choice.item, "Searching must not save a hidden selection")
                choice.select(apps[1].name, .app(apps[1].id))
                choice.filterChanged("player")
                let editor = AddHomeCheck(
                    appOnly: true, checks: list, choice: choice, openApps: { apps },
                    cancel: {}, added: { _ in })
                let content = editor.padding(24).frame(width: 494).horizonTheme()
                try await recordLayout(content, name: "AddAppCheck", width: 494, height: 486)
                XCTAssertEqual(choice.save(choice.item, to: list), "Media Player")
                XCTAssertNil(choice.save(choice.item, to: list))
                XCTAssertNotNil(choice.problem)
                let restored = Watchlist(defaults: defaults)
                XCTAssertEqual(restored.items.map(\.name), ["Media Player"])
                XCTAssertEqual(restored.items.map(\.id), list.items.map(\.id))
                XCTAssertFalse(restored.share)
                XCTAssertFalse(restored.notify)
            }

            private func recordLayout<V: View>(_ view: V, name: String, width: CGFloat, height: CGFloat)
                async throws
            {
                let controller = NSHostingController(rootView: view.horizonTheme())
                let host = controller.view
                let frame = NSRect(x: 0, y: 0, width: width, height: height)
                let panel = NSPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
                panel.isReleasedWhenClosed = false
                host.frame = frame
                panel.contentView = host
                defer {
                    panel.contentView = nil
                    panel.close()
                }
                for mode in [NSAppearance.Name.aqua, .darkAqua] {
                    panel.appearance = NSAppearance(named: mode)
                    try await Task.sleep(for: .milliseconds(850))
                    host.layoutSubtreeIfNeeded()
                    // Ask adaptive controls for their size under the actual window proposal.
                    // The unconstrained ideal width of a segmented control can exceed its minimum.
                    let size = controller.sizeThatFits(in: frame.size)
                    XCTAssertLessThanOrEqual(size.width, width + 1, name)
                    XCTAssertLessThanOrEqual(size.height, height + 1, name)
                    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    let result = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
                    result.name = name + "-" + mode.rawValue + ".png"
                    result.lifetime = .keepAlways
                    add(result)
                }
            }
        #endif

        private func waitForRenewalFlag(_ expected: Bool) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            while ContinuousClock.now < deadline {
                if MacSubscription.shared.access?.renewing == expected { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTFail("No verified renewal update while the app was idle.")
        }

        // A broken test clock and an undelivered entitlement require different
        // fixes. Keep diagnostics limited to local counts and relative times.
        private func describeSimulation(_ session: SKTestSession, first: StoreKit.Transaction) async -> String {
            let changes = session.allTransactions()
            let remaining = Int(first.expirationDate?.timeIntervalSinceNow ?? 0)
            var active = 0
            for await result in Transaction.currentEntitlements {
                if case .verified(let sale) = result, sale.environment == .xcode { active += 1 }
            }
            let state = await first.subscriptionStatus?.state
            return "Test sales \(changes.count), issues \(changes.filter(\.hasPurchaseIssue).count), verified entitlements \(active), seconds to first expiry \(remaining), status \(String(describing: state))."
        }

        func testBillingGraceRecovery() async throws {
            XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "MacPlans", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: url)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.clearTransactions()
            session.timeRate = .oneRenewalEveryTenSeconds
            session.shouldEnterBillingRetryOnRenewal = true
            session.billingGracePeriodIsEnabled = true
            let plan = MacSubscription.shared
            var active: [Bool] = []
            plan.start { active.append($0) }
            defer {
                plan.stop()
                session.clearTransactions()
                session.resetToDefaultState()
            }
            try await expectPlan(false)
            let first = try await session.buyProduct(identifier: MacSubscription.ids[0])
            try await expectPlan(true)
            try await waitForDelivery(first.id)
            let deadline = ContinuousClock.now.advanced(by: .seconds(22))
            while plan.access?.grace != true, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(80))
            }
            guard plan.access?.grace == true else {
                let details = await describeSimulation(session, first: first)
                return XCTFail("Expected verified billing grace. \(details)")
            }
            XCTAssertTrue(plan.available)
            let issue = try XCTUnwrap(session.allTransactions().first(where: \.hasPurchaseIssue))
            try session.resolveIssueForTransaction(identifier: issue.identifier)
            session.shouldEnterBillingRetryOnRenewal = false
            let end = ContinuousClock.now.advanced(by: .seconds(6))
            while plan.access?.grace != false, ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(100))
            }
            let current = try XCTUnwrap(plan.access)
            XCTAssertFalse(current.grace)
            XCTAssertNotEqual(current.transactionID, first.id)
            try await waitForDelivery(current.transactionID)
            XCTAssertEqual(active, [false, true])
        }

        func testRenewalWaitIsBoundedByTheOriginalDeadline() {
            let end = Date(timeIntervalSince1970: 1_800_000_000)
            func period(_ renewing: Bool?, grace: Bool = false) -> MacSubscription.Access {
                MacSubscription.Access(transactionID: 1, product: MacSubscription.ids[0],
                                       until: end, grace: grace, renewing: renewing)
            }
            // During Apple's observed 11-second lapse the session stays
            // mounted, but renewal alone never authorizes new connections.
            XCTAssertTrue(period(true).keepsDashboard(at: end.addingTimeInterval(-1)))
            XCTAssertTrue(period(true).keepsDashboard(at: end))
            XCTAssertTrue(period(true).keepsDashboard(at: end.addingTimeInterval(11)))
            XCTAssertFalse(period(true).keepsDashboard(at: end.addingTimeInterval(15)))
            XCTAssertFalse(period(true).keepsDashboard(at: end.addingTimeInterval(3600)))
            XCTAssertFalse(period(false).keepsDashboard(at: end))
            XCTAssertFalse(period(nil).keepsDashboard(at: end))
            XCTAssertFalse(period(true, grace: true).keepsDashboard(at: end))
            XCTAssertEqual(period(true).remainingChecks(at: end.addingTimeInterval(15)), [5, 15, 30, 45])
            XCTAssertEqual(period(true).remainingChecks(at: end.addingTimeInterval(35)), [10, 25])
            XCTAssertTrue(period(true).remainingChecks(at: end.addingTimeInterval(60)).isEmpty)
            XCTAssertTrue(period(false).remainingChecks(at: end).isEmpty)
            XCTAssertTrue(period(nil).remainingChecks(at: end).isEmpty)
            XCTAssertTrue(period(true, grace: true).remainingChecks(at: end).isEmpty)
            XCTAssertEqual(period(true).renewalWait(at: end.addingTimeInterval(-1)), 0)
            XCTAssertEqual(period(true).renewalWait(at: end), 15)
            XCTAssertEqual(period(true).renewalWait(at: end.addingTimeInterval(6)), 9)
            XCTAssertEqual(period(true).renewalWait(at: end.addingTimeInterval(15)), 0)
            XCTAssertEqual(period(true).renewalWait(at: end.addingTimeInterval(3600)), 0)
            XCTAssertEqual(period(nil).renewalWait(at: end), 0)
            XCTAssertEqual(period(false).renewalWait(at: end), 0)
            XCTAssertEqual(period(true, grace: true).renewalWait(at: end), 0)
        }

        func testAutomaticRenewalWhileIdle() async throws {
            XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "MacPlans", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: url)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.clearTransactions()
            session.timeRate = .oneRenewalEveryTenSeconds
            let plan = MacSubscription.shared
            var active = [Bool]()
            var changes = [Date]()
            plan.start {
                changes.append(Date())
                active.append($0)
            }
            defer {
                plan.stop()
                session.clearTransactions()
                session.resetToDefaultState()
            }
            try await expectPlan(false)
            let first = try await session.buyProduct(identifier: MacSubscription.ids[0])
            try await expectPlan(true)
            try await waitForDelivery(first.id)
            let deadline = ContinuousClock.now.advanced(by: .seconds(48))
            var periods: Set<UInt64> = [first.id]
            // Cross two successive accelerated renewals without returning
            // to the foreground, restoring, or initiating another checkout.
            while ContinuousClock.now < deadline {
                guard let current = plan.access, plan.showsDashboard else {
                    return XCTFail("A renewal removed the desktop or presented the purchase screen.")
                }
                XCTAssertFalse(plan.canSubscribe)
                if current.until <= Date(), plan.access?.transactionID == current.transactionID {
                    XCTAssertFalse(plan.available, "New connections must wait for verified renewal.")
                    XCTAssertFalse(plan.beginCheckout())
                }
                if periods.insert(current.transactionID).inserted {
                    try await waitForDelivery(current.transactionID)
                    XCTAssertTrue(plan.available)
                    let offsets = changes.map { $0.timeIntervalSince(first.expirationDate ?? first.purchaseDate) }
                    XCTAssertEqual(active, [false, true], "Host changes in seconds relative to expiry: \(offsets)")
                    if periods.count >= 3 { return }
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            let details = await describeSimulation(session, first: first)
            XCTFail("Expected two renewals while idle. \(details)")
        }

        func testRefundBetweenLaunchSnapshotsDoesNotOpenHost() async throws {
            let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "MacPlans", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: catalog)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.timeRate = .realTime
            session.clearTransactions()
            let plan = MacSubscription.shared
            defer {
                plan.stop()
                session.clearTransactions()
                session.resetToDefaultState()
            }
            let sale = try await session.buyProduct(identifier: "horizon.mac.monthly")
            XCTAssertEqual(sale.environment, .xcode)
            try await waitForUndeliveredPurchase(sale.id)
            var admissions = [Bool]()
            plan.start { admissions.append($0) }
            let end = ContinuousClock.now.advanced(by: .seconds(5))
            while !plan.checkingLaunchPeriod && ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(25))
            }
            XCTAssertTrue(plan.checkingLaunchPeriod)
            XCTAssertFalse(plan.available)
            try session.refundTransaction(identifier: UInt(sale.id))
            try await expectPlan(false)
            try await waitForDelivery(sale.id, refund: true)
            XCTAssertFalse(admissions.contains(true))
            XCTAssertFalse(plan.available)
        }

        func testMonthlyRefundWhileClosedCannotRestoreOrRestartHosting() async throws {
            try await refundWhileClosed("horizon.mac.monthly")
        }

        func testAnnualRefundWhileClosedCannotRestoreOrRestartHosting() async throws {
            try await refundWhileClosed("horizon.mac.annual")
        }

        private func refundWhileClosed(_ product: String) async throws {
            XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
            let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "MacPlans", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: catalog)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.timeRate = .realTime
            session.clearTransactions()
            let plan = MacSubscription.shared
            defer {
                plan.stop()
                session.clearTransactions()
                session.resetToDefaultState()
            }
            plan.start { _ in }
            try await expectPlan(false)
            let sale = try await session.buyProduct(identifier: product)
            XCTAssertEqual(sale.environment, .xcode)
            XCTAssertEqual(sale.productID, product)
            try await expectPlan(true)
            try await waitForDelivery(sale.id)
            try session.disableAutoRenewForTransaction(identifier: UInt(sale.id))
            try await waitForRenewalFlag(false)
            plan.stop()
            plan.start { _ in }
            try await expectRestoredAtLaunch(sale.id)
            XCTAssertEqual(plan.access?.renewing, false)
            let signedPeriod = await Transaction.latest(for: sale.productID)
            let previous = try XCTUnwrap(signedPeriod)
            XCTAssertEqual(try previous.payloadValue.id, sale.id)
            XCTAssertNil(try previous.payloadValue.revocationDate)
            plan.stop()
            try session.refundTransaction(identifier: UInt(sale.id))
            var admissions = [Bool]()
            plan.start { admissions.append($0) }
            try await expectPlan(false)
            try await waitForDelivery(sale.id, refund: true)
            // A delayed duplicate from the original purchase must not restore
            // access or start another transaction confirmation timer.
            await plan.consume(previous)
            XCTAssertFalse(plan.confirmingPurchase)
            XCTAssertNil(plan.access)
            await plan.restore()
            try await expectPlan(false)
            XCTAssertNil(plan.access)
            XCTAssertFalse(admissions.contains(true), "Refunded access briefly reopened the host.")
        }

        func testLocalPlans() async throws {
            XCTAssertTrue(CommandLine.arguments.contains("--store-test"))
            let catalog = try XCTUnwrap(
                Bundle(for: Self.self).url(forResource: "MacPlans", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: catalog)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.timeRate = .realTime
            session.clearTransactions()
            var changes: [Bool] = []
            MacSubscription.shared.start { changes.append($0) }
            defer {
                MacSubscription.shared.stop()
                session.clearTransactions()
                session.resetToDefaultState()
            }

            var products: [Product] = []
            for _ in 0..<5 {
                products = try await Product.products(for: MacSubscription.ids)
                if products.count == 2 { break }
                try await Task.sleep(for: .milliseconds(350))
            }
            XCTAssertEqual(Set(products.map(\.id)), Set(MacSubscription.ids))
            XCTAssertEqual(Set(products.compactMap(\.subscription?.subscriptionGroupID)).count, 1)
            try await expectPlan(false)
            let monthly = try XCTUnwrap(products.first { $0.id == "horizon.mac.monthly" })
            let annual = try XCTUnwrap(products.first { $0.id == "horizon.mac.annual" })
            XCTAssertEqual(monthly.price, Decimal(499) / 100)
            XCTAssertEqual(annual.price, Decimal(4999) / 100)
            XCTAssertEqual(monthly.subscription?.subscriptionPeriod.value, 1)
            XCTAssertEqual(monthly.subscription?.subscriptionPeriod.unit, .month)
            XCTAssertEqual(annual.subscription?.subscriptionPeriod.value, 1)
            XCTAssertEqual(annual.subscription?.subscriptionPeriod.unit, .year)

            for product in products {
                let offer = try XCTUnwrap(product.subscription?.introductoryOffer)
                XCTAssertEqual(offer.paymentMode, .freeTrial)
                XCTAssertEqual(offer.period.unit, .week)
                XCTAssertEqual(offer.period.value, 2)
            }
            let periods = try XCTUnwrap(MacSubscription.offer([annual, monthly]))
            XCTAssertEqual(periods.map(\.id), MacSubscription.ids)
            XCTAssertNil(MacSubscription.offer([annual]))
            XCTAssertNil(MacSubscription.offer([monthly, monthly]))
            XCTAssertNil(MacSubscription.offer([monthly, annual, monthly]))
            XCTAssertTrue(MacSubscription.sameTerms(monthly, trial: true, current: monthly, eligible: true))
            XCTAssertFalse(MacSubscription.sameTerms(monthly, trial: true, current: monthly, eligible: false))
            XCTAssertFalse(MacSubscription.sameTerms(annual, trial: false, current: monthly, eligible: false))
            let eligible = await MacSubscription.trialEligible(periods)
            XCTAssertTrue(eligible)
            #if os(macOS)
                try await recordLayout(
                    LocalStoreDashboard(plans: .constant(false)), name: "MacWelcome", width: 832, height: 580)
                // Capture the full store layout separately from the compact fit check.
                // The simulation host never loads the user's saved devices.
                try await recordLayout(
                    LocalStoreDashboard(plans: .constant(false)), name: "MacOverview", width: 1280, height: 800)
                try await recordLayout(
                    MacPlans(products: periods, trial: eligible), name: "MacPlans", width: 512, height: 616)
                // Keep the real sheet at its intended size inside the Mac review
                // frame. A plain surround keeps personal desktop data out of the image.
                for (product, label) in [(monthly, "Monthly"), (annual, "Annual")] {
                    try await recordLayout(
                        MacPlans(testSelection: product, products: periods, trial: eligible)
                            .frame(width: 512, height: 584)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(HorizonStyle.rule))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(HorizonStyle.panel),
                        name: "Subscription" + label, width: 1280, height: 800)
                }
            #endif
            let first = try await session.buyProduct(identifier: monthly.id)
            XCTAssertEqual(first.environment, .xcode)
            try await expectPlan(true)
            let plan = MacSubscription.shared
            XCTAssertEqual(plan.access?.product, monthly.id)
            try await waitForDelivery(first.id)
            // Turning off auto-renew must not terminate an already paid session.
            try session.disableAutoRenewForTransaction(identifier: UInt(first.id))
            try await waitForRenewalFlag(false)
            XCTAssertEqual(plan.access?.transactionID, first.id)
            XCTAssertTrue(plan.available)
            try session.enableAutoRenewForTransaction(identifier: UInt(first.id))
            try await waitForRenewalFlag(true)
            await plan.restore()
            XCTAssertNil(plan.notice)
            try await expectPlan(true)
            let originalDeadline = try XCTUnwrap(plan.access?.until)
            try session.expireSubscription(productIdentifier: monthly.id)
            // The local Mac StoreKit service can cache the pre-expiry trial
            // after expireSubscription. Independently enforce the verified
            // deadline, then explicitly resync the simulated store to test restore.
            let deadline = originalDeadline
            plan.expireIfNeeded(at: deadline.addingTimeInterval(-1))
            XCTAssertTrue(plan.available)
            plan.expireIfNeeded(at: deadline)
            XCTAssertFalse(plan.available)
            XCTAssertFalse(plan.showsDashboard)
            XCTAssertTrue(plan.checkingRenewal)
            XCTAssertFalse(plan.beginCheckout(), "A delayed renewal must not offer a duplicate checkout.")
            XCTAssertEqual(changes.last, false)
            try await AppStore.sync()
            try await expectPlan(false)

            // Simulate a sale completing while the process is gone. A cold
            // start must deliver the new access and finish the transaction.
            plan.stop()
            XCTAssertFalse(plan.checkingRenewal)
            let second = try await session.buyProduct(identifier: annual.id)
            XCTAssertEqual(second.environment, .xcode)
            try await waitForUndeliveredPurchase(second.id)
            XCTAssertFalse(plan.available)
            plan.start { changes.append($0) }
            try await expectRestoredAtLaunch(second.id)
            if plan.access?.transactionID != second.id { print(await describeSimulation(session, first: second)) }
            XCTAssertEqual(plan.access?.product, annual.id)
            try await waitForDelivery(second.id)
            try session.refundTransaction(identifier: UInt(second.id))
            try await expectPlan(false)
            try await waitForDelivery(second.id, refund: true)
            XCTAssertEqual(changes, [false, true, false, true, false])
            await plan.purchaseFinished(.success(.pending))
            XCTAssertNotNil(plan.notice)
            XCTAssertFalse(plan.available)
            await plan.purchaseFinished(.success(.userCancelled))
            XCTAssertNil(plan.notice)
            XCTAssertFalse(plan.available)
            #if os(macOS)
                HomeServer.shared.start()
                XCTAssertFalse(HomeServer.shared.running)
            #endif
        }
    }
#endif
