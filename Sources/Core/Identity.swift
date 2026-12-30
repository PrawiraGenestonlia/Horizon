import CryptoKit
import Foundation
import Network
import Security

// Only Security.framework and CryptoKit handle keys, signatures and TLS.
// Fixed X.509 fields describe a self-issued endpoint. Trust is a full, manually
// verified leaf fingerprint, never the issuer name or system CA list.
public struct DeviceIdentity: @unchecked Sendable {
    let identity: SecIdentity
    public let fingerprint: String

    public static func temporary() throws -> Self { try Self(key: P256.Signing.PrivateKey()) }

    public static func local() throws -> Self {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Bundle.main.bundleIdentifier ?? "org.example.Horizon", kSecAttrAccount: "identity-v1",
            kSecAttrSynchronizable: false,
        ]
        var read = query
        read[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &item)
        if status == errSecItemNotFound {
            let key = P256.Signing.PrivateKey()
            let device = try Self(key: key)
            var write = query
            write[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            write[kSecValueData] = device.record
            try check(SecItemAdd(write as CFDictionary, nil), "Save local identity")
            return device
        }
        try check(status, "Read local identity")
        guard let bytes = item as? Data, bytes.count > 32 else { throw Failure.invalid("Incomplete identity") }
        return try Self(
            key: P256.Signing.PrivateKey(rawRepresentation: bytes.prefix(32)), der: Data(bytes.dropFirst(32)))
    }

    private let record: Data
    private init(key: P256.Signing.PrivateKey, der: Data? = nil) throws {
        let encoded = try der ?? Self.certificate(key)
        guard let cert = SecCertificateCreateWithData(nil, encoded as CFData),
            let privateKey = SecKeyCreateWithData(
                key.x963Representation as CFData,
                [
                    kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
                    kSecAttrKeyClass: kSecAttrKeyClassPrivate,
                ] as CFDictionary, nil),
            let identity = SecIdentityCreate(nil, cert, privateKey)
        else { throw Failure.invalid("Device identity unavailable") }
        self.identity = identity
        fingerprint = Self.pin(cert)
        record = key.rawRepresentation + encoded
    }
    static func pin(_ cert: SecCertificate) -> String {
        SHA256.hash(data: SecCertificateCopyData(cert) as Data).map { String(format: "%02X", $0) }.joined()
    }

    private static func certificate(_ key: P256.Signing.PrivateKey) throws -> Data {
        // DER builder for these constant-size fields only. No peer data enters it.
        func field(_ tag: UInt8, _ data: Data) -> Data {
            let length = data.count
            precondition(length < 65536)
            let bytes: [UInt8] =
                length < 128
                ? [UInt8(length)]
                : length < 256 ? [129, UInt8(length)] : [130, UInt8(length >> 8), UInt8(length & 255)]
            return Data([tag] + bytes) + data
        }
        func seq(_ parts: Data...) -> Data { field(48, parts.reduce(Data(), +)) }
        let sig = seq(field(6, Data([42, 134, 72, 206, 61, 4, 3, 2])))
        let name = seq(field(49, seq(field(6, Data([85, 4, 3])), field(12, Data("Horizon".utf8)))))
        let dates = seq(field(23, Data("260101000000Z".utf8)), field(23, Data("360101000000Z".utf8)))
        let algorithm = seq(
            field(6, Data([42, 134, 72, 206, 61, 2, 1])), field(6, Data([42, 134, 72, 206, 61, 3, 1, 7])))
        let publicKey = key.publicKey.x963Representation
        let spki = seq(algorithm, field(3, Data([0]) + publicKey))
        let serial = field(2, Data([1]) + Data(SHA256.hash(data: publicKey).prefix(15)))
        let body = seq(Data([160, 3, 2, 1, 2]), serial, sig, name, dates, name, spki)
        let signature = try key.signature(for: body).derRepresentation
        return seq(body, sig, field(3, Data([0]) + signature))
    }

    func parameters(peer: String, queue: DispatchQueue, quic: Bool = false) throws -> NWParameters {
        guard peer.count == 64, peer.allSatisfy({ $0.isHexDigit }), peer != fingerprint,
            let local = sec_identity_create(identity)
        else { throw Failure.invalid("Check the other device’s full fingerprint.") }
        let tls = NWProtocolTLS.Options()
        let direct = NWProtocolQUIC.Options(alpn: ["horizon-direct-v1"])
        let options = quic ? direct.securityProtocolOptions : tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_local_identity(options, local)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_verify_block(
            options,
            { _, trust, complete in
                let chain =
                    SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue())
                    as? [SecCertificate]
                guard let leaf = chain?.first,
                    let start = SecCertificateCopyNotValidBeforeDate(leaf) as Date?,
                    let end = SecCertificateCopyNotValidAfterDate(leaf) as Date?,
                    start <= Date(), Date() < end
                else {
                    complete(false)
                    return
                }
                complete(Self.pin(leaf) == peer)
            }, queue)
        if quic {
            direct.direction = .bidirectional
            direct.initialMaxStreamsBidirectional = 4
            direct.initialMaxStreamsUnidirectional = 0
            direct.initialMaxData = 16 * 1024 * 1024
            direct.initialMaxStreamDataBidirectionalLocal = 8 * 1024 * 1024
            direct.initialMaxStreamDataBidirectionalRemote = 8 * 1024 * 1024
            // An authenticated phone can park the streams for five minutes.
            // Setup and unpaused sessions retain their shorter application deadlines.
            direct.idleTimeout = 310_000
            let parameters = NWParameters(quic: direct)
            parameters.preferNoProxies = true
            return parameters
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.preferNoProxies = true
        return parameters
    }
}
