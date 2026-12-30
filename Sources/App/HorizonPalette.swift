import SwiftUI

extension Color {
    init(hz: Int) {
        self.init(
            .sRGB, red: Double((hz >> 16) & 255) / 255, green: Double((hz >> 8) & 255) / 255,
            blue: Double(hz & 255) / 255)
    }
}

/// Shared by both apps and the widget. Text and controls use semantic colors.
struct HorizonStyle {
    let dark: Bool
    let increasedContrast: Bool

    init(dark: Bool, increasedContrast: Bool = false) {
        self.dark = dark
        self.increasedContrast = increasedContrast
    }

    var ink: Color { Color(hz: dark ? Self.darkInk : Self.lightInk) }
    private static let darkInk = 0xF1F6FC
    private static let lightInk = 0x142539
    var secondary: Color { increasedContrast ? ink : Self.secondaryText }
    var background: Color { Self.canvas }

    // SwiftUI resolves these native colors at the point of use, including
    // inside presented sheets, charts, menu panels and the widget extension.
    private static func adaptive(_ day: Int, _ night: Int) -> Color {
        #if os(macOS)
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    let hex = dark ? night : day
                    return NSColor(
                        srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                        blue: CGFloat(hex & 255) / 255, alpha: 1)
                })
        #else
            Color(
                uiColor: UIColor { traits in
                    let hex = traits.userInterfaceStyle == .dark ? night : day
                    return UIColor(
                        red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                        blue: CGFloat(hex & 255) / 255, alpha: 1)
                })
        #endif
    }

    static let canvas = adaptive(0xFCFDFC, 0x111D2C)
    static let panel = adaptive(0xEFF3F7, 0x19293D)
    static let edge = adaptive(lightInk, darkInk)
    static let selection = adaptive(0xDDE8FC, 0x253E63)
    static let text = adaptive(lightInk, darkInk)
    static let secondaryText = adaptive(0x536276, 0xADBDD0)
    static let rule = adaptive(0xDBE2EB, 0x314359)
    static let action = adaptive(0x2357B9, 0x99BEFF)
    static let primaryFill = action
    static let primaryInk = adaptive(0xFFFFFF, 0x111D2C)
    static let destructive = Color(hz: 0xB33242)
    static let bad = adaptive(0xB33242, 0xFF9198)
    static let gap = adaptive(0x637388, 0x99ADC4)
    // The pointer sits on top of arbitrary remote content in either appearance.
    static let pointer = Color(hz: 0xFFC085)
    static let success = adaptive(0x116B55, 0x68D5AC)
    static let warning = adaptive(0x945007, 0xFFC06A)
    static let cpu = action
    static let memory = secondaryText
    static let gpu = adaptive(0x57518B, 0xBCB8FB)
    static let temperature = secondaryText
    static let upload = memory
    static let download = action

}

extension View {
    func horizonForm() -> some View {
        scrollContentBackground(.hidden).horizonTheme()
    }

    func horizonLink() -> some View {
        buttonStyle(.plain).foregroundStyle(HorizonStyle.action)
    }

    func horizonProminent() -> some View {
        buttonStyle(.borderedProminent)
    }

    func horizonTheme() -> some View {
        background(HorizonStyle.canvas.ignoresSafeArea())
    }
}
