import Foundation
import Testing

@testable import HorizonKit

@Test func choosingASourceCannotSkipAnAnswer() {
    for step: PairStatus in [.idle, .offer(false), .offer(true), .waiting, .once, .saved, .failed] {
        #expect(PairSource.mayStart(askedToSave: true, response: step) == (step == .saved || step == .once))
        #expect(PairSource.mayStart(askedToSave: false, response: step) == (step == .idle))
    }
}

@Test func changingSourceRestrictsTheOffer() throws {
    for kind in [PairSource.window, .workspace, .display] {
        for display in [false, true] {
            for control in [false, true] {
                for audio in [false, true] {
                    let offer = kind.preview(
                        rememberDisplay: display, control: control, audio: audio, remote: true)
                    #expect(offer.control == (kind != .window && control))
                    #expect(offer.audio == (kind == .display && audio))
                    #expect(offer.display == (kind != .window && display))
                    #expect(offer.source == kind)
                    let data = try JSONEncoder().encode(offer)
                    #expect(try JSONDecoder().decode(PairingPreview.self, from: data) == offer)
                }
            }
        }
    }
}

@Test func previousPairingPreviewsRemainCompatible() throws {
    struct Legacy: Codable { var display, control, audio, remote: Bool }
    let data = try JSONEncoder().encode(Legacy(display: false, control: false, audio: false, remote: true))
    #expect(try JSONDecoder().decode(PairingPreview.self, from: data).source == nil)
    let offer = PairSource.window.preview(rememberDisplay: true, control: true, audio: true, remote: true)
    let old = try JSONDecoder().decode(Legacy.self, from: JSONEncoder().encode(offer))
    #expect(!old.display && !old.control && !old.audio)
}
