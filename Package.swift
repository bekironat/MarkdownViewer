// swift-tools-version: 6.0
// The libraries behind Markdown Viewer, so other apps can add this repository with Swift Package
// Manager and pin a version. The app itself is built from MarkdownViewer.xcodeproj, which uses
// the packages in Packages/ directly.
import PackageDescription

let package = Package(
    name: "MarkdownViewer",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
        .library(name: "MarkdownRendering", targets: ["MarkdownRendering"]),
    ],
    targets: [
        .target(name: "MarkdownCore", path: "Packages/MarkdownCore/Sources/MarkdownCore"),
        .target(name: "MarkdownRendering", dependencies: ["MarkdownCore"],
                path: "Packages/MarkdownRendering/Sources/MarkdownRendering"),
        .testTarget(name: "MarkdownCoreTests", dependencies: ["MarkdownCore"],
                    path: "Packages/MarkdownCore/Tests/MarkdownCoreTests",
                    exclude: ["Spec"]),
        .testTarget(name: "MarkdownRenderingTests", dependencies: ["MarkdownRendering"],
                    path: "Packages/MarkdownRendering/Tests/MarkdownRenderingTests",
                    exclude: ["__Snapshots__"]),
    ]
)
