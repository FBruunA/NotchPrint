// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Vignelli",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../Shared")],
    targets: [.executableTarget(name: "Vignelli", dependencies: [.product(name: "ContestKit", package: "Shared")])]
)
