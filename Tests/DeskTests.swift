import CryptoKit
import Foundation
import Testing

@testable import HorizonKit

private func requiredEvent(_ value: FileEvent?) throws -> FileEvent { try #require(value) }

@Test func selectionHandlesRejectReplayExpiredAndReplacedGrants() {
    let id = UUID()
    let row = DeskRow("Save", "File")
    let time = ContinuousClock.now
    var choices = DeskSelections<Int>()
    choices.begin(id, now: time)
    choices.add(row, 3)
    #expect(choices.take(row.id, grant: UUID(), now: time) == nil)
    #expect(choices.take(row.id, grant: id, now: time) == 3)
    #expect(choices.take(row.id, grant: id, now: time) == nil)
    choices.begin(id, now: time)
    choices.add(row, 4)
    #expect(choices.take(row.id, grant: id, now: time.advanced(by: .seconds(60))) == nil)
    choices.begin(UUID(), now: time)
    #expect(choices.take(row.id, grant: id, now: time) == nil)
}

@Test func lateReplyDoesNotPopulateAnotherSheet() {
    var inbox = DeskExchange()
    let id = UUID()
    let grant = UUID()
    let stale = UUID()
    inbox.start(grant, id: stale)
    inbox.start(grant, id: id)
    inbox.accept(.init(name: "Old"), grant: grant, id: stale)
    inbox.cancel(stale)
    inbox.accept(.init(name: "Wrong"), grant: UUID(), id: id)
    #expect(inbox.take(id) == nil)
    inbox.accept(.init(name: "Notes"), grant: grant, id: id)
    #expect(inbox.take(id)?.name == "Notes")
    #expect(inbox.take(id) == nil)
}

@Test func actionsAreBoundedAndRemoveSpoofingControls() {
    let row = DeskRow("  F\u{202E}i\nnd ", "Edit")
    #expect(row.title == "Find")
    #expect(!DeskPage(rows: [row, row]).valid)
    #expect(!DeskPage(battery: 101).valid)
    var page = DeskPage()
    for n in 0..<85 {
        _ = page.append(DeskRow(String(repeating: "🖥", count: 50), String(n), "⌘C"))
    }
    #expect(page.valid && page.rows.count <= 40)
    #expect(page.rows[0].title.utf8.count <= 72)
}

@Test func shortcutsHaveFiniteLengthsAndKnownKeyEvents() throws {
    for option in QuickChord.allCases {
        let (key, mask) = option.chord
        #expect(RemoteInput.key(key, true, mask).valid)
        #expect(RemoteInput.key(key, false, 0).valid)
    }
    let keys = KeySequence(name: "Find copied text", steps: [.find, .paste])
    #expect(KeySequence.load(try JSONEncoder().encode([keys])) == [keys])
    #expect(KeySequence.load(try JSONEncoder().encode([keys, keys])).isEmpty)
    #expect(!KeySequence(name: "", steps: [.newTab]).valid)
    #expect(!KeySequence(name: "Repeated", steps: Array(repeating: .paste, count: 7)).valid)
}

@Test func filePathNeverComesFromPeer() {
    for name in [
        "../a.txt", "/file.png", "app.sh", "file.app", "a/b.jpg", "a\\b.jpg", "f:12.jpg", "a\u{202E}txt.png",
        "._file.pdf", " hi.mov", "a.txt\n", "image.jpg.command", "a\u{0000}b.txt",
    ] {
        #expect(!SharedFile.permits(name: name, count: 100))
    }
    #expect(SharedFile.permits(name: "Travel photo 🎞.JPG", count: SharedFile.limit))
    #expect(!SharedFile.permits(name: "a.mov", count: SharedFile.limit + 1))
    #expect(!SharedFile.permits(name: "a.pdf", count: 0))
}

@Test func fileRequiresConsentAndContiguousOffsets() throws {
    var sender = FileExchange()
    var receiver = FileExchange()
    let data = Data(repeating: 42, count: 5500)
    let offer = try requiredEvent(sender.offer("image.jpg", data: data))
    let id = sender.state.id
    _ = receiver.handle(offer)
    #expect(sender.next() == nil)
    #expect(receiver.received == nil)
    #expect(receiver.accept(UUID()) == nil)
    #expect(receiver.handle(.piece(id, 0, data.prefix(300))) == .cancel(id))
    #expect(receiver.received == nil)
    _ = receiver.handle(offer)
    _ = sender.handle(try requiredEvent(receiver.accept(id)))
    #expect(receiver.handle(.piece(id, Int.max, data.prefix(10))) == .cancel(id))
    #expect(receiver.received == nil)
    #expect(sender.handle(.ack(id, Int.max)) == .cancel(id))
    #expect(!sender.state.occupied)
}

@Test func flowControlAndCancellationReleaseBothBuffers() throws {
    var a = FileExchange()
    var b = FileExchange()
    _ = b.handle(try requiredEvent(a.offer("movie.mov", data: Data(repeating: 7, count: 1_000_000))))
    let token = b.state.id
    _ = a.handle(try requiredEvent(b.accept(token)))
    for _ in 0..<FileExchange.window { #expect(a.next() != nil) }
    #expect(a.next() == nil)
    _ = b.handle(try requiredEvent(a.dismiss(token)))
    #expect(a.next() == nil)
    #expect(!b.state.occupied && b.received == nil)
}

@Test func encryptedTransferIncludingWorstCaseBase64() throws {
    let key = SymmetricKey(size: .bits256)
    var s = try ControlChannel(host: false) { _, _ in key }
    var r = try ControlChannel(host: true) { _, _ in key }
    let grant = UUID()
    func transmit(_ message: Command) throws -> Command {
        let record = try s.seal(message)
        #expect(record.count <= ControlChannel.maximum + 2)
        return try r.open(record.dropFirst(2))
    }
    let row = DeskRow("New Tab", "File", "⌘T")
    let req = UUID()
    for item in [
        Command.desk(grant, req, .use(row.id)), .desk(grant, req, .health),
        .deskReply(grant, req, .init(name: "Safari", rows: [row])),
    ] {
        #expect(try transmit(item) == item)
    }
    let bytes = Data(repeating: 255, count: FileExchange.piece * 17 + 1)
    var a = FileExchange()
    var b = FileExchange()
    _ = b.handle(try requiredEvent(a.offer("photo.jpg", data: bytes)))
    _ = a.handle(try requiredEvent(b.accept(b.state.id)))
    while let part = a.next() {
        guard case .file(let scope, let decoded) = try transmit(.file(grant, part)), scope == grant else {
            Issue.record("Unexpected file record")
            return
        }
        _ = a.handle(try requiredEvent(b.handle(decoded)))
        let input = Command.input(grant, .key(0, true, 1))
        #expect(try transmit(input) == input)
    }
    #expect(a.state.stage == .delivered)
    #expect(b.received == bytes)
    _ = b.expire(now: .now.advanced(by: .seconds(620)))
    #expect(b.received == nil)
}

@Test func oldPeersDoNotAdvertiseExtraActions() throws {
    let settings = try JSONDecoder().decode(Permissions.self, from: Data(#"{"sound":false}"#.utf8))
    #expect(settings.tools == nil)
    let hints = try JSONDecoder().decode(VideoStatus.self, from: Data(#"{"native":true}"#.utf8))
    #expect(hints.files == nil)
}
