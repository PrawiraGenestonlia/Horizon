import SwiftUI

/// Run against the same palette compiled into the app and widget.
@main
struct CheckTheme {
    static func main() throws {
        typealias Style = HorizonStyle
        let labels = [
            "text": Style.text, "secondary": Style.secondaryText, "action": Style.action,
            "graphics": Style.gpu, "memory": Style.memory, "temperature": Style.temperature,
            "success": Style.success, "warning": Style.warning, "critical": Style.bad,
        ]
        let tour = try String(contentsOfFile: "Marketing/index.html", encoding: .utf8)
        let tourColors = [
            "ink": Style.text, "muted": Style.secondaryText, "action": Style.action,
            "paper": Style.canvas, "button": Style.primaryFill, "button-label": Style.primaryInk,
        ]
        for scheme in [ColorScheme.light, .dark] {
            var values = EnvironmentValues()
            values.colorScheme = scheme
            // The tour declares its default colors first and the dark overrides second.
            for (key, color) in tourColors {
                let components = color.resolve(in: values)
                let hex = String(
                    format: "#%02x%02x%02x", Int((components.red * 255).rounded()),
                    Int((components.green * 255).rounded()), Int((components.blue * 255).rounded()))
                let stops = tour.matches(of: /--([a-z-]+):\s*(#[a-fA-F0-9]{6})\b/)
                    .filter { $0.1 == key }
                guard stops.count == 2, stops[scheme == .dark ? 1 : 0].2.lowercased() == hex else {
                    throw Failure("Match the tour’s \(scheme) --\(key) to \(hex)")
                }
            }
            func light(_ color: Color) -> Double {
                let c = color.resolve(in: values)
                return 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722
                    * Double(c.linearBlue)
            }
            func contrast(_ a: Color, _ b: Color) -> Double {
                let x = light(a)
                let y = light(b)
                return (max(x, y) + 0.05) / (min(x, y) + 0.05)
            }
            guard (light(Style.canvas) < light(Style.text)) == (scheme == .dark) else {
                throw Failure("The background and text did not adapt to \(scheme)")
            }
            var ratios = [
                contrast(Style.primaryInk, Style.primaryFill),
                contrast(.white, Style.destructive), contrast(Style.action, Style.selection),
            ]
            for (name, label) in labels {
                for surface in [Style.canvas, Style.panel, Style.selection] {
                    let ratio = contrast(label, surface)
                    guard ratio >= 4.5 else { throw Failure("\(scheme) \(name) contrast is \(ratio)") }
                    ratios.append(ratio)
                }
            }
            for surface in [Style.canvas, Style.panel] {
                guard contrast(Style.gap, surface) >= 3 else {
                    throw Failure("Low contrast on a gap in the history strip")
                }
            }
            guard let minimum = ratios.min(), minimum >= 4.5 else {
                throw Failure("Low contrast on a button, selected row or header")
            }
            print("\(scheme) minimum contrast for \(ratios.count) label and surface pairs", minimum)
        }

        // The native macOS link style can stay blue even inside a tinted container.
        for folder in ["Sources/App", "Widget"] {
            for file in try FileManager.default.contentsOfDirectory(atPath: folder) where file.hasSuffix(".swift")
            {
                let code = try String(contentsOfFile: folder + "/" + file, encoding: .utf8)
                if code.contains(/\.(?:blue|teal|cyan|indigo|mint|accentColor)\b|\.buttonStyle\(\s*\.link\)/) {
                    throw Failure("Use a named palette color or horizonLink() in \(file)")
                }
            }
        }
    }
    struct Failure: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }
}
