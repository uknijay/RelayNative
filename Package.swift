// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "RelayNative", platforms: [.macOS(.v13)], products: [
    .library(name: "RelayCore", targets: ["RelayCore"]),
    .executable(name: "RelayNative", targets: ["RelayNative"])
], targets: [
    .target(name: "RelayCore"),
    .executableTarget(name: "RelayNative", dependencies: ["RelayCore"]),
    .testTarget(name: "RelayCoreTests", dependencies: ["RelayCore"])
])
