// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NightWorker",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "NightWorkerCore", targets: ["NightWorkerCore"]),
        .library(name: "NightWorkerUI", targets: ["NightWorkerUI"]),
        .executable(name: "NightWorkerMenu", targets: ["NightWorkerMenu"]),
        .executable(name: "nightworker", targets: ["nightworker"]),
    ],
    targets: [
        .target(name: "NightWorkerCore"),
        .target(name: "NightWorkerUI", dependencies: ["NightWorkerCore"]),
        .executableTarget(name: "NightWorkerMenu", dependencies: ["NightWorkerUI"]),
        .executableTarget(name: "nightworker", dependencies: ["NightWorkerCore"]),
        // Checks that need no display. Run: swift run nwselftest (works without Xcode).
        .executableTarget(name: "nwselftest", dependencies: ["NightWorkerCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
