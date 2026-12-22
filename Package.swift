// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NativeHighlight",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "NativeHighlight", targets: ["NativeHighlight"])],
    targets: [
        .target(name: "NativeHighlight", resources: [.copy("Grammars")]),
        .testTarget(name: "NativeHighlightTests", dependencies: ["NativeHighlight"], resources: [.copy("Baselines.json")])
    ]
)
