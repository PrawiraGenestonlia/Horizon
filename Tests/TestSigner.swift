import CryptoKit
import Foundation

@testable import HorizonKit

// Software fixtures exercise the wire protocol on CI without prompting a person.
enum TestSigner {
    static func key(_ label: String) throws -> P256.Signing.PrivateKey {
        try P256.Signing.PrivateKey(rawRepresentation: Data(SHA256.hash(data: Data(label.utf8))))
    }
    static func publicKey(_ label: String) throws -> Data { try key(label).publicKey.x963Representation }
    static func proof(_ label: String, salt: Data, ticket: Data) throws -> Data {
        try key(label).signature(for: RemoteStandby.challenge(ticket, salt: salt)).rawRepresentation
    }
}

extension PrivateSession {
    func answerFixture(_ label: String) throws {
        guard let unlockChallenge else { throw Failure.invalid("Missing biometric challenge") }
        submitSignature(
            try TestSigner.key(label).signature(for: unlockChallenge).rawRepresentation, challenge: unlockChallenge
        )
    }
}
