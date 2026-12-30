// Provision a deployment-specific service credential outside the application.
// Print a public verification key or one expiring pilot enrollment record.
// Upload is intentionally separate. Never provision a key in a client bundle.
import CryptoKit
import Darwin
import Foundation

let options = Set(CommandLine.arguments.dropFirst(2))
guard CommandLine.arguments.count >= 2, !CommandLine.arguments[1].hasPrefix("-"),
    options == [] || options == ["--register-pilot"] || options == ["--register-pilot", "--task-alerts"]
else {
    FileHandle.standardError.write(
        Data("Usage: bridge-key.swift directory [--register-pilot [--task-alerts]]\n".utf8))
    exit(2)
}
let directory = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let file = directory.appending(path: ".env")
umask(0o077)
try FileManager.default.createDirectory(
    at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
if !FileManager.default.fileExists(atPath: file.path) {
    let key = P256.Signing.PrivateKey()
    try Data(("BRIDGE_SIGNING_KEY=" + key.rawRepresentation.base64EncodedString()).utf8).write(
        to: file, options: .withoutOverwriting)
}
let contents = try String(contentsOf: file, encoding: .utf8)
guard contents.hasPrefix("BRIDGE_SIGNING_KEY="),
    let raw = Data(base64Encoded: String(contents.dropFirst("BRIDGE_SIGNING_KEY=".count)))
else { exit(1) }
let key = try P256.Signing.PrivateKey(rawRepresentation: raw)
let publicKey = key.publicKey.x963Representation
if options.contains("--register-pilot") {
    let digest = Data(SHA256.hash(data: publicKey))
    let id = "host-v1:" + digest.map { String(format: "%02x", $0) }.joined()
    let now = Int(Date().timeIntervalSince1970)
    let end = now + 14 * 86_400
    let record: [String: Any] = [
        "v": 1, "enabled": true, "from": now, "until": end, "wait": true, "bridge": true,
        "alert": options.contains("--task-alerts"),
    ]
    let value = try JSONSerialization.data(withJSONObject: record, options: .sortedKeys)
    let enrollment: [String: Any] = [
        "key": id, "value": String(decoding: value, as: UTF8.self), "expiration": end,
    ]
    let data = try JSONSerialization.data(withJSONObject: [enrollment], options: .sortedKeys)
    let marker = try JSONSerialization.data(
        withJSONObject: [
            "fingerprint": digest.base64EncodedString(), "until": end, "alert": options.contains("--task-alerts"),
        ], options: .sortedKeys)
    try marker.write(to: directory.appending(path: "registration"), options: .atomic)
    print(String(decoding: data, as: UTF8.self))
} else {
    print(publicKey.base64EncodedString())
}
