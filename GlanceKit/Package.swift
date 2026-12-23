// swift-tools-version:5.9
// Data models and formatting for the app. No SwiftUI here, so it builds and tests on Linux too.
import PackageDescription

let package = Package(
    name: "GlanceKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "GlanceKit", targets: ["GlanceKit"])],
    targets: [
        .target(name: "GlanceKit"),
        .testTarget(name: "GlanceKitTests", dependencies: ["GlanceKit"]),
    ]
)
