// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Bass",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Bass", dependencies: [.product(name: "ContestKit", package: "Shared")])]
)
