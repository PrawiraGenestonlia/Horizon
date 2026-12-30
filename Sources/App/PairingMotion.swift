import SwiftUI

/// The existing pairing state drives the symbol and native progress indicator.
enum PairingStage {
    case finding, verifying, confirming, saving, opening
    var icon: String {
        switch self {
        case .finding: "antenna.radiowaves.left.and.right"
        case .verifying: "lock.fill"
        case .confirming: "checkmark.shield.fill"
        case .saving: "link"
        case .opening: "rectangle.on.rectangle"
        }
    }
}

struct PairingSignal: View {
    let stage: PairingStage
    var compact = false
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 12) {
            if compact {
                Image(systemName: stage.icon)
                    .font(.title3).foregroundStyle(HorizonStyle.text)
                    .contentTransition(reduced ? .identity : .opacity)
                    .animation(reduced ? nil : .easeOut(duration: 0.14), value: stage)
                if active { ProgressView().controlSize(.small) }
            } else {
                DevicePortrait(.pair, reveal: true).frame(width: 156)
                    .overlay(alignment: .bottomLeading) {
                        if active {
                            ProgressView().controlSize(.small)
                                .padding(6).background(HorizonStyle.canvas, in: Circle())
                        }
                    }
            }
        }.frame(height: compact ? 28 : 108)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct PairingProgress: View {
    let stage: PairingStage
    let title: String
    let detail: String
    let cancel: () -> Void

    var body: some View {
        HorizonScroll {
            VStack(spacing: 16) {
                PairingSignal(stage: stage)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.escape, modifiers: [])
                    .frame(minHeight: 44)
            }.multilineTextAlignment(.center).frame(maxWidth: 356).padding(24).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            .background(HorizonBackdrop().ignoresSafeArea())
    }
}

struct ScanGuide: View {
    let partial: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        RoundedRectangle(cornerRadius: 20).strokeBorder(.white, lineWidth: 2)
            .overlay(alignment: .bottom) {
                if partial {
                    Image(systemName: "circle.lefthalf.filled").symbolRenderingMode(.palette)
                        .foregroundStyle(.white, HorizonStyle.action).font(.title)
                        .padding(12).transition(.opacity)
                }
            }
            .padding(16).allowsHitTesting(false).accessibilityHidden(true)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: partial)
    }
}
