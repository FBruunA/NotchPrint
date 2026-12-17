// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Rams",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Rams", dependencies: [.product(name: "ContestKit", package: "Shared")])]
)
