// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Skydive",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "SkydiveCore", targets: ["SkydiveCore"]),
        .library(name: "SkydiveVision", targets: ["SkydiveVision"])
    ],
    targets: [
        .target(name: "SkydiveCore", path: "Sources/SkydiveCore"),
        .target(name: "SkydiveVision", dependencies: ["SkydiveCore"], path: "Sources/SkydiveVision"),
        .testTarget(name: "SkydiveCoreTests", dependencies: ["SkydiveCore"], path: "Tests/SkydiveCoreTests"),
        .testTarget(name: "SkydiveVisionTests", dependencies: ["SkydiveVision"], path: "Tests/SkydiveVisionTests")
    ]
)
