// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "ContestKit",
    platforms: [.macOS(.v13)],
    products: [.library(name: "ContestKit", targets: ["ContestKit"])],
    targets: [.target(name: "ContestKit", resources: [.copy("Resources/camera.jpg")])]
)
