import Testing

@testable import HorizonKit

@Test func dashboardOnlyReportsGrantedListeningModes() {
    for enrolled in [false, true] {
        for enabled in [false, true] {
            for healthOnly in [false, true] {
                for desktop in [false, true] {
                    for monitor in [false, true] {
                        let viewer = ServerReadiness.Viewer(
                            enrolled: enrolled, enabled: enabled, healthOnly: healthOnly,
                            desktop: desktop, monitor: monitor)
                        #expect((viewer.state == .desktop) == (enrolled && enabled && !healthOnly && desktop))
                        #expect(
                            (viewer.state == .monitor)
                                == (enrolled && enabled && monitor && (healthOnly || !desktop)))
                        #expect((viewer.state == .finishLocally) == (!enrolled && !healthOnly && desktop))
                    }
                }
            }
        }
    }
}

@Test func serverSummaryDoesNotMixDifferentDevicesGrants() {
    typealias Viewer = ServerReadiness.Viewer
    let paused = Viewer(enrolled: true, enabled: false, healthOnly: false, desktop: true, monitor: true)
    let health = Viewer(enrolled: true, enabled: true, healthOnly: true, desktop: false, monitor: true)
    let pending = Viewer(enrolled: false, enabled: false, healthOnly: false, desktop: true, monitor: false)
    let offline = Viewer(enrolled: true, enabled: true, healthOnly: false, desktop: false, monitor: false)
    let live = Viewer(enrolled: true, enabled: true, healthOnly: false, desktop: true, monitor: false)
    #expect(ServerReadiness.summary([]) == .unpaired)
    #expect(ServerReadiness.summary([paused]) == .paused)
    #expect(ServerReadiness.summary([paused, offline]) == .review)
    #expect(ServerReadiness.summary([pending, offline]) == .finishLocally)
    #expect(ServerReadiness.summary([pending, health, paused, offline]) == .monitor)
    #expect(ServerReadiness.summary([health, live]) == .desktop)
}
