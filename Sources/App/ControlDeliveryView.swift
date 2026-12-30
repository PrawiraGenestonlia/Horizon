#if os(macOS)
    import AppKit
    import SwiftUI
    import HorizonKit

    /// Observe delivery only inside this test target. No event taps, global
    /// monitors, automatic keystrokes or access to another window's input.
    struct ControlDeliveryView: View {
        let session: PrivateSession
        @State private var attempt: Int64?
        @State private var step = ControlDelivery.Step.idle
        private var ready: Bool {
            session.showingDisplay && session.controlEnabled && MacControlAccess.current == .ready
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                switch step {
                case .idle, .expired, .confirmed:
                    if step == .confirmed {
                        Label("Click and typing received in Horizon", systemImage: "checkmark.circle")
                            .foregroundStyle(HorizonStyle.success)
                    } else if step == .expired {
                        Text("Couldn’t verify both inputs. Check control permissions and try again.")
                    }
                    Button(step == .idle ? "Test Control" : "Test Again") {
                        guard ready else { return }
                        stop()
                        attempt = session.controlDelivery.begin()
                        step = .click
                    }.disabled(!ready)
                case .click, .type:
                    Text("On the paired device, click below and type H. Only this box checks for input.")
                        .fixedSize(horizontal: false, vertical: true)
                    let label = step == .click ? "Click here" : "Click received. Type H here."
                    Text(label).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        .background(HorizonStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            TestTarget(label: label) { input, marker in
                                guard let attempt, ready else { return }
                                let delivery = session.controlDelivery
                                delivery.receive(input, marker: marker)
                                step = delivery.step(attempt)
                                if step == .confirmed { stop() }
                            }
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel(label)
                    Button("Cancel Test") { stop(); step = .idle }
                }
            }
            .task(id: attempt) {
                guard let attempt else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard self.attempt == attempt else { return }
                    if !ready || session.controlDelivery.step(attempt) == .expired {
                        stop()
                        step = .expired
                        return
                    }
                }
            }
            .onDisappear { stop(); step = .idle }
        }
        private func stop() {
            if let attempt { session.controlDelivery.end(attempt) }
            attempt = nil
        }
    }

    private struct TestTarget: NSViewRepresentable {
        let label: String
        let receive: (ControlDelivery.Input, Int64) -> Void
        func makeNSView(context: Context) -> Target { Target() }
        func updateNSView(_ view: Target, context: Context) {
            view.receive = receive
            view.setAccessibilityLabel(label)
        }
        final class Target: NSView {
            var receive: ((ControlDelivery.Input, Int64) -> Void)?
            override var acceptsFirstResponder: Bool { true }
            override func mouseDown(with event: NSEvent) {
                guard let window, window.makeFirstResponder(self),
                    let marker = event.cgEvent?.getIntegerValueField(.eventSourceUserData) else { return }
                receive?(.click, marker)
            }
            override func keyDown(with event: NSEvent) {
                guard window?.firstResponder === self, !event.isARepeat,
                    event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                    event.characters?.lowercased() == "h",
                    let marker = event.cgEvent?.getIntegerValueField(.eventSourceUserData) else {
                    if event.keyCode == 53 { super.keyDown(with: event) }
                    return
                }
                receive?(.type, marker)
            }
        }
    }
#endif
