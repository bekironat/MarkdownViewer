import MarkdownCore
import SwiftUI

/// A fenced code block handed to a custom renderer.
public struct MarkdownCodeBlock: Sendable, Hashable {
    /// The first word of the fence's info string, lowercased: `chart` for a fence opened with
    /// three backticks and `Chart title`.
    public var language: String
    /// The code inside the fence.
    public var code: String
}

/// Views the host app supplies in place of the built-in ones. Set them with
/// `markdownCodeBlockRenderer(for:content:)` and `markdownBlockRenderer(_:)`; they reach every block
/// below, including blocks inside lists, quotes and `<details>`.
public struct MarkdownRenderers: Sendable {
    /// Draws a code block of a registered language.
    public typealias CodeRenderer = @MainActor @Sendable (MarkdownCodeBlock) -> AnyView
    /// Draws any block, or returns nil to pass it on.
    public typealias BlockRenderer = @MainActor @Sendable (MarkdownBlock) -> AnyView?

    /// Lowercased language → renderer.
    var codeBlocks: [String: CodeRenderer] = [:]
    /// Tried innermost first; the first that returns a view wins.
    var blocks: [BlockRenderer] = []

    /// Creates a set with no renderers.
    public init() {}

    /// Whether no renderers are set, so every block is drawn the built-in way.
    public var isEmpty: Bool { codeBlocks.isEmpty && blocks.isEmpty }

    /// The host's view for `block`, or nil to draw it the built-in way.
    @MainActor public func view(for block: MarkdownBlock) -> AnyView? {
        for render in blocks.reversed() {
            if let view = render(block) { return view }
        }
        if case .codeBlock(let language?, let code) = block, let render = codeBlocks[language] {
            return render(MarkdownCodeBlock(language: language, code: code))
        }
        return nil
    }

    /// Draws code blocks of `languages` (matched case-insensitively) with `render`, replacing any
    /// renderer already set for them.
    public mutating func setCodeRenderer(for languages: [String], _ render: @escaping CodeRenderer) {
        for language in languages { codeBlocks[language.lowercased()] = render }
    }

    /// Adds a renderer that is tried before the ones already added.
    public mutating func addBlockRenderer(_ render: @escaping BlockRenderer) {
        blocks.append(render)
    }
}

extension EnvironmentValues {
    /// The custom renderers for Markdown views below. Set them with
    /// `markdownCodeBlockRenderer(for:content:)` and `markdownBlockRenderer(_:)`.
    @Entry public var markdownRenderers = MarkdownRenderers()
}

extension View {
    /// Draws fenced code blocks in these languages with your own view, for example a chart from the
    /// data in a `chart` fence. Languages match case-insensitively; a renderer set closer to the
    /// Markdown replaces one set further out, including the built-in `mermaid` and `math`.
    ///
    /// ```swift
    /// MarkdownDocumentView(document)
    ///     .markdownCodeBlockRenderer(for: "chart") { block in ChartView(csv: block.code) }
    /// ```
    public func markdownCodeBlockRenderer<Content: View>(
        for languages: String...,
        @ViewBuilder content render: @escaping @MainActor @Sendable (MarkdownCodeBlock) -> Content
    ) -> some View {
        transformEnvironment(\.markdownRenderers) { renderers in
            renderers.setCodeRenderer(for: languages) { AnyView(render($0)) }
        }
    }

    /// Lets you replace how any block is drawn. Return nil to keep the built-in view; use
    /// `DefaultBlockView` inside your view to wrap the built-in one.
    ///
    /// ```swift
    /// .markdownBlockRenderer { block in
    ///     guard case .table = block else { return nil }
    ///     return AnyView(ScrollView(.horizontal) { DefaultBlockView(block: block) })
    /// }
    /// ```
    public func markdownBlockRenderer(_ render: @escaping MarkdownRenderers.BlockRenderer) -> some View {
        transformEnvironment(\.markdownRenderers) { $0.addBlockRenderer(render) }
    }
}

/// A block drawn the built-in way, skipping block renderers for this block (blocks inside it
/// still use them). For wrapping the default view inside a `markdownBlockRenderer`.
public struct DefaultBlockView: View {
    let block: MarkdownBlock
    var depth: Int

    /// Draws `block` the built-in way. `depth` is how deeply it is nested in lists and quotes.
    public init(block: MarkdownBlock, depth: Int = 0) {
        self.block = block
        self.depth = depth
    }

    public var body: some View {
        BlockView(block: block, depth: depth, usesCustomRenderers: false)
    }
}
