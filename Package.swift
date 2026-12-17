// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchPrint",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "NotchPrint", targets: ["NotchPrint"]),
        .executable(name: "StressTest", targets: ["StressTest"]),
    ],
    targets: [
        .target(name: "NotchCore"),
        .executableTarget(name: "NotchPrint", dependencies: ["NotchCore"]),
        .executableTarget(name: "StressTest", dependencies: ["NotchCore"]),
    ]
)
