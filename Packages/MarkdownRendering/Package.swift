// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MarkdownRendering",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MarkdownRendering", targets: ["MarkdownRendering"]),
    ],
    dependencies: [
        .package(path: "../MarkdownCore"),
    ],
    targets: [
        .target(name: "MarkdownRendering", dependencies: ["MarkdownCore"]),
        .testTarget(name: "MarkdownRenderingTests", dependencies: ["MarkdownRendering"],
                    exclude: ["__Snapshots__"]),
    ]
)
