#if os(iOS)
    import Foundation
    import Security
    import WidgetKit
    #if SWIFT_PACKAGE && !HORIZON_WIDGET
        import HorizonKit
    #endif

    /// Shared with the widget, never stored alongside a pairing. No host address,
    /// screen, app name, prompt, command, credentials or capability is included.
    struct PhoneSummary: Codable, Sendable {
        static let kind = "HorizonHealth"
        let name: String
        let measured: Date
        let cpu, memory, degrees: Int?
        let warning: Bool
        let task: String?
        // Identifies only the two saved copies of this one observation.
        var readingID: UUID? = UUID()
        var expiry: Date { measured.addingTimeInterval(86400) }

        private static func query(_ id: String) -> [String: Any]? {
            guard let group = Bundle.main.object(forInfoDictionaryKey: "HorizonHealthGroup") as? String,
                !group.isEmpty, !group.hasPrefix("."), !group.contains("$")
            else { return nil }
            return [
                kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
                kSecAttrService as String: kind, kSecAttrAccount as String: id,
                kSecAttrSynchronizable as String: false,
            ]
        }
        static func read(_ id: String = "latest", now: Date = Date()) -> Self? {
            guard var q = query(id) else { return nil }
            q[kSecReturnData as String] = true
            var output: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &output) == errSecSuccess,
                let data = output as? Data, let value = try? JSONDecoder().decode(Self.self, from: data)
            else { return nil }
            guard value.measured <= now, value.expiry > now else {
                remove(id)
                return nil
            }
            return value
        }
        static func remove(_ id: String) {
            guard let q = query(id) else { return }
            SecItemDelete(q as CFDictionary)
        }
        #if !HORIZON_WIDGET
            func save(_ id: String) -> Bool {
                guard let q = Self.query(id), let data = try? JSONEncoder().encode(self) else { return false }
                var fields: [String: Any] = [
                    kSecValueData as String: data,
                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                ]
                let status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
                if status == errSecSuccess { return true }
                guard status == errSecItemNotFound else { return false }
                fields.merge(q) { _, new in new }
                return SecItemAdd(fields as CFDictionary, nil) == errSecSuccess
            }
            static func clear(_ id: String? = nil) {
                if let id {
                    let clearLatest = MonitorEvidence.clearWidget(
                        scoped: read(id)?.readingID, latest: read()?.readingID)
                    remove(id)
                    guard clearLatest else { return }
                    remove("latest")
                } else if var q = query("latest") {
                    q.removeValue(forKey: kSecAttrAccount as String)
                    SecItemDelete(q as CFDictionary)
                }
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
            }
        #endif
    }
#endif
