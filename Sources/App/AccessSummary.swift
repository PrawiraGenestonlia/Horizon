import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct AccessSummary: View {
    let access: PairingPreview
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let source = access.source {
                switch source {
                case .monitor:
                    Label("Health and network activity only", systemImage: "waveform.path.ecg").font(.headline)
                case .window: Label("One private window", systemImage: "macwindow").font(.headline)
                case .workspace: Label("Phone workspace", systemImage: "iphone").font(.headline)
                case .display: Label("Selected screen", systemImage: "display").font(.headline)
                }
                if access.display {
                    Label("Remember this display", systemImage: "checkmark.circle")
                }
            } else {
                Text("Next time").font(.headline)
                Label(
                    access.display ? "Reuse the display chosen on the Mac" : "Choose a display each time",
                    systemImage: "display")
            }
            if access.display || access.source == .monitor {
                Label("Check health even when locked", systemImage: "lock.shield")
            }
            if access.source == .monitor {
                Label("No screen, sound or control", systemImage: "lock.fill")
            } else {
                Label(access.control ? "Keyboard and mouse allowed" : "View only", systemImage: "keyboard")
                Label(
                    access.audio ? "Mac audio on" : "Mac audio off",
                    systemImage: access.audio ? "speaker.wave.2" : "speaker.slash")
            }
        }
        .multilineTextAlignment(.leading).font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
    }
}
