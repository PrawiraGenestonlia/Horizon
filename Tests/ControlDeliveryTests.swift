#if os(macOS)
    import Testing
    @testable import HorizonKit

    @Test func controlDeliveryUsesOneAttemptInOneSession() {
        let target = ControlDelivery()
        let start = ContinuousClock.now
        let first = target.begin(at: start)
        target.receive(.type, marker: first, at: start)
        target.receive(.click, marker: 0, at: start)
        #expect(target.step(first, at: start) == .click)
        target.receive(.click, marker: first, at: start)
        #expect(target.step(first, at: start) == .type)
        let second = target.begin(at: start)
        target.end(first)
        target.receive(.type, marker: first, at: start)
        #expect(target.step(second, at: start) == .click)
        target.receive(.click, marker: second, at: start)
        target.receive(.type, marker: second, at: start)
        #expect(target.step(second, at: start) == .confirmed)
        #expect(target.marker(at: start) == nil)
        target.end(second)
        #expect(target.step(second, at: start) == .idle)
    }

    @Test func closedOrExpiredTestsIgnoreInput() {
        let target = ControlDelivery()
        let start = ContinuousClock.now
        let attempt = target.begin(at: start)
        target.receive(.click, marker: attempt, at: start)
        let end = start + .seconds(60)
        target.receive(.type, marker: attempt, at: end)
        #expect(target.step(attempt, at: end) == .expired)
        #expect(target.marker(at: end) == nil)
        target.end(attempt)
        target.receive(.click, marker: attempt)
        #expect(target.step(attempt) == .idle)
    }
#endif
