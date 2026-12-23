// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KehrwocheKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "KehrwocheKit", targets: ["KehrwocheKit"]),
        .executable(name: "kehrwoche-scan", targets: ["kehrwoche-scan"]),
    ],
    targets: [
        .target(name: "KehrwocheKit"),
        .executableTarget(name: "kehrwoche-scan", dependencies: ["KehrwocheKit"]),
        .testTarget(name: "KehrwocheKitTests", dependencies: ["KehrwocheKit"]),
    ]
)
