import CryptoKit
import Foundation
import LocalAuthentication
import Security

#if SWIFT_PACKAGE
    import HorizonKit
#endif

/// One non-exportable signing key per saved Mac. The Keychain holds the
/// Secure Enclave's wrapped representation. Each signature needs biometrics.
enum BiometricAccess {
    static var title: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return nil
        }
    }
    private static func query(_ tag: String, legacy: Bool = false) -> [CFString: Any] {
        var attributes: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: tag,
            kSecAttrService: (Bundle.main.bundleIdentifier ?? "Horizon")
                + (legacy ? ".biometric-grant.v1" : ".signing.v2"),
            kSecAttrSynchronizable: false,
        ]
        #if os(macOS)
            attributes[kSecUseDataProtectionKeychain] = true
        #endif
        return attributes
    }
    private static func erase(_ tag: String, legacy: Bool) -> Bool {
        let result = SecItemDelete(query(tag, legacy: legacy) as CFDictionary)
        return result == errSecSuccess || result == errSecItemNotFound
    }
    static func remove(_ tag: String) -> Bool {
        UserDefaults.standard.removeObject(forKey: "unlock." + tag)
        #if os(iOS)
            let removedPassword = MacLoginKeychain.remove(tag)
        #else
            let removedPassword = true
        #endif
        let removedKey = erase(tag, legacy: false)
        return erase(tag, legacy: true) && removedKey && removedPassword
    }

    fileprivate typealias SigningKey = SecureEnclave.P256.Signing.PrivateKey
    fileprivate static func load(_ tag: String, context: LAContext? = nil) throws -> SigningKey? {
        var request = query(tag)
        request[kSecReturnData] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data else { throw CancellationError() }
        return try SigningKey(dataRepresentation: bytes, authenticationContext: context)
    }

    static func prepare(_ tag: String) throws -> Data {
        guard SecureEnclave.isAvailable, title != nil else { throw CancellationError() }
        _ = erase(tag, legacy: true)
        UserDefaults.standard.removeObject(forKey: "unlock." + tag)
        if let existing = try load(tag) { return existing.publicKey.x963Representation }
        guard
            let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, [.privateKeyUsage, .biometryCurrentSet], nil)
        else { throw CancellationError() }
        let key = try SigningKey(accessControl: access)
        var record = query(tag)
        record[kSecAttrAccessible] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        record[kSecValueData] = key.dataRepresentation
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw CancellationError() }
        return key.publicKey.x963Representation
    }

    @concurrent static func sign(
        _ challenge: Data, tag: String, statusOnly: Bool = false, power: PowerAction? = nil
    ) async throws -> Data {
        let context = LAContext()
        defer { context.invalidate() }
        context.localizedFallbackTitle = ""
        context.touchIDAuthenticationAllowableReuseDuration = 0
        guard let key = try load(tag, context: context),
            try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: power.map { "Confirm " + $0.label + " on your paired Mac." }
                    ?? (statusOnly
                        ? "Monitor your Mac’s health without opening the desktop."
                        : "Connect to your paired Mac.")
            )
        else { throw CancellationError() }
        try Task.checkCancellation()
        context.interactionNotAllowed = true
        return try key.signature(for: challenge).rawRepresentation
    }
}

/// A password is optional and remains separate from device trust. The marker
/// is only a UI hint, never proof that the secret still exists or can be read.
enum MacLoginKeychain {
    private static func query(_ tag: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: tag,
            kSecAttrService: (Bundle.main.bundleIdentifier ?? "Horizon") + ".mac-login.v1",
            kSecAttrSynchronizable: false,
        ]
    }

    static func hasSaved(_ tag: String) -> Bool {
        UserDefaults.standard.bool(forKey: "loginSaved." + tag)
    }

    static func remove(_ tag: String) -> Bool {
        let code = SecItemDelete(query(tag) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { return false }
        UserDefaults.standard.removeObject(forKey: "loginSaved." + tag)
        return true
    }

    fileprivate static func store(_ envelope: Data, tag: String, binding: Data) -> Bool {
        guard
            let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil),
            remove(tag)
        else { return false }
        var record = query(tag)
        record[kSecAttrAccessControl] = access
        record[kSecAttrGeneric] = binding
        record[kSecValueData] = envelope
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { return false }
        UserDefaults.standard.set(true, forKey: "loginSaved." + tag)
        return true
    }

    fileprivate static func read(_ tag: String, binding: Data, context: LAContext) throws -> Data {
        var record = query(tag)
        record[kSecUseAuthenticationContext] = context
        record[kSecReturnAttributes] = true
        record[kSecReturnData] = true
        record[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(record as CFDictionary, &result)
        guard status == errSecSuccess, let item = result as? [CFString: Any],
            item[kSecAttrGeneric] as? Data == binding,
            let value = item[kSecValueData] as? Data, value.count == MacUnlock.length
        else { throw DesktopApproval.LoginUnavailable() }
        return value
    }
}

/// One explicit user gesture, two distinct proofs. The Mac still issues and
/// validates a separate challenge for the desktop. No general-purpose cache.
actor DesktopApproval {
    struct LoginUnavailable: Error {}
    private let context = LAContext()
    private let tag: String
    private let pair: PairSecret
    private var pending: Data?
    private var binding: Data?
    private var consent = DesktopConsent(openDesktop: false)
    private var verified = false
    private var started = false
    private var cancelled = false

    init(tag: String, pair: PairSecret) {
        self.tag = tag
        self.pair = pair
    }

    nonisolated func cancel() { Task { await invalidate() } }

    private func invalidate() {
        cancelled = true
        pending = nil
        context.invalidate()
    }

    func authorize(nonce: Data, entered: Data?, save: Bool, connect: Bool) async throws -> (Data, Data) {
        guard !started, !cancelled, pair.isStored else { throw CancellationError() }
        started = true
        context.localizedFallbackTitle = ""
        context.touchIDAuthenticationAllowableReuseDuration = 0
        guard let key = try BiometricAccess.load(tag, context: context),
            let binding = pair.unlockBinding(for: key.publicKey.x963Representation),
            try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: connect
                    ? "Unlock your paired Mac and open its desktop." : "Unlock your paired Mac once.")
        else { throw CancellationError() }
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        context.interactionNotAllowed = true
        let envelope = try entered ?? MacLoginKeychain.read(tag, binding: binding, context: context)
        let signature = try key.signature(for: MacUnlock.challenge(nonce: nonce, envelope: envelope))
        self.binding = binding
        if save { pending = entered }
        consent = DesktopConsent(openDesktop: connect)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            await self?.invalidate()
        }
        return (envelope, signature.rawRepresentation)
    }

    /// Only called on a timely positive Monitor observation after submission.
    func confirm() -> Bool {
        guard !cancelled, !verified, let binding else { return false }
        verified = true
        defer { pending = nil }
        guard let pending else { return true }
        return MacLoginKeychain.store(pending, tag: tag, binding: binding)
    }

    func desktopProof(_ challenge: Data, tag: String, pair: PairSecret) throws -> Data {
        defer { invalidate() }
        guard !cancelled,
            consent.consume(verified: verified, sameDevice: self.tag == tag && self.pair.matches(pair)),
            let key = try BiometricAccess.load(tag, context: context),
            binding == pair.unlockBinding(for: key.publicKey.x963Representation)
        else { throw CancellationError() }
        return try key.signature(for: challenge).rawRepresentation
    }
}
