import Foundation

/// A parsed Markdown document plus the navigation data derived from it.
public struct MarkdownDocument: Sendable {
    /// Top-level blocks, in source order. Their index is their stable identity.
    public var blocks: [MarkdownBlock]
    /// Anchor name (heading slug or explicit `<a id>`) → index of the top-level block that contains it.
    public var anchors: [String: Int]
    /// Every heading in the document, in order.
    public var outline: [OutlineItem]

    public init(blocks: [MarkdownBlock], anchors: [String: Int], outline: [OutlineItem]) {
        self.blocks = blocks
        self.anchors = anchors
        self.outline = outline
    }

    /// The first H1 heading's text, if there is one.
    public var title: String? {
        outline.first(where: { $0.level == 1 })?.title
    }
}

public struct OutlineItem: Sendable, Hashable, Identifiable {
    public var id: Int { blockIndex }
    public var level: Int
    public var title: String
    public var anchor: String
    public var blockIndex: Int
}

public enum MarkdownBlock: Sendable, Equatable {
    case heading(level: Int, content: [MarkdownInline], anchor: String)
    case paragraph([MarkdownInline])
    case codeBlock(language: String?, code: String)
    case blockQuote([MarkdownBlock], callout: Callout?)
    case list(MarkdownList)
    case table(MarkdownTable)
    case thematicBreak
    case html(String)
}

/// GitHub-style alert in a block quote: `> [!NOTE]`.
public enum Callout: String, Sendable, Equatable, CaseIterable {
    case note, tip, important, warning, caution
}

public struct MarkdownList: Sendable, Equatable {
    public var ordered: Bool
    public var start: Int
    public var tight: Bool
    public var items: [MarkdownListItem]
}

public struct MarkdownListItem: Sendable, Equatable {
    /// `nil` for a normal item, `true`/`false` for a checked/unchecked task item.
    public var checkbox: Bool?
    public var blocks: [MarkdownBlock]
}

public enum TableAlignment: Sendable, Equatable {
    case none, left, center, right
}

public struct MarkdownTable: Sendable, Equatable {
    public var alignments: [TableAlignment]
    public var header: [[MarkdownInline]]
    public var rows: [[[MarkdownInline]]]
}

public indirect enum MarkdownInline: Sendable, Equatable {
    case text(String)
    case code(String)
    case emphasis([MarkdownInline])
    case strong([MarkdownInline])
    case strikethrough([MarkdownInline])
    case link(destination: String, title: String?, content: [MarkdownInline])
    case image(source: String, alt: String, title: String?)
    case softBreak
    case lineBreak
    case html(String)
    /// An invisible named anchor, from `<a id="…">` or `<a name="…">`.
    case anchor(String)
}

extension Array where Element == MarkdownInline {
    /// The text a reader sees, without formatting. Used for slugs, search and the outline.
    public var plainText: String {
        var out = ""
        for inline in self { inline.appendPlainText(to: &out) }
        return out
    }
}

extension MarkdownInline {
    func appendPlainText(to out: inout String) {
        switch self {
        case .text(let s), .code(let s): out += s
        case .emphasis(let c), .strong(let c), .strikethrough(let c): out += c.plainText
        case .link(_, _, let c): out += c.plainText
        case .image(_, let alt, _): out += alt
        case .softBreak, .lineBreak: out += " "
        case .html, .anchor: break
        }
    }
}

extension MarkdownBlock {
    /// Searchable text of the block, including nested blocks.
    public var plainText: String {
        switch self {
        case .heading(_, let c, _), .paragraph(let c): return c.plainText
        case .codeBlock(_, let code): return code
        case .blockQuote(let blocks, _): return blocks.map(\.plainText).joined(separator: "\n")
        case .list(let list): return list.items.flatMap(\.blocks).map(\.plainText).joined(separator: "\n")
        case .table(let t):
            let cells = t.header + t.rows.flatMap { $0 }
            return cells.map(\.plainText).joined(separator: " ")
        case .thematicBreak: return ""
        case .html(let s): return s
        }
    }
}
