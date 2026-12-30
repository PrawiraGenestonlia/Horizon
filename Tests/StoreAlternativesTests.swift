import Foundation
import Testing
@testable import HorizonKit

@Test func limitedHostRetainsBasicToolsOnlyWhileControlIsGranted() throws {
    var permissions = Permissions(control: UUID(), tools: true, healthQuery: true, windowActions: false)
    let decoded = try JSONDecoder().decode(Permissions.self, from: JSONEncoder().encode(permissions))
    #expect(!decoded.supportsWindowActions)
    #expect(decoded.supportsHealthQuery)
    permissions.windowActions = nil
    #expect(permissions.supportsWindowActions)
    permissions.control = nil
    #expect(!permissions.supportsWindowActions)
    #expect(!permissions.supportsHealthQuery)
    permissions.windowActions = true
    #expect(!permissions.supportsWindowActions)
}

@Test func phoneWindowUsesOnlyTheNegotiatedOrientation() {
    let tall = CGSize(width: 460, height: 820)
    #expect(StreamQuality.forWindow(size: tall, viewer: 1, fallback: .hd) == .workspace(1))
    for unsupported: Int? in [nil, -1, 999, 8] {
        #expect(StreamQuality.forWindow(size: tall, viewer: unsupported, fallback: .hd) == .hd)
    }
    for dimensions in [CGSize.zero, CGSize(width: 980, height: 510), CGSize(width: 90, height: CGFloat.infinity)] {
        #expect(StreamQuality.forWindow(size: dimensions, viewer: 1, fallback: .uhd) == .uhd)
    }
}

@Test func fittingAWindowRespectsLetterboxingAndNegativeDisplayOrigins() throws {
    let display = CGRect(x: -1600, y: -220, width: 1600, height: 1200)
    let window = CGRect(x: -1280, y: -20, width: 400, height: 800)
    let rect = try #require(DesktopCoordinates.window(window, on: display))
    #expect(rect == CGRect(x: 528, y: 180, width: 360, height: 720))
    let original = DesktopFraming(.fit)
    for phone in [CGSize(width: 320, height: 680), CGSize(width: 852, height: 393)] {
        let zoom = try #require(original.focused(on: rect, in: phone))
        let frame = zoom.viewport(in: phone).frame
        let projected = CGRect(x: frame.minX + rect.minX * frame.width / 1920,
            y: frame.minY + rect.minY * frame.height / 1080,
            width: rect.width * frame.width / 1920, height: rect.height * frame.height / 1080)
        #expect(CGRect(origin: .zero, size: phone).contains(projected))
        #expect(zoom.zoom(in: phone) > 1)
    }
    #expect(original.mode == .fit)
    #expect(original.focused(on: rect, in: .zero) == nil)
}

@Test func windowGeometryStaysWithinTheGrantedSurface() throws {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    #expect(DesktopCoordinates.window(screen.offsetBy(dx: 1200, dy: 0), on: screen) == nil)
    let clipped = try #require(DesktopCoordinates.window(screen.offsetBy(dx: -600, dy: 0), on: screen))
    #expect(clipped == CGRect(x: 0, y: 0, width: 1320, height: 1080))
    let reply = DeskPage(editable: false, focusedWindow: clipped)
    #expect(reply.valid)
    #expect(try JSONDecoder().decode(DeskPage.self, from: JSONEncoder().encode(reply)) == reply)
    #expect(DeskPage(editable: true).valid)
    for bad in [CGRect.zero, .infinite, screen.offsetBy(dx: 1, dy: 0), screen.offsetBy(dx: -1, dy: 0)] {
        #expect(!DeskPage(focusedWindow: bad).valid)
    }
}

#if os(macOS)
    import PowerSupport
    import IOKit.ps
    import CoreGraphics

    @Test func storeNeverSubstitutesAccessibilityForInputPermission() {
        for trusted in [true, false] {
            #expect(MacControlAccess(trusted: trusted, canPost: false, storeHost: true) == .events)
            #expect(MacControlAccess(trusted: trusted, canPost: true, storeHost: true) == .ready)
        }
        #expect(MacControlAccess(trusted: false, canPost: true) == .accessibility)
    }

    @Test func perAppConsentNeverUnlocksDesktopInputOrStartsAnotherPrompt() {
        typealias Check = MacControlAccess.DesktopPermission
        for requested in [false, true] {
            for any in [false, true] {
                for all in [nil, false, true] as [Bool?] {
                    let allowed = Check(access: .ready, requested: requested, allApps: all, anyApp: any)
                    #expect(allowed == .permitted)
                    #expect(!allowed.canReviewDesktop)
                    let blocked = Check(access: .events, requested: requested, allApps: all, anyApp: any)
                    #expect(blocked != .permitted)
                    #expect(blocked.canReviewDesktop == (requested && all == false))
                    if !requested || all == nil { #expect(blocked == .requestEvents) }
                    else if all == true { #expect(blocked == .eventsUnavailable) }
                    else { #expect(blocked == (any ? .limited : .noDesktopAccess)) }
                }
            }
        }
    }

    @Test func controlSetupUsesThePrivacyPaneForThisOS() {
        typealias Pane = MacControlAccess.SettingsPane
        #expect(Pane.pane(major: 26, minor: 7) == .accessibility)
        #expect(Pane.pane(major: 27, minor: 0) == .deviceControl)
        #expect(Pane.pane(major: 27, minor: 2) == .deviceControl)
        #expect(Pane.pane(major: 27, minor: 3) == .protection)
        #expect(Pane.pane(major: 28, minor: 0) == .protection)
        #expect(Pane.protection.rawValue == "System & App Protection Override")
    }

    @Test func modernControlSetupNeverRequestsAnAllAppsPrompt() {
        typealias Check = MacControlAccess.DesktopPermission
        for permission in [Check.noDesktopAccess, .limited, .requestEvents] {
            #expect(permission.setupAction(in: .protection) == .openSettings)
        }
        for pane in [MacControlAccess.SettingsPane.accessibility, .deviceControl, .protection] {
            #expect(Check.eventsUnavailable.setupAction(in: pane) == .locateForRelaunch)
            #expect(Check.permitted.setupAction(in: pane) == .none)
        }
        #expect(Check.requestEvents.setupAction(in: .accessibility) == .requestAccess)
        #expect(Check.requestEvents.setupAction(in: .deviceControl) == .requestAccess)
    }

    @Test @MainActor func relaunchClearsStaleInputWithoutGrantingThePhoneControl() {
        typealias Permission = MacControlAccess.DesktopPermission
        var phone = ViewerSettings().remembering(isNewPair: true, reuseDisplay: true)
        phone.display = UUID()
        let blocked = MacControlAccess(trusted: true, canPost: false, storeHost: true)
        let stale = Permission(access: blocked, requested: true, allApps: true, anyApp: true)
        #expect(stale == .eventsUnavailable)
        #expect(stale.setupAction(in: .protection) == .locateForRelaunch)
        #expect(!blocked.reviewedControl(requested: true, saved: false, desktop: true))
        let fresh = MacControlAccess(trusted: true, canPost: true, storeHost: true)
        #expect(fresh.desktopPermission(afterRequest: true) == .permitted)
        phone.control = fresh.reviewedControl(requested: phone.control, saved: false, desktop: true)
        #expect(!phone.normalized().control)
        #expect(!fresh.reviewedControl(requested: true, saved: false, desktop: false))
        phone.control = fresh.reviewedControl(requested: true, saved: false, desktop: true)
        #expect(phone.normalized().control)
        #expect(blocked.reviewedControl(requested: true, saved: phone.control, desktop: true))
        #expect(!blocked.reviewedControl(requested: false, saved: phone.control, desktop: true))
        #expect(blocked.desktopPermission(afterRequest: false) == .requestEvents)
        let consent = ControlConsent(display: phone.display, active: true, saved: true)
        #expect(!consent.shouldResume(display: phone.display, authorized: blocked == .ready, applied: true))
    }

    @Test func storeWindowFitNeverDisclosesAnotherAppsWindowOrAnotherDisplay() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let front = CGRect(x: 50, y: 60, width: 800, height: 700)
        func entry(_ rect: CGRect, _ owner: pid_t = 5, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: owner), kCGWindowLayer as String: NSNumber(value: layer),
             kCGWindowAlpha as String: NSNumber(value: alpha), kCGWindowBounds as String: rect.dictionaryRepresentation]
        }
        let other = [entry(screen, 1), entry(screen, layer: 2), entry(screen, alpha: 0)]
        #expect(DeskHost.visibleRegion(other, owner: 5, on: screen) == nil)
        #expect(DeskHost.visibleRegion(other + [entry(front), entry(screen)], owner: 5, on: screen) == front)
        let offscreen = entry(front.offsetBy(dx: 1920, dy: 0))
        #expect(DeskHost.visibleRegion([offscreen, entry(front)], owner: 5, on: screen) == nil)
    }

    @Test func closedLidSetupRequiresTheExactUsableExternalDisplay() {
        let saved = UUID()
        func display(_ id: UUID, sleeping: Bool = false, mirror: Bool = false, panel: Bool = false) -> SavedScreen {
            SavedScreen(id: 4, identity: id, asleep: sleeping, active: true, mirrored: mirror, builtIn: panel)
        }
        #expect(SavedScreen.externalDisplay(in: [display(saved)], matching: saved))
        #expect(!SavedScreen.externalDisplay(in: nil))
        for inventory in [[], [display(UUID())], [display(saved), display(saved)],
            [display(saved, sleeping: true)], [display(saved, mirror: true)], [display(saved, panel: true)]] {
            #expect(!SavedScreen.externalDisplay(in: inventory, matching: saved))
        }
        #expect(WakePreference.includingLid.supported(helperAvailable: false) == .onPower)
        #expect(WakePreference.includingLid.supported(helperAvailable: true) == .includingLid)
        #expect(WakePreference.off.supported(helperAvailable: true) == .off)
    }

    @Test func publicSensorReadingsAreOptionalAndBounded() throws {
        var sample = ServerVitals()
        sample.plugged = true
        sample.battery = 64
        ServerProbe.publicPower(&sample, source: [kIOPSVoltageKey: 12570, kIOPSTemperatureKey: 34,
            kIOPSCurrentKey: -700], adapter: [kIOPSPowerAdapterWattsKey: 96, "Serial": "private"])
        #expect(sample.valid)
        #expect(sample.volts == 12.57 && sample.batteryC == 34 && sample.batteryMilliamps == -700)
        #expect(sample.adapterRatingWatts == 96 && sample.adapterWatts == nil && sample.watts == nil)
        let data = try JSONEncoder().encode(sample)
        #expect(!String(decoding: data, as: UTF8.self).contains("private"))
        #expect(try JSONDecoder().decode(ServerVitals.self, from: data) == sample)
        sample.plugged = false
        #expect(!sample.valid)
        ServerProbe.publicPower(&sample, source: [kIOPSVoltageKey: -1, kIOPSTemperatureKey: 3456,
            kIOPSCurrentKey: true], adapter: [kIOPSPowerAdapterWattsKey: 96])
        #expect(sample.volts == nil && sample.batteryC == nil && sample.batteryMilliamps == nil)
        #expect(sample.adapterRatingWatts == nil && sample.valid)
        sample.batteryMilliamps = Int.min
        #expect(!sample.valid)
    }
#endif
