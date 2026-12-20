// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Horizon", platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "HorizonKit", targets: ["HorizonKit"])],
    targets: [
        .target(name: "HorizonKit", path: "Sources/Core"),
        .executableTarget(name: "HorizonMicrophone", dependencies: ["HorizonKit"], path: "Sources/Microphone"),
        .executableTarget(
            name: "Horizon", dependencies: ["HorizonKit"], path: "Sources/App", exclude: ["Assets.xcassets"]),
        .executableTarget(name: "HorizonBench", dependencies: ["HorizonKit"], path: "Sources/Bench"),
        .testTarget(name: "HorizonTests", dependencies: ["HorizonKit"], path: "Tests"),
    ])
