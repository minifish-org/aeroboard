// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AeroBoard",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "AeroBoardCore"),
        .testTarget(name: "AeroBoardCoreTests", dependencies: ["AeroBoardCore"]),
    ]
)
