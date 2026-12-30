#if os(macOS)
    import Darwin
    import Foundation
    import Testing
    @testable import HorizonKit

    @Suite struct HomeChecksTests {
        @Test func unknownAfterSleepAndNoPrematureOutages() throws {
            var item = try #require(HomeCheck(name: "Editor", target: .app("local.test")))
            let start = Date()
            #expect(item.current(at: start) == .checking)
            #expect(item.record(available: true, at: start) == nil)
            #expect(item.record(available: false, at: start + 1) == nil)
            #expect(item.record(available: false, at: start + 3) == nil)
            #expect(item.current(at: start + 4) == .checking)
            #expect(item.record(available: true, at: start + 5) == nil)
            #expect(item.record(available: false, at: start + 10) == nil)
            #expect(item.record(available: false, at: start + 25) == .unavailable)
            #expect(item.record(available: false, at: start + 40) == nil)
            #expect(item.record(available: true, at: start + 55) == .recovered)
            #expect(item.record(available: true, at: start + 70) == nil)
            #expect(item.current(at: start + 120) == .checking)
            #expect(item.record(available: false, at: start + 120) == nil)
            #expect(item.record(available: false, at: start + 280) == nil)
            #expect(item.record(available: false, at: start + 295) == .unavailable)
            #expect(item.record(available: true, at: start + 420) == nil)
            #expect(item.record(available: nil, at: start + 421) == nil)
            #expect(item.current(at: start + 421) == .checking)
            #expect(item.current(at: start) == .checking)
        }

        @Test func restoreConfigurationWithoutStaleReadings() throws {
            let start = Date()
            var one = try #require(HomeCheck(name: " Editor\n", target: .app("local.fixture")))
            one.record(available: true, at: start)
            let another = try #require(HomeCheck(name: "Duplicate", target: one.target))
            let list = HomeCheck.restore(try HomeCheck.archive([one, another, one]))
            #expect(list.count == 1)
            #expect(list.first?.id == one.id)
            #expect(list.first?.name == "Editor")
            #expect(list.first?.state == .checking)
            #expect(list.first?.sampled == nil)
            #expect(HomeCheck.restore(Data("broken".utf8)).isEmpty)
            #expect(HomeCheck.restore(Data(repeating: 1, count: 45_000)).isEmpty)
            #expect(HomeCheck(name: "", target: .drive(UUID())) == nil)
            #expect(HomeCheck(name: "App", target: .app("/tmp")) == nil)
            let many = (1...45).compactMap { HomeCheck(name: "Service", target: .service(UInt16($0))) }
            #expect(HomeCheck.restore(try HomeCheck.archive(many)).count == HomeCheck.limit)
        }

        @Test func optInOnlyAggregateAndOldBuildCompatibility() throws {
            let start = Date()
            var app = try #require(HomeCheck(name: "HiddenTitle", target: .app("local.private.app")))
            var drive = try #require(HomeCheck(name: "PrivateDrive", target: .drive(UUID())))
            var service = try #require(HomeCheck(name: "HiddenService", target: .service(37596)))
            app.record(available: true, at: start)
            drive.record(available: true, at: start)
            service.record(available: false, at: start)
            service.record(available: false, at: start + 15)
            #expect(HomeCheck.counts([drive], share: true, now: start + 15) == nil)
            #expect(HomeCheck.counts([app, drive, service], share: false, now: start + 15) == nil)
            var v = ServerVitals()
            v.checks = HomeCheck.counts([app, drive, service], share: true, now: start + 15)
            #expect(v.valid)
            #expect(v.checks?.failed == 1 && v.checks?.total == 2 && v.checks?.available == 1)
            #expect(HomeCheck.counts([app, drive, service], share: true, now: start + 60)?.pending == 2)
            let data = try JSONEncoder().encode(v)
            let text = String(decoding: data, as: UTF8.self)
            for phrase in ["Hidden", "Private", "local.", "37596", drive.id.uuidString] {
                #expect(!text.contains(phrase))
            }
            let decoded = try JSONDecoder().decode(ServerVitals.self, from: data)
            #expect(v == decoded)
            #expect(try JSONDecoder().decode(ServerVitals.self, from: Data(#"{"heat":0}"#.utf8)).checks == nil)
            v.checks = CheckCounts(apps: 1, running: 2, services: 0, responding: 0, pending: 0)
            #expect(!v.valid)
            v.checks = CheckCounts(apps: 1, running: 0, services: 1, responding: 0, pending: 3)
            #expect(!v.valid)
            v.checks = CheckCounts(apps: Int.max, running: 1, services: Int.max, responding: 1, pending: 1)
            #expect(!v.valid)
        }

        @Test func portsAreNumericAndBounded() {
            for input in ["0", "-1", "+23", "1.0", "65536", "url:80", "127.0.0.1", "00", "80/health", ""] {
                #expect(CheckTarget.port(input) == nil)
            }
            #expect(CheckTarget.port(" 8080 ") == 8080)
            #expect(CheckTarget.port("65535") == 65535)
        }

        @Test func onlyOwnTemporaryLoopbackSocket() async throws {
            let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            try #require(fd >= 0)
            defer { Darwin.close(fd) }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let result = withUnsafeMutablePointer(to: &address) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    guard Darwin.bind(fd, $0, len) == 0 else { return false }
                    return getsockname(fd, $0, &len) == 0
                }
            }
            try #require(result)
            let port = UInt16(bigEndian: address.sin_port)
            #expect(await LocalServiceCheck.acceptsConnection(port: 0) == nil)
            #expect(await LocalServiceCheck.acceptsConnection(port: port) == false)
            try #require(listen(fd, 1) == 0)
            try #require(await LocalServiceCheck.acceptsConnection(port: port) == true)
            try #require(fcntl(fd, F_SETFL, O_NONBLOCK) == 0)
            // A successful client connect can precede the server's accept readiness.
            // Wait for the listening socket without turning the test into a blocking accept.
            var listener = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            try #require(Darwin.poll(&listener, 1, 2_000) > 0)
            try #require(listener.revents & Int16(POLLIN) != 0)
            let conn = accept(fd, nil, nil)
            try #require(conn >= 0)
            defer { Darwin.close(conn) }
            var byte: UInt8 = 0
            var signal = pollfd(fd: conn, events: Int16(POLLIN), revents: 0)
            try #require(Darwin.poll(&signal, 1, 1000) > 0)
            #expect(recv(conn, &byte, 1, MSG_DONTWAIT) == 0)
        }
    }
#endif
