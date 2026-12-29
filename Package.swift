// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "FX3Director", platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "FX3Director", path: "Sources/FX3Director")])
