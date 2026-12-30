import Foundation

/// Cosmetic only. Never use a label to authorize a device or locate a saved pair.
public enum DeviceLabel {
    /// Use the actual computer name in local UI. Keep the pairing label bounded separately.
    public static func computerName(_ raw: String?) -> String? {
        normalized(raw, characters: 128, bytes: 512)
    }

    public static func clean(_ raw: String?) -> String? {
        normalized(raw, characters: 40, bytes: 96)
    }

    private static func normalized(_ raw: String?, characters: Int, bytes: Int) -> String? {
        guard let raw else { return nil }
        var result = ""
        var space = false
        for character in raw.prefix(128) {
            if character.isWhitespace {
                space = !result.isEmpty
                continue
            }
            guard
                character.unicodeScalars.allSatisfy({ scalar in
                    switch scalar.properties.generalCategory {
                    case .control, .surrogate, .unassigned: false
                    case .format: scalar.value == 0x200D  // emoji joiner
                    default: true
                    }
                }), character.unicodeScalars.contains(where: { $0.value != 0x200D })
            else { continue }
            let next = result + (space ? " " : "") + String(character)
            guard next.utf8.count <= bytes, next.count <= characters else { break }
            result = next
            space = false
        }
        return result.isEmpty ? nil : result
    }

    static func received(_ value: String?) -> String? {
        guard let value, value.utf8.count <= 96, clean(value) == value else { return nil }
        return value
    }

    public static func display(custom: String?, learned: String?, fallback: String, legacyViewer: Bool = false)
        -> String
    {
        let local = clean(custom)
        // Older Macs automatically populated the nickname with the viewer's family.
        if let local, !legacyViewer || !["iPhone", "iPad", "Mac", "Viewer"].contains(local) { return local }
        guard let label = clean(learned) else { return local ?? fallback }
        // A bounded system name may end halfway through a model suffix, e.g. "(14-in".
        // Keep aliases and the original received name intact. Only tidy the visible title.
        if label.count == 40 || label.utf8.count >= 93,
            let split = label.range(of: " (", options: .backwards), split.lowerBound > label.startIndex,
            !label[split.upperBound...].contains(")")
        {
            return String(label[..<split.lowerBound])
        }
        return label
    }

    public static func mobile(systemName: String, family: String, machine: String) -> String {
        if let name = clean(systemName), name != family, !["iPhone", "iPad"].contains(name) { return name }
        // Apple can return just the device family. Keep hardware identifiers local.
        // Model reference https://iosref.com/hardware-strings
        return switch machine {
        case "iPhone19,4": "iPhone Duo"
        case "iPhone19,3", "iPhone19,7": "iPhone 18 Pro Max"
        case "iPhone19,2": "iPhone 18 Pro"
        case "iPhone18,5": "iPhone 17e"
        case "iPhone18,4": "iPhone Air"
        case "iPhone18,2": "iPhone 17 Pro Max"
        case "iPhone18,1": "iPhone 17 Pro"
        case "iPhone18,3": "iPhone 17"
        case "iPhone17,5": "iPhone 16e"
        case "iPhone17,2": "iPhone 16 Pro Max"
        case "iPhone17,1": "iPhone 16 Pro"
        case "iPhone17,4": "iPhone 16 Plus"
        case "iPhone17,3": "iPhone 16"
        case "iPhone16,2": "iPhone 15 Pro Max"
        case "iPhone16,1": "iPhone 15 Pro"
        case "iPhone15,5": "iPhone 15 Plus"
        case "iPhone15,4": "iPhone 15"
        case "iPhone15,3": "iPhone 14 Pro Max"
        case "iPhone15,2": "iPhone 14 Pro"
        case "iPhone14,8": "iPhone 14 Plus"
        case "iPhone14,7": "iPhone 14"
        case "iPhone14,6": "iPhone SE (3rd generation)"
        case "iPhone14,5": "iPhone 13"
        case "iPhone14,4": "iPhone 13 mini"
        case "iPhone14,3": "iPhone 13 Pro Max"
        case "iPhone14,2": "iPhone 13 Pro"
        case "iPhone13,4": "iPhone 12 Pro Max"
        case "iPhone13,3": "iPhone 12 Pro"
        case "iPhone13,2": "iPhone 12"
        case "iPhone13,1": "iPhone 12 mini"
        case "iPhone12,8": "iPhone SE (2nd generation)"
        case "iPhone12,5": "iPhone 11 Pro Max"
        case "iPhone12,3": "iPhone 11 Pro"
        case "iPhone12,1": "iPhone 11"
        case "iPad19,1", "iPad19,2": "iPad mini (A20 Pro)"
        case "iPad16,8", "iPad16,9": "iPad Air 11″ (M4)"
        case "iPad16,10", "iPad16,11": "iPad Air 13″ (M4)"
        case "iPad17,1", "iPad17,2": "iPad Pro 11″ (M5)"
        case "iPad17,3", "iPad17,4": "iPad Pro 13″ (M5)"
        case "iPad15,3", "iPad15,4": "iPad Air 11″ (M3)"
        case "iPad15,5", "iPad15,6": "iPad Air 13″ (M3)"
        case "iPad15,7", "iPad15,8": "iPad (A16)"
        case "iPad16,1", "iPad16,2": "iPad mini (A17 Pro)"
        case "iPad16,3", "iPad16,4": "iPad Pro 11″ (M4)"
        case "iPad16,5", "iPad16,6": "iPad Pro 13″ (M4)"
        case "iPad14,8", "iPad14,9": "iPad Air 11″ (M2)"
        case "iPad14,10", "iPad14,11": "iPad Air 13″ (M2)"
        case "iPad14,5", "iPad14,6": "iPad Pro 12.9″ (6th generation)"
        case "iPad14,3", "iPad14,4": "iPad Pro 11″ (4th generation)"
        case "iPad13,18", "iPad13,19": "iPad (10th generation)"
        case "iPad13,16", "iPad13,17": "iPad Air (5th generation)"
        case "iPad12,1", "iPad12,2": "iPad (9th generation)"
        case "iPad14,1", "iPad14,2": "iPad mini (6th generation)"
        case "iPad13,8", "iPad13,9", "iPad13,10", "iPad13,11": "iPad Pro 12.9″ (5th generation)"
        case "iPad13,4", "iPad13,5", "iPad13,6", "iPad13,7": "iPad Pro 11″ (3rd generation)"
        case "iPad13,1", "iPad13,2": "iPad Air (4th generation)"
        case "iPad11,6", "iPad11,7": "iPad (8th generation)"
        case "iPad11,3", "iPad11,4": "iPad Air 10.5″"
        case "iPad11,1", "iPad11,2": "iPad mini (5th generation)"
        default: family
        }
    }
}
