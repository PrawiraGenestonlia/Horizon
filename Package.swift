// swift-tools-version: 6.2
import Foundation
import PackageDescription

// Only a deliberately opted-in, directly installed Mac build links this experiment.
let phoneDisplay = ProcessInfo.processInfo.environment["HORIZON_LOCAL_DISPLAY"] == "1"

let sensors = ProcessInfo.processInfo.environment["HORIZON_LOCAL_SENSORS"] == "1"
var localDependencies: [Target.Dependency] = []
if phoneDisplay { localDependencies.append(.target(name: "LocalDisplay", condition: .when(platforms: [.macOS]))) }
if sensors { localDependencies.append(.target(name: "LocalSensors", condition: .when(platforms: [.macOS]))) }

// The companion and local/offline builds do not fetch or link the updater.
let updates = ProcessInfo.processInfo.environment["HORIZON_UPDATES"] == "1"
let updater: [Target] =
    updates
    ? [
        .binaryTarget(name: "Sparkle", path: ".build/verified-updater/Sparkle.xcframework")
    ] : []
let updateDependencies: [Target.Dependency] =
    updates ? [.target(name: "Sparkle", condition: .when(platforms: [.macOS]))] : []
let package = Package(
    name: "Horizon", platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "HorizonKit", targets: ["HorizonKit"]), .library(name: "PowerSupport", targets: ["PowerSupport"])],
    targets: updater + [
        .target(name: "LocalSensors", path: "Sources/LocalSensors"),
        .target(name: "LocalDisplay", path: "Sources/LocalDisplay", cSettings: [.unsafeFlags(["-fobjc-arc"])]),
        .target(
            name: "HorizonKit",
            dependencies: localDependencies,
            path: "Sources/Core",
            swiftSettings: (phoneDisplay ? [.define("HORIZON_LOCAL_DISPLAY", .when(platforms: [.macOS]))] : [])
                + (sensors ? [.define("HORIZON_LOCAL_SENSORS", .when(platforms: [.macOS]))] : [])),
        .target(name: "PowerSupport", path: "Sources/PowerSupport"),
        .executableTarget(name: "HorizonPower", dependencies: ["PowerSupport"], path: "Sources/PowerAgent"),
        .executableTarget(name: "HorizonMicrophone", dependencies: ["HorizonKit"], path: "Sources/Microphone"),
        .executableTarget(
            name: "Horizon", dependencies: ["HorizonKit", "PowerSupport"] + updateDependencies,
            path: "Sources/App",
            exclude: ["Assets.xcassets", "PrivacyInfo.xcprivacy"],
            swiftSettings: updates ? [.define("HORIZON_UPDATES", .when(platforms: [.macOS]))] : [],
            linkerSettings: updates
                ? [
                    .unsafeFlags(
                        ["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"],
                        .when(platforms: [.macOS]))
                ] : []),
        .executableTarget(name: "HorizonBench", dependencies: ["HorizonKit"], path: "Sources/Bench"),
        .testTarget(name: "HorizonTests", dependencies: ["HorizonKit", "PowerSupport"], path: "Tests"),
    ])
