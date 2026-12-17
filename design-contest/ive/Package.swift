// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Ive",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Ive", dependencies: [.product(name: "ContestKit", package: "Shared")])]
)
