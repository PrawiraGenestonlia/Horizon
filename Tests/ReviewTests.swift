import Foundation
import Network
import Testing

@testable import HorizonKit

@Test func verifiedPortChangeIsScoped() throws {
    let offer = NWEndpoint.hostPort(host: "192.0.2.8", port: 45670)
    let alternate = NWEndpoint.hostPort(host: "192.0.2.8", port: 45672)
    let wrong = NWEndpoint.hostPort(host: "192.0.2.9", port: 45672)
    let privileged = NWEndpoint.hostPort(host: "192.0.2.8", port: 80)
    let proof = Data(repeating: 83, count: 32)
    #expect(DirectProbe.verifiedOrigin(alternate, offered: offer, bytes: proof, proof: proof))
    #expect(!DirectProbe.verifiedOrigin(wrong, offered: offer, bytes: proof, proof: proof))
    #expect(!DirectProbe.verifiedOrigin(privileged, offered: offer, bytes: proof, proof: proof))
    #expect(!DirectProbe.verifiedOrigin(alternate, offered: offer, bytes: Data(count: 32), proof: proof))
    #expect(!DirectPath.same(alternate, offer))
}

@Test func strictEndpointAndLocalScope() {
    let translated = NWEndpoint.hostPort(host: "2001:db8::1", port: 45670)
    #expect(DirectPath.same(translated, translated))
    #expect(!DirectPath.same(.hostPort(host: "2001:db8::1", port: 45671), translated))
    #expect(!DirectPath.same(.hostPort(host: "2001:db8::2", port: 45670), translated))
    #expect(!DirectPath.same(nil, translated))
    #expect(!Nearby.local("2001:db8::1%en0"))
    #expect(!Nearby.local("fe80::22%utun0"))
    #expect(!Nearby.local("fe80::22"))
    #expect(!Nearby.local("::1"))
    #expect(!Nearby.local("fe80::22%awdl0"))
}

@Test func overviewMovesWithinVideo() {
    var layout = DesktopFraming(.fill)
    let portrait = CGSize(width: 390, height: 844)
    let visible = layout.visibleRegion(in: portrait)
    #expect(visible.width > 0 && visible.width < 0.5)
    #expect(abs(visible.midX - 0.5) < 0.001)
    layout.moveOverview(to: CGPoint(x: -2, y: 3))
    #expect(layout.visibleRegion(in: portrait).minX == 0)
    layout.moveOverview(to: CGPoint(x: 1, y: 0))
    #expect(abs(layout.visibleRegion(in: portrait).maxX - 1) < 0.001)
    let saved = layout.center
    layout.moveOverview(to: CGPoint(x: CGFloat.nan, y: 1))
    #expect(layout.center == saved)
    #expect(layout.visibleRegion(in: .zero) == .zero)
    layout.mode = .fit
    #expect(abs(layout.visibleRegion(in: portrait).width - 1) < 0.001)
}

@Test func setupErrorsPreserveUncertainty() {
    #expect(DirectError.blocked.message.contains("found each other"))
    #expect(DirectError.mappingUnavailable.message != DirectError.blocked.message)
    #expect(DirectError.unavailable.message != DirectError.timeout.message)
    #expect(DirectError.busy.message.contains("15 seconds"))
}

@Test func localIPv6ReplyRequiresPhysicalScope() throws {
    // Exercise the encrypted TXT codec without sending any packets.
    let links = LANInterface.v6Links
    let pair = PairSecret()
    let pin = String(repeating: "A", count: 64)
    let mac = String(repeating: "B", count: 64)
    for link in links {
        let endpoint = link.address.debugDescription + "%" + link.name
        let encoded = try ViewerReply.seal(pin: pin, address: endpoint, port: 53000, secret: pair, mac: mac)
        let decoded = try ViewerReply.open(encoded, secret: pair, mac: mac, interface: link.name)
        #expect(decoded.pin == pin && decoded.address == endpoint)
        #expect(throws: (any Error).self) {
            try ViewerReply.open(encoded, secret: pair, mac: mac, interface: "utun0")
        }
        #expect(throws: (any Error).self) { try ViewerReply.open(encoded, secret: pair, mac: mac, interface: nil) }
    }
    print("Local IPv6 interfaces checked", links.count)
}

@Test func olderPairingOfferStillDecodes() throws {
    enum Earlier: Codable, Equatable { case offer(String, Bool) }
    let old = Earlier.offer("sample", true)
    let data = try JSONEncoder().encode(old)
    #expect(try JSONDecoder().decode(PairMessage.self, from: data) == .offer("sample", true))
    let preview = PairingPreview(display: false, control: true, audio: false, remote: true)
    let current = try JSONEncoder().encode(PairMessage.offer("sample", true, preview))
    #expect(try JSONDecoder().decode(Earlier.self, from: current) == old)
}

@Test func automaticLookupRequiresAnApprovedViewerPair() throws {
    let newKey = PairSecret()
    let pin = String(repeating: "A", count: 64)
    let local = try newKey.data(peer: pin, record: nil)
    let localPair = try PairSecret.decode(local, host: false).1
    let paired = try PairSecret.decode(local + Data([1]), host: false).1
    let settings = ViewerSettings().remembering(isNewPair: true)
    let hostKey = try newKey.data(peer: pin, record: HostRecord(owner: pin, settings: settings))
    let host = try PairSecret.decode(hostKey, host: true).1
    #expect(!InternetDiscovery.permitsLookup(newKey, configured: true))
    #expect(!InternetDiscovery.permitsLookup(host, configured: true))
    #expect(!InternetDiscovery.permitsLookup(localPair, configured: true))
    #expect(!InternetDiscovery.permitsLookup(paired, configured: false))
    #expect(InternetDiscovery.permitsLookup(paired, configured: true))
}

@Test func rememberingKeepsExistingScopeAndSeparateAccess() {
    let local = ViewerSettings()
    #expect(!local.remembering(isNewPair: false).remote)
    var approved = local.remembering(isNewPair: true)
    #expect(approved.fastConnect && approved.remote)
    #expect(!approved.control && !approved.sound && !approved.voice && approved.display == nil)
    #expect(approved.remembering(isNewPair: false).remote)
    approved.fastConnect = false
    #expect(!approved.normalized().remote)
    #expect(!approved.normalized().remembering(isNewPair: false).remote)
}
