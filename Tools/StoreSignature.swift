// Read the effective entitlements, including DER-only iPhone signatures.
// Output goes directly to store_check.py. Do not save the identifiers in logs.
import Foundation
import Security

guard CommandLine.arguments.count == 2 else { exit(2) }
let path = URL(filePath: CommandLine.arguments[1]) as CFURL
var code: SecStaticCode?
var report: CFDictionary?
guard SecStaticCodeCreateWithPath(path, [], &code) == errSecSuccess, let code,
    SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &report) == errSecSuccess,
    let values = report as? [String: Any],
    let rights = values[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
else { exit(1) }
let certificates = values[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
let label = certificates.first.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? ""
let signed = label.hasPrefix("Apple Distribution:") || label.hasPrefix("3rd Party Mac Developer Application:")
let result: [String: Any] = [
    "distribution": signed, "team": values[kSecCodeInfoTeamIdentifier as String] as? String ?? "",
    "certificate": certificates.first.map { SecCertificateCopyData($0) as Data } ?? Data(),
    "entitlements": rights,
]
FileHandle.standardOutput.write(
    try PropertyListSerialization.data(fromPropertyList: result, format: .xml, options: 0))
