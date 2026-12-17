// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Kare",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Kare", dependencies: [.product(name: "ContestKit", package: "Shared")], path: "Sources/Kare")]
)
