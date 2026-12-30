// The only local installation is the signed Xcode development host.
// Store installations and their updates belong to the Mac App Store.
import AppKit
import Darwin
import Foundation
import Security

struct InstallError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func run(_ executable: String, _ arguments: [String]) throws -> String {
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    task.standardOutput = pipe
    task.standardError = pipe
    try task.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else {
        throw InstallError("Failed \(executable). Check the app signature and folder permissions.")
    }
    return String(decoding: output, as: UTF8.self)
}

let name = "Horizon Development"
let package = name + ".app"
let products = ".build/AppleStoreCatalog/Build/Products/Release"

func setting(_ key: String) throws -> String {
    let value = try run("/usr/bin/env", ["python3", "-B", "Tools/config.py", "--get", key])
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw InstallError("Configure the registered Mac app and team first.") }
    return value
}

func verify(_ url: URL, id: String, team: String) throws -> Int {
    let contents = url.appendingPathComponent("Contents")
    let file = FileManager.default
    guard url.lastPathComponent == package, !url.isSymbolicLink,
        let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
        info["CFBundleIdentifier"] as? String == id,
        info["CFBundleName"] as? String == name, info["CFBundleDisplayName"] as? String == name,
        info["CFBundleExecutable"] as? String == "Horizon", info["HorizonStoreHost"] as? Bool == true,
        let version = info["CFBundleVersion"] as? String, let build = Int(version),
        file.fileExists(atPath: contents.appendingPathComponent("embedded.provisionprofile").path),
        !file.fileExists(atPath: contents.appendingPathComponent("_MASReceipt").path),
        !file.fileExists(atPath: contents.appendingPathComponent("PlugIns").path)
    else {
        throw InstallError(
            "Expected a registered Horizon Development build without a Store receipt or test bundle.")
    }
    let requirement =
        "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        + " and certificate leaf[field.1.2.840.113635.100.6.1.12] exists"
    _ = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + requirement, url.path])
    var code: SecStaticCode?
    var signing: CFDictionary?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &signing)
            == errSecSuccess,
        let signed = signing as? [String: Any],
        let rights = signed[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
        rights["com.apple.security.app-sandbox"] as? Bool == true,
        rights["com.apple.developer.team-identifier"] as? String == team
    else { throw InstallError("Check the Xcode team and Mac App Sandbox.") }
    return build
}

extension URL {
    var isSymbolicLink: Bool {
        (try? resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != false
    }
}

func install() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.isEmpty || args == ["--quit-running"] || args == ["--check-only"] else {
        throw InstallError("Use swift Tools/install-mac.swift [--quit-running | --check-only] after Tools/mac.sh.")
    }
    let file = FileManager.default
    let source = URL(fileURLWithPath: products, isDirectory: true).appendingPathComponent(
        package, isDirectory: true)
    let parent = file.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    let target = parent.appendingPathComponent(package, isDirectory: true)
    let id = try setting("HORIZON_STORE_MAC_ID")
    let team = try setting("HORIZON_TEAM")
    guard id != (try setting("HORIZON_MAC_ID")), !id.hasPrefix("org.example.") else {
        throw InstallError("Use the registered Store identifier.")
    }
    let build = try verify(source, id: id, team: team)
    let replacing = file.fileExists(atPath: target.path)
    if replacing, try verify(target, id: id, team: team) > build {
        throw InstallError("Refusing to downgrade Horizon Development.")
    }
    if args == ["--check-only"] {
        print("Verified Horizon Development build \(build). Nothing installed.")
        return
    }
    try file.createDirectory(at: parent, withIntermediateDirectories: true)
    guard !parent.isSymbolicLink, parent.resolvingSymlinksInPath() == parent.standardizedFileURL else {
        throw InstallError("Use a local Applications folder in your home directory.")
    }
    let legacy = parent.appendingPathComponent("Horizon Store Test.app")
    guard !file.fileExists(atPath: legacy.path) else {
        throw InstallError(
            "Move the previous Horizon Store Test app to the Trash before installing its replacement.")
    }
    let matches = NSRunningApplication.runningApplications(withBundleIdentifier: id)
    guard matches.allSatisfy({ $0.bundleURL?.standardizedFileURL == target.standardizedFileURL }),
        matches.isEmpty || args == ["--quit-running"]
    else {
        throw InstallError(
            "Quit the running Mac host first. The installer won’t close another copy or the App Store app.")
    }
    let staging = parent.appendingPathComponent(".Horizon-install-\(UUID())", isDirectory: true)
    try file.createDirectory(
        at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var keep = false
    defer { if !keep { try? file.removeItem(at: staging) } }
    let staged = staging.appendingPathComponent(package, isDirectory: true)
    try file.copyItem(at: source, to: staged)
    guard try verify(staged, id: id, team: team) == build else { throw InstallError("Staged copy changed.") }
    for app in matches {
        guard app.terminate() else { throw InstallError("Couldn’t quit the running development app.") }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while !app.isTerminated && ContinuousClock.now < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        guard app.isTerminated else { throw InstallError("Horizon Development is still running.") }
    }
    let flag = replacing ? RENAME_SWAP : RENAME_EXCL
    guard renamex_np(staged.path, target.path, UInt32(flag)) == 0 else {
        throw InstallError("Couldn’t install Horizon Development in your Applications folder.")
    }
    do {
        _ = try run("/usr/bin/open", [target.path])
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        var stableSince: ContinuousClock.Instant?
        repeat {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            if let app = running.first(where: { $0.bundleURL?.standardizedFileURL == target.standardizedFileURL }),
                app.isFinishedLaunching && !app.isTerminated
            {
                if let since = stableSince, ContinuousClock.now - since >= .seconds(4) {
                    print("Installed Horizon Development build \(build) in ~/Applications.")
                    return
                }
                if stableSince == nil { stableSince = .now }
            } else {
                stableSince = nil
            }
        } while ContinuousClock.now < deadline
        throw InstallError("Couldn’t verify the development launch.")
    } catch {
        if replacing {
            if renamex_np(staged.path, target.path, UInt32(RENAME_SWAP)) == 0 {
                print("Restored the previous development build.")
                if !matches.isEmpty { _ = try? run("/usr/bin/open", [target.path]) }
            } else {
                keep = true
                print("Prior development copy retained at \(staged.path)")
            }
        }
        throw error
    }
}
do { try install() } catch {
    print("Horizon installation stopped. \(error)")
    exit(1)
}
