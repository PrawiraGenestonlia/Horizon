import Testing

@testable import HorizonKit

@Test func pinnedShortcutsRequireALiveMatchingAppAndDevice() {
    let find = DeskRow("Find…", "Edit", "⌘F")
    let special = DeskRow("Show panel", "View", "⌘J")
    let other = DeskRow("Close", "File", "⌘W")
    let rows = [special, other, find]
    let pins = [DesktopShortcuts.pin(tag: "one", section: "Menu", app: "Editor", row: special)]
    func names(_ page: DeskPage, tag: String?) -> [DeskRow] {
        DesktopShortcuts.suggestions(for: page, tag: tag, pins: pins)
    }
    let menu = DeskPage(name: "Editor", rows: rows)
    #expect(names(menu, tag: "one") == [special, find])
    #expect(names(menu, tag: "two") == [find])
    #expect(names(menu, tag: nil) == [find])
    #expect(names(.init(name: "Other", rows: rows), tag: "one") == [find])
    #expect(names(.init(result: .denied, name: "Editor", rows: rows), tag: "one").isEmpty)
    let fresh = DeskRow("Show panel", "View", "⌘J")
    #expect(names(.init(name: "Editor", rows: [fresh]), tag: "one") == [fresh])
    #expect(names(.init(name: "Editor", rows: [find, DeskRow("Other", "Test", "⌘F")]), tag: nil).isEmpty)
}

@Test func trackpadRetainsSmallDeltasAndBoundsJumps() {
    var pixels = ScrollPixels()
    for _ in 0..<3 { #expect(pixels.take(dx: 0.125, dy: -0.125) == nil) }
    #expect(pixels.take(dx: 0.125, dy: -0.125) == .scroll(1, -1))
    #expect(pixels.take(dx: 0.25, dy: 0) == nil)
    #expect(pixels.take(dx: -0.25, dy: 0) == nil)
    #expect(pixels.take(dx: .infinity, dy: .nan) == nil)
    #expect(pixels.take(dx: 3000, dy: -3000) == .scroll(4096, -4096))
    #expect(pixels.take(dx: 0, dy: 0) == nil)
}
