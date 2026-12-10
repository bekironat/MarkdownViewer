import MarkdownCore
import SwiftUI

/// A whole Markdown document as a lazy column of blocks. Put it in a `ScrollView`.
///
/// Blocks are identified by their index and compared by value, so when the document grows
/// (see `MarkdownStream`) only blocks that changed are drawn again.
public struct MarkdownDocumentView: View {
    let document: MarkdownDocument
    var spacing: CGFloat?
    @Environment(\.markdownTheme) private var theme

    /// `spacing` overrides the theme's `blockSpacing`.
    public init(_ document: MarkdownDocument, spacing: CGFloat? = nil) {
        self.document = document
        self.spacing = spacing
    }

    public var body: some View {
        LazyVStack(alignment: .leading, spacing: spacing ?? theme.blockSpacing) {
            ForEach(Array(document.blocks.enumerated()), id: \.offset) { index, block in
                StableBlock(block: block)
                    .equatable()
                    .id(index)
            }
        }
    }
}

/// Markdown text that may still be growing, such as a reply streaming in from a server or
/// a model. Pass the full text so far on each update; only its unfinished end is parsed again.
///
/// ```swift
/// ScrollView { StreamingMarkdownView(text: reply) }
/// ```
///
/// Text that changes somewhere other than its end is parsed afresh, so it also works for
/// ordinary edits, just without the speed-up.
public struct StreamingMarkdownView: View {
    let text: String
    let options: MarkdownParser.Options
    var spacing: CGFloat?
    @State private var stream: MarkdownStream

    /// Shows `text`, which may still be arriving. `spacing` overrides the theme's `blockSpacing`.
    public init(text: String, options: MarkdownParser.Options = [], spacing: CGFloat? = nil) {
        self.text = text
        self.options = options
        self.spacing = spacing
        _stream = State(initialValue: MarkdownStream(text, options: options))
    }

    public var body: some View {
        MarkdownDocumentView(stream.document, spacing: spacing)
            .onChange(of: text) { _, newText in stream.update(to: newText) }
            .onChange(of: options) { _, newOptions in stream = MarkdownStream(text, options: newOptions) }
    }
}

/// A block that skips redrawing while its value is unchanged.
private struct StableBlock: View, Equatable {
    let block: MarkdownBlock

    var body: some View { BlockView(block: block) }
}
