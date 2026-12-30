import Foundation
import Testing

@testable import HorizonKit

@Test func deviceNamesAreBoundedSingleLineLabels() {
    #expect(DeviceLabel.clean("  Lin’s  📱\n Phone ") == "Lin’s 📱 Phone")
    #expect(DeviceLabel.clean("A\u{202E}B\u{0000}") == "AB")
    #expect(DeviceLabel.received("  ") == nil)
    #expect(DeviceLabel.received("One\nTwo") == nil)
    #expect(DeviceLabel.received("A\u{202E}B") == nil)
    #expect(DeviceLabel.received(String(repeating: "A", count: 41)) == nil)
    #expect(DeviceLabel.received("你好 👩‍💻") == "你好 👩‍💻")
    #expect(DeviceLabel.clean(String(repeating: "🪐", count: 40))?.utf8.count == 96)
}

@Test func modelIsOnlyAFallbackForGenericNames() {
    #expect(
        DeviceLabel.mobile(systemName: "Sam’s Phone", family: "iPhone", machine: "iPhone18,2") == "Sam’s Phone")
    #expect(
        DeviceLabel.mobile(systemName: "iPhone", family: "iPhone", machine: "iPhone18,2") == "iPhone 17 Pro Max")
    #expect(DeviceLabel.mobile(systemName: "", family: "iPad", machine: "iPad15,8") == "iPad (A16)")
    #expect(DeviceLabel.mobile(systemName: "iPad", family: "iPad", machine: "iPad99,9") == "iPad")
    #expect(DeviceLabel.display(custom: "Desk", learned: "Shared Mac", fallback: "Mac") == "Desk")
    #expect(DeviceLabel.display(custom: "Mac", learned: "Shared Mac", fallback: "Mac") == "Mac")
    #expect(
        DeviceLabel.display(custom: "iPhone", learned: "Phone Pro", fallback: "Viewer", legacyViewer: true)
            == "Phone Pro")
    #expect(
        DeviceLabel.display(custom: "Home", learned: "Phone Pro", fallback: "Viewer", legacyViewer: true) == "Home"
    )
}

@Test func deviceNameStatusInteroperability() throws {
    struct OldStatus: Codable { var native: Bool }
    let previous = try JSONEncoder().encode(OldStatus(native: false))
    #expect(try JSONDecoder().decode(VideoStatus.self, from: previous).deviceName == nil)
    let updated = try JSONEncoder().encode(VideoStatus(native: true, deviceName: "Desk"))
    #expect(try JSONDecoder().decode(OldStatus.self, from: updated).native)
}

@Test func localComputerTitleIsIndependentOfThePairingLimit() {
    let name = "Alex’s MacBook Pro (14-inch, Home office, second floor)"
    #expect(DeviceLabel.computerName(name) == name)
    #expect(DeviceLabel.received(name) == nil)
    #expect(DeviceLabel.clean(name)?.count == 40)
    #expect(DeviceLabel.computerName("  First\nRoom\u{202E}  ") == "First Room")
    #expect(DeviceLabel.computerName(String(repeating: "A", count: 250))?.count == 128)
}

@Test func clippedModelSuffixIsRemovedOnlyFromTheLearnedTitle() {
    let full = "Alexandra Martinez’s MacBook Pro (14-inch, 2025)"
    let wire = DeviceLabel.clean(full)
    #expect(wire?.count == 40)
    #expect(DeviceLabel.display(custom: nil, learned: wire, fallback: "Mac") == "Alexandra Martinez’s MacBook Pro")
    #expect(DeviceLabel.received(wire) == wire)
    #expect(DeviceLabel.display(custom: wire, learned: nil, fallback: "Mac") == wire)
    for name in ["Dev (Lab)", "Studio (Work in progress", "Mini (Office) (2)", String(repeating: "A", count: 40)] {
        #expect(DeviceLabel.display(custom: nil, learned: name, fallback: "Mac") == name)
    }
}
