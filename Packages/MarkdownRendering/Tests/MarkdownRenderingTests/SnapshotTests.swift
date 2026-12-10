import AppKit
import CoreGraphics
import Foundation
import ImageIO
import MarkdownCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import MarkdownRendering

/// Draws Markdown off-screen and compares it with reference images in `__Snapshots__`, so a
/// change that alters how a block looks is caught.
///
/// The references are drawn on macOS with the fonts of the machine that recorded them, so they
/// are compared with a small tolerance for anti-aliasing. To record new references after an
/// intended change, run:
///
///     SNAPSHOT_RECORD=1 swift test --filter SnapshotTests
///
/// A missing reference is recorded too, and that run fails so it isn't mistaken for a pass.
@Suite("Snapshots")
@MainActor
struct SnapshotTests {
    @Test func headingsAndInlineText() throws {
        try check("headings", """
        # Heading one
        ## Heading two
        ### Heading three

        Text with **bold**, *italic*, ~~struck~~, `code`, [a link](https://example.com),
        ==highlight==, ++inserted++, x^2^, H<sub>2</sub>O and :rocket:.
        """)
    }

    @Test func lists() throws {
        try check("lists", """
        - First
        - Second
          1. Nested one
          2. Nested two
        - [x] Done
        - [ ] Not done

        3. Starts at three
        4. Four
        """)
    }

    @Test func quotesAndCallouts() throws {
        try check("quotes", """
        > A plain quote
        > over two lines.

        > [!NOTE]
        > Useful information.

        > [!WARNING]
        > Something to watch out for.
        """)
    }

    @Test func codeBlock() throws {
        try check("code", """
        ```swift
        struct Point {
            var x = 0, y = 0   // origin
            func moved(by d: Int) -> Point { Point(x: x + d, y: y + d) }
        }
        ```
        """)
    }

    @Test func table() throws {
        try check("table", """
        | Left | Center | Right |
        |:-----|:------:|------:|
        | a    | b      | 1     |
        | long cell text | **bold** | 22 |
        """)
    }

    @Test func admonitionsAndTabs() throws {
        try check("admonitions", """
        !!! tip "A tip"
            Body text.

        ??? example "Collapsed"
            Hidden.

        :::warning
        Careful.
        :::

        === "One"
            First tab.

        === "Two"
            Second tab.
        """)
    }

    @Test func definitionsDetailsAndFootnotes() throws {
        try check("definitions", """
        Term
        : Its definition.

        <details>
        <summary>More</summary>

        Hidden content.
        </details>

        A claim.[^1]

        [^1]: The source.
        """)
    }

    @Test func mathAndRule() throws {
        try check("math", """
        Inline $E = mc^2$ and a block:

        $$
        \\frac{a}{b} + \\sqrt{x_1^2 + x_2^2}
        $$

        ---
        """)
    }

    @Test func mermaidFlowchart() throws {
        try check("flowchart", """
        ```mermaid
        flowchart LR
            A[Start] --> B{Ready?}
            B -- yes --> C([Go])
            B -- no --> D[Wait] --> B
        ```
        """)
    }

    @Test func darkAppearance() throws {
        try check("dark", """
        ## Dark

        Text with `code` and a [link](https://example.com).

        ```python
        def hello(): return "hi"
        ```
        """, colorScheme: .dark)
    }

    @Test func serifTheme() throws {
        try check("serif", """
        # A serif heading

        Body text set in the serif theme, with *italic* and **bold**.
        """, theme: .serif)
    }

    // MARK: Helpers

    static let directory = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "__Snapshots__")
    static let width: CGFloat = 480

    private func check(_ name: String, _ markdown: String, colorScheme: ColorScheme = .light,
                       theme: MarkdownTheme = .default, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let view = MarkdownDocumentView(MarkdownParser.parse(markdown))
            .markdownTheme(theme)
            .padding(16)
            .frame(width: Self.width, alignment: .topLeading)
            .background(colorScheme == .dark ? Color.black : Color.white)
            .environment(\.colorScheme, colorScheme)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.locale, Locale(identifier: "en_US"))
        let image = try #require(Self.draw(view, dark: colorScheme == .dark), "the view didn't draw", sourceLocation: sourceLocation)

        let reference = Self.directory.appending(path: "\(name).png")
        let record = ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1"
        guard !record, FileManager.default.fileExists(atPath: reference.path()) else {
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            try Self.write(image, to: reference)
            Issue.record("Recorded snapshot \(name).png. Run the tests again to compare with it.", sourceLocation: sourceLocation)
            return
        }

        let expected = try #require(Self.read(reference), "couldn't read \(name).png", sourceLocation: sourceLocation)
        if let problem = Self.difference(image, expected) {
            let failure = FileManager.default.temporaryDirectory.appending(path: "\(name)-actual.png")
            try? Self.write(image, to: failure)
            Issue.record("\(name): \(problem). This run's image: \(failure.path())", sourceLocation: sourceLocation)
        }
    }

    /// Draws through AppKit rather than `ImageRenderer`, which leaves out scroll views and
    /// platform controls such as menus.
    static func draw(_ view: some View, dark: Bool, width: CGFloat = SnapshotTests.width) -> CGImage? {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.safeAreaRegions = []
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 3000), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = host
        // Lazy stacks settle their size over a couple of passes, so measure until it stops changing.
        var size = CGSize(width: width, height: 3000)
        for _ in 0..<5 {
            window.setContentSize(size)
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            let fitted = CGSize(width: width, height: ceil(host.fittingSize.height))
            if fitted == size { break }
            size = fitted
        }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    /// nil when the images match: same size, and under 0.02% of pixels differ by more than a little.
    static func difference(_ a: CGImage, _ b: CGImage) -> String? {
        guard a.width == b.width, a.height == b.height else {
            return "size \(a.width)×\(a.height) differs from the reference's \(b.width)×\(b.height)"
        }
        let pa = pixels(a), pb = pixels(b)
        var differing = 0
        for i in stride(from: 0, to: pa.count, by: 4) {
            let delta = (0..<4).map { abs(Int(pa[i + $0]) - Int(pb[i + $0])) }.max() ?? 0
            if delta > 16 { differing += 1 }
        }
        let fraction = Double(differing) / Double(a.width * a.height)
        return fraction <= 0.0002 ? nil : String(format: "%.2f%% of pixels differ", fraction * 100)
    }

    static func pixels(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return data
    }

    static func write(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func read(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
