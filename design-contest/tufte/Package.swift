// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Tufte",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Tufte", dependencies: [.product(name: "ContestKit", package: "Shared")])]
)
