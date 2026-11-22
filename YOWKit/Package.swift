// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YOWKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [.library(name: "YOWKit", targets: ["YOWKit"])],
    targets: [
        .target(name: "YOWKit"),
        .testTarget(name: "YOWKitTests", dependencies: ["YOWKit"]),
    ]
)
