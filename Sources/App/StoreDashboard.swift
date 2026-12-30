#if os(macOS) && HORIZON_APP_STORE
    import SwiftUI
    import StoreKit
    import HorizonKit

    @MainActor enum StoreActions {
        static var development: Bool {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Horizon Development"
        }

        static func periodLabel(_ active: MacSubscription.Access) -> String {
            let date = active.until.formatted(date: .abbreviated, time: .shortened)
            if active.grace { return "Billing grace ends \(date)" }
            if active.testPurchase && development {
                let when = active.until.formatted(date: .abbreviated, time: .standard)
                switch active.renewing {
                case true: return "Test renewal expected \(when)"
                case false: return "Test ends \(when) · Auto-renewal off"
                case nil: return "Test access through \(when)"
                }
            }
            return active.renewing == false ? "Subscription ends \(date)" : "Access through \(date)"
        }

        static func showUpdates() {
            let info = Bundle.main.infoDictionary ?? [:]
            let version = info["CFBundleShortVersionString"] as? String ?? "—"
            let build = info["CFBundleVersion"] as? String ?? "—"
            let sheet = NSAlert()
            sheet.messageText = "Horizon \(version) (\(build))"
            sheet.informativeText = """
                Open Updates in the App Store to check for a newer version. To install new versions automatically, choose App Store → Settings → Automatic Updates.

                If you’re away from this Mac, wait until you’re back before updating. Quitting Horizon interrupts remote sessions.
                """
            sheet.addButton(withTitle: "Open App Store")
            sheet.addButton(withTitle: "Done").keyEquivalent = "\u{1b}"
            Task {
                let choice: NSApplication.ModalResponse
                if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                    choice = await sheet.beginSheetModal(for: window)
                } else {
                    choice = sheet.runModal()
                }
                guard choice == .alertFirstButtonReturn else { return }
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.AppStore"),
                    (try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil { return }
                let error = NSAlert()
                error.messageText = "Couldn’t open the App Store"
                error.informativeText = "Open the App Store from Applications, then choose Updates."
                error.runModal()
            }
        }

        static func manage() {
            guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    NSWorkspace.shared.open(url)
                }
                return
            }
            Task {
                do {
                    if #available(macOS 27.3, *) {
                        try await AppStore.showManageSubscriptions(from: window)
                    } else if let link = URL(string: "https://apps.apple.com/account/subscriptions") {
                        try await NSWorkspace.shared.open(link, configuration: .init())
                    }
                } catch StoreKitError.userCancelled {
                    return
                } catch {
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t open subscriptions"
                    alert.informativeText =
                        "Open the App Store and choose Account Settings to manage your subscription."
                    _ = await alert.beginSheetModal(for: window)
                }
                await MacSubscription.shared.refresh()
            }
        }
    }

    /// Local readings and removing a paired device never require a purchase.
    struct StoreDashboard: View {
        private let plan = MacSubscription.shared
        @State private var plans = false
        @AppStorage("allowEncryptedFallback") private var fallback = true
        @Environment(\.scenePhase) private var phase

        var body: some View {
            Group {
                #if DEBUG
                    if CommandLine.arguments.contains("--store-test") {
                        Color.clear
                    } else {
                        dashboard
                    }
                #else
                    dashboard
                #endif
            }
            .onChange(of: fallback) { StoreRegistration.shared.preferencesChanged() }
            .onChange(of: phase) { _, value in
                if value == .active && plan.checked { Task { await plan.refresh() } }
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) {
                _ in
                Task { await plan.refresh() }
            }
            .onChange(of: plan.showsDashboard) { _, enabled in
                if enabled {
                    plans = false
                }
            }
            .sheet(isPresented: $plans) { MacPlans() }
        }

        @ViewBuilder private var dashboard: some View {
            if plan.showsDashboard {
                Home()
            } else if !plan.checked {
                ProgressView("Checking your subscription…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LocalStoreDashboard(plans: $plans)
            }
        }
    }

    /// Keep account messages inside the dashboard detail column. A window-wide
    /// safe-area inset can run underneath the sidebar and its toolbar.
    struct HostingNotices: View {
        let plan = MacSubscription.shared
        let registration = StoreRegistration.shared

        var body: some View {
            if let active = plan.access, active.grace {
                HostingNotice(
                    message: "Update billing before \(active.until.formatted(date: .abbreviated, time: .shortened)) to keep hosting.",
                    icon: "creditcard"
                ) {
                    Button("Manage Subscription…") { StoreActions.manage() }
                }
            }
            if let issue = registration.issue {
                HostingNotice(message: issue, icon: "exclamationmark.triangle") {
                    if !registration.throttled {
                        Button(registration.checking ? "Checking…" : "Check Again") { registration.retry() }
                            .disabled(registration.checking)
                    }
                }
            }
        }
    }

    struct HostingNotice<Action: View>: View {
        let message: String
        let icon: String
        @ViewBuilder let action: () -> Action

        var body: some View {
            VStack(spacing: 0) {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: icon).foregroundStyle(HorizonStyle.warning).accessibilityHidden(true)
                    Text(message).foregroundStyle(HorizonStyle.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    action().fixedSize()
                }
                .font(.callout).padding(.horizontal, 24).padding(.vertical, 12)
            }
            .background(HorizonStyle.panel)
        }
    }

    /// Local mode uses the same navigation and readings as the active host.
    /// Only the subscription bar can present plans. Never load device keys
    /// or start network discovery just to draw the local dashboard.
    struct LocalStoreDashboard: View {
        @Binding var plans: Bool
        @State private var panel: HomePanel?
        @State private var selection = ServerSection.overview.rawValue
        private let plan = MacSubscription.shared

        var body: some View {
            VStack(spacing: 0) {
                ServerDashboard(
                    devices: [], available: [], local: false, issue: nil, hosting: nil,
                    present: { panel = $0 }, showDiagnostics: .constant(false), selection: $selection
                ) { EmptyView() }
                SubscriptionBar(plan: plan, review: { plans = true })
            }
            .frame(minWidth: 560, minHeight: 400)
            .background(HorizonStyle.canvas)
            .sheet(item: $panel) { page in
                HomePanelSheet(devices: [], local: !Nearby.pairingAddresses.isEmpty, topic: page)
            }
        }
    }

    struct SubscriptionBar: View {
        let plan: MacSubscription
        let review: () -> Void

        private var title: String {
            if plan.checkingRenewal { return "Checking renewal…" }
            if plan.confirmingPurchase || plan.checkingOut { return "Confirming your purchase…" }
            if plan.restoreInFlight { return "Restoring purchases…" }
            if plan.expiredTestPeriod != nil && StoreActions.development { return "Test subscription ended" }
            return "Connect to this Mac"
        }

        private var detail: String {
            if plan.checkingRenewal { return "Hosting will resume when Apple confirms your renewal." }
            if let notice = plan.notice { return notice }
            if plan.confirmingPurchase || plan.checkingOut || plan.restoreInFlight {
                return "Waiting for Apple to confirm access."
            }
            if let end = plan.expiredTestPeriod, StoreActions.development {
                return "Your test period ended \(end.formatted(date: .abbreviated, time: .standard)). Try Restore Purchases first."
            }
            return "Subscribe or restore to unlock Devices. Then choose Show Code to pair your phone."
        }

        var body: some View {
            HStack(spacing: 16) {
                message
                Spacer(minLength: 0)
                actions
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HorizonStyle.panel)
            .overlay(alignment: .top) { Rectangle().fill(HorizonStyle.rule).frame(height: 1) }
        }

        private var message: some View {
            HStack(spacing: 12) {
                if plan.checkingRenewal || plan.restoring || plan.confirmingPurchase || plan.checkingOut {
                    ProgressView().controlSize(.small).frame(width: 28)
                } else {
                    Image(systemName: "laptopcomputer.and.iphone")
                        .font(.system(size: 20, weight: .medium)).frame(width: 28)
                        .foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(HorizonStyle.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.accessibilityElement(children: .combine)
        }

        @ViewBuilder private var actions: some View {
            if !plan.checkingRenewal && !plan.confirmingPurchase && !plan.checkingOut {
                HStack(spacing: 16) {
                    Button(plan.restoreTitle) {
                        Task { await plan.restore() }
                    }.horizonLink().disabled(plan.restoreDisabled)
                        .help(StoreActions.development
                            ? "Use the test account that subscribed. Your personal Apple Account can stay signed in."
                            : "Use the Apple Account you subscribed with.")
                        .accessibilityIdentifier("subscription.restore")
                    Button("Subscribe…", action: review)
                        .buttonStyle(HorizonAction()).frame(width: 126)
                        .disabled(!plan.canSubscribe)
                        .accessibilityHint("Review plans and prices before confirming with Apple.")
                        .accessibilityIdentifier("subscription.plans")
                }.fixedSize()
            }
        }
    }

    /// Keep revocation available even if hosting is paused or has expired.
    struct StoreSavedDevices: View {
        @State private var devices: [TrustedDevice] = []
        @State private var removing: TrustedDevice?
        @State private var deviceIssue = false

        var body: some View {
            Section {
                if deviceIssue {
                    Text("Couldn’t update saved devices. Unlock Keychain and try again.")
                        .foregroundStyle(HorizonStyle.warning)
                    Button("Try Again") { loadDevices() }
                } else if devices.isEmpty {
                    Text("No saved devices").foregroundStyle(HorizonStyle.secondaryText)
                } else {
                    ForEach(devices) { device in
                        HStack {
                            Label(device.title, systemImage: device.symbol).privacySensitive()
                            Spacer()
                            Button("Forget…", role: .destructive) { removing = device }
                                .accessibilityLabel("Forget \(device.title)")
                        }
                    }
                }
            } footer: {
                Text("Saved devices can reconnect when hosting resumes. Forget a device to require a new pairing.")
            }
            .onAppear { loadDevices() }
            .confirmationDialog(
                "Forget \(removing?.title ?? "device")?",
                isPresented: Binding(
                    get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
            ) { device in
                Button("Forget Device", role: .destructive) {
                    do {
                        try device.forget()
                        loadDevices()
                    } catch { deviceIssue = true }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Connecting again will require a new pairing.")
            }
        }

        private func loadDevices() {
            #if DEBUG
                if CommandLine.arguments.contains("--store-test") { return }
            #endif
            do {
                let viewers = try PairSecret.devices(host: true)
                let computers = try PairSecret.devices(host: false)
                let owner = viewers.isEmpty ? nil : try DeviceIdentity.local().fingerprint
                devices =
                    viewers.map { TrustedDevice(peer: $0.0, key: $0.1, settings: $0.1.settings(for: owner ?? "")) }
                    + computers.map { TrustedDevice(peer: $0.0, key: $0.1, settings: nil) }
                deviceIssue = false
            } catch {
                deviceIssue = true
                devices = []
            }
        }
    }

    struct MacPlans: View {
        @Environment(\.dismiss) private var dismiss
        @Environment(\.purchase) private var purchase
        private let plan = MacSubscription.shared
        @State private var load = UUID()
        @State private var failed = false
        @State private var selected = MacSubscription.ids[0]
        @State private var verification: UUID?
        @State private var reviewMessage: String?
        @State private var canControl = MacControlAccess.current == .ready
        private var purchasing: Bool { verification != nil || plan.checkingOut }
        @State private var privacy = false
        @State private var checkedAt = ContinuousClock.now
        @State var products: [Product] = []
        @State var trial = false

        private func fetch(_ ticket: UUID) async {
            let result = (try? await Product.products(for: MacSubscription.ids)) ?? []
            let periods = MacSubscription.offer(result)
            let eligible = await MacSubscription.trialEligible(periods ?? [])
            // A timed-out request cannot replace a later result.
            guard ticket == load, !Task.isCancelled, !failed else { return }
            guard let periods else {
                failed = true
                return
            }
            checkedAt = .now
            trial = eligible
            products = periods
        }

        private func retry() {
            reviewMessage = nil
            products = []
            failed = false
            load = UUID()
        }

        private func confirm(_ product: Product) {
            guard !purchasing, plan.canSubscribe, selected == product.id else { return }
            // Refresh stale prices first. Never resume a purchase on the user's behalf.
            guard ContinuousClock.now - checkedAt < .seconds(300) else {
                retry()
                return
            }
            let ticket = UUID()
            verification = ticket
            let advertisedControl = canControl
            reviewMessage = nil
            Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                guard verification == ticket else { return }
                verification = nil
                products = []
                failed = true
            }
            Task {
                let loaded = (try? await Product.products(for: MacSubscription.ids)) ?? []
                let periods = MacSubscription.offer(loaded)
                let eligible = await MacSubscription.trialEligible(periods ?? [])
                // The previous period may have renewed while this sheet was open.
                // Read current signed access without initiating another sign-in.
                await plan.refresh()
                guard verification == ticket else { return }
                verification = nil
                guard let periods, let current = periods.first(where: { $0.id == selected }) else {
                    products = []
                    failed = true
                    return
                }
                checkedAt = .now
                // The Mac can lose input permission while the user is looking
                // at plans or while StoreKit is refreshing the two products.
                let currentControl = MacControlAccess.current == .ready
                canControl = currentControl
                guard MacSubscription.sameTerms(product, trial: trial, current: current, eligible: eligible) else {
                    products = periods
                    trial = eligible
                    reviewMessage = "The offer changed. Review the new terms before confirming."
                    return
                }
                guard !advertisedControl || currentControl else {
                    reviewMessage = "Keyboard and mouse access changed. You can only view this Mac until you grant access."
                    return
                }
                guard plan.beginCheckout() else { return }
                defer { plan.endCheckout() }
                do {
                    let result = try await purchase(current)
                    await plan.purchaseFinished(.success(result))
                } catch StoreKitError.userCancelled {
                    await plan.purchaseFinished(.success(.userCancelled))
                } catch { await plan.purchaseFinished(.failure(error)) }
            }
        }

        var body: some View {
            VStack(spacing: 0) {
                Group {
                    if let product = products.first(where: { $0.id == selected }) {
                        choices(product)
                    } else if failed {
                        ContentUnavailableView {
                            Label("Plans unavailable", systemImage: "cart")
                        } description: {
                            Text(
                                "Check your App Store connection. You can still view this Mac’s health or restore a previous purchase."
                            )
                        } actions: {
                            Button("Try Again", action: retry).buttonStyle(.borderedProminent)
                        }
                    } else {
                        ProgressView("Checking the App Store…")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: load) { if products.isEmpty { await fetch(load) } }
                .task(id: load) {
                    let ticket = load
                    guard products.isEmpty else { return }
                    do { try await Task.sleep(for: .seconds(12)) } catch { return }
                    if load == ticket && products.isEmpty { failed = true }
                }
                if let notice = plan.notice {
                    Text(notice).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24).padding(.bottom)
                }
                HStack(spacing: 20) {
                    Button("Privacy Policy") { privacy = true }.horizonLink()
                    Link("Terms of Use", destination:
                        URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 12)
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        purchaseActions.fixedSize()
                        Spacer()
                        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 12) { purchaseActions }
                        Spacer()
                        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }.padding(16).disabled(purchasing)
            }.frame(minWidth: 480, idealWidth: 512, minHeight: 552, idealHeight: 584)
                .background(HorizonStyle.canvas)
                .interactiveDismissDisabled(purchasing)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    canControl = MacControlAccess.current == .ready
                }
                .onDisappear { verification = nil }
                .sheet(isPresented: $privacy) {
                    VStack {
                        PrivacyPolicy()
                        Button("Done") { privacy = false }.keyboardShortcut(.cancelAction).padding(.bottom)
                    }.frame(width: 480, height: 512)
                }
        }

        @ViewBuilder private var purchaseActions: some View {
            Button(plan.restoreTitle) {
                Task { await plan.restore() }
            }.disabled(plan.restoreDisabled).horizonLink()
            Button("Manage Subscription…") { StoreActions.manage() }.horizonLink()
        }

        private func choices(_ product: Product) -> some View {
            let price =
                product.id == MacSubscription.ids[0]
                ? String(localized: "\(product.displayPrice) per month")
                : String(localized: "\(product.displayPrice) per year")
            return HorizonScroll {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        BrandMark(size: 52).accessibilityHidden(true)
                        Text("Horizon for Mac").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Check Mac health without sharing your screen.", systemImage: "waveform.path.ecg")
                        Label("Connect from the free iPhone app.", systemImage: "iphone")
                        Label("Use one subscription on your Macs with the same Apple Account.", systemImage: "desktopcomputer")
                        Label(canControl
                            ? "Control an unlocked desktop with device approval."
                            : "View only on this Mac. Subscribing won’t enable keyboard or mouse control.",
                            systemImage: canControl ? "keyboard" : "eye")
                            .fixedSize(horizontal: false, vertical: true)
                    }.labelStyle(.titleAndIcon)
                    Divider()
                    Picker("Billing period", selection: $selected) {
                        ForEach(products, id: \.id) { option in
                            if option.id == MacSubscription.ids[0] {
                                Text("Monthly · \(option.displayPrice)").tag(option.id)
                            } else {
                                Text("Yearly · \(option.displayPrice)").tag(option.id)
                            }
                        }
                    }.labelsHidden().pickerStyle(.segmented).disabled(purchasing)
                    VStack(alignment: .leading, spacing: 6) {
                        if trial {
                            Text("14 days free, then \(price)").font(.title2.bold())
                            Text(
                                "After your trial, Apple charges your Apple Account. Cancel at least 24 hours before the trial ends to avoid being charged."
                            )
                        } else {
                            Text(price).font(.title2.bold())
                            Text("Apple charges your Apple Account when you confirm.")
                        }
                        Text("Renews automatically until canceled. Manage your subscription in the App Store.")
                            .foregroundStyle(HorizonStyle.secondaryText)
                    }.fixedSize(horizontal: false, vertical: true)
                    if let reviewMessage {
                        Label(reviewMessage, systemImage: "info.circle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        confirm(product)
                    } label: {
                        Text(purchasing || plan.confirmingPurchase ? "Waiting for Apple…" : trial ? "Start Free Trial" : "Subscribe")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(purchasing || !plan.canSubscribe)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(28)
            }
        }
    }

    #if DEBUG
        extension MacPlans {
            // Allow the isolated UI tests to render either selection without initiating checkout.
            init(testSelection product: Product, products: [Product], trial: Bool) {
                self.init(products: products, trial: trial)
                _selected = State(initialValue: product.id)
            }
        }
    #endif
#endif
