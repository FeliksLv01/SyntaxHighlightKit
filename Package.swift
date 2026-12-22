// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SyntaxHighlightKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "SyntaxHighlightKit", targets: ["SyntaxHighlightKit"])],
    targets: [
        .target(name: "SyntaxHighlightKit", resources: [.copy("Grammars")]),
        .testTarget(name: "SyntaxHighlightKitTests", dependencies: ["SyntaxHighlightKit"], resources: [.copy("Baselines.json")])
    ]
)
