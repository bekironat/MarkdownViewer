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
    @State private var parser = StreamParser()

    /// Shows `text`, which may still be arriving. `spacing` overrides the theme's `blockSpacing`.
    public init(text: String, options: MarkdownParser.Options = [], spacing: CGFloat? = nil) {
        self.text = text
        self.options = options
        self.spacing = spacing
    }

    public var body: some View {
        MarkdownDocumentView(parser.document(for: text, options: options), spacing: spacing)
    }
}

/// Keeps a `StreamingMarkdownView`'s stream between updates.
///
/// SwiftUI makes the view again for every update and throws away the initial value of its `@State`,
/// so a stream created there would parse the whole text each time, only to be dropped.
@MainActor
final class StreamParser {
    private var stream: MarkdownStream?
    /// How often a text was parsed from the start.
    private(set) var fullParses = 0

    func document(for text: String, options: MarkdownParser.Options) -> MarkdownDocument {
        if stream?.options == options {
            stream?.update(to: text)
        } else {
            stream = MarkdownStream(text, options: options)
            fullParses += 1
        }
        return stream?.document ?? MarkdownDocument(blocks: [], anchors: [:], outline: [])
    }
}

/// A block that skips redrawing while its value is unchanged.
private struct StableBlock: View, Equatable {
    let block: MarkdownBlock

    var body: some View { BlockView(block: block) }
}
