import Foundation

/// A parsed Markdown document plus the navigation data derived from it.
public struct MarkdownDocument: Sendable {
    /// Top-level blocks, in source order. Their index is their stable identity.
    public var blocks: [MarkdownBlock]
    /// Anchor name (heading slug or explicit `<a id>`) → index of the top-level block that contains it.
    public var anchors: [String: Int]
    /// Every heading in the document, in order.
    public var outline: [OutlineItem]
    /// `title:` from YAML front matter, if the document has one.
    public var metadataTitle: String?

    public init(blocks: [MarkdownBlock], anchors: [String: Int], outline: [OutlineItem], metadataTitle: String? = nil) {
        self.blocks = blocks
        self.anchors = anchors
        self.outline = outline
        self.metadataTitle = metadataTitle
    }

    /// The first H1 heading's text, or the front matter's title.
    public var title: String? {
        outline.first(where: { $0.level == 1 })?.title ?? metadataTitle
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
    /// YAML (`---`) or TOML (`+++`) metadata at the top of the file, without its delimiters.
    /// `language` is `yaml` or `toml`.
    case frontMatter(language: String, text: String)
    /// A footnote definition, collected at the end of the document in reference order.
    case footnote(Footnote)
    /// Blocks from HTML that share an alignment, e.g. `<p align="center">` or `<div>` around Markdown.
    case container(alignment: BlockAlignment, blocks: [MarkdownBlock])
    /// `<details><summary>…</summary>…</details>`: a collapsible section.
    case details(summary: [MarkdownInline], blocks: [MarkdownBlock], isOpen: Bool)
    /// `Term` / `: definition` lines, or HTML `<dl>`.
    case definitionList([DefinitionItem])
}

public struct DefinitionItem: Sendable, Equatable {
    public var term: [MarkdownInline]
    /// Usually one; a term may have several, or none when several terms share the next one's.
    public var definitions: [[MarkdownBlock]]

    public init(term: [MarkdownInline], definitions: [[MarkdownBlock]]) {
        self.term = term
        self.definitions = definitions
    }
}

public enum BlockAlignment: String, Sendable, Equatable {
    case leading, center, trailing
}

public struct Footnote: Sendable, Equatable {
    /// 1-based, in the order the footnotes are first referenced.
    public var number: Int
    /// Normalized label (`[^Note]` → `note`).
    public var label: String
    public var blocks: [MarkdownBlock]

    /// Anchor of the footnote itself: `[^1]` links here.
    public static func anchor(for label: String) -> String { "fn-" + label }
    /// Anchor of the first reference: the footnote's back link goes here.
    public static func referenceAnchor(for label: String) -> String { "fnref-" + label }

    /// Footnote labels match case-insensitively, like link labels.
    static func normalize(_ label: String) -> String { label.lowercased() }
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
    /// `width`/`height` come from HTML `<img>` attributes, in points.
    case image(source: String, alt: String, title: String?, width: Double? = nil, height: Double? = nil)
    case softBreak
    case lineBreak
    case html(String)
    /// An invisible named anchor, from `<a id="…">` or `<a name="…">`.
    case anchor(String)
    /// `[^label]`, numbered in reference order once the whole document is parsed.
    case footnoteReference(label: String, number: Int)
    /// `$…$` math: LaTeX source, drawn as readable text (see `LaTeXText`).
    case math(String)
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
        case .image(_, let alt, _, _, _): out += alt
        case .math(let latex): out += LaTeXText.plainText(latex)
        case .softBreak, .lineBreak: out += " "
        case .html, .anchor, .footnoteReference: break
        }
    }
}

extension MarkdownBlock {
    /// The block with `transform` applied to every run of inline content, nested blocks included.
    /// Container blocks nested more than `levels` deep become a paragraph of their text, so no
    /// combination of quotes, lists and HTML can nest deeper than the views can draw.
    func limitingNesting(to levels: Int) -> MarkdownBlock {
        let inner = levels - 1
        func limit(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] { blocks.map { $0.limitingNesting(to: inner) } }
        switch self {
        case .blockQuote, .list, .container, .details, .footnote, .definitionList:
            if levels <= 0 { return .paragraph([.text(plainText)]) }
        default:
            return self
        }
        switch self {
        case .blockQuote(let blocks, let callout): return .blockQuote(limit(blocks), callout: callout)
        case .list(var list):
            for i in list.items.indices { list.items[i].blocks = limit(list.items[i].blocks) }
            return .list(list)
        case .container(let alignment, let blocks): return .container(alignment: alignment, blocks: limit(blocks))
        case .details(let summary, let blocks, let isOpen): return .details(summary: summary, blocks: limit(blocks), isOpen: isOpen)
        case .footnote(var note):
            note.blocks = limit(note.blocks)
            return .footnote(note)
        case .definitionList(var items):
            for i in items.indices { items[i].definitions = items[i].definitions.map(limit) }
            return .definitionList(items)
        default: return self
        }
    }

    func mappingInlines(_ transform: ([MarkdownInline]) -> [MarkdownInline]) -> MarkdownBlock {
        switch self {
        case .heading(let level, let content, let anchor):
            return .heading(level: level, content: transform(content), anchor: anchor)
        case .paragraph(let content):
            return .paragraph(transform(content))
        case .blockQuote(let blocks, let callout):
            return .blockQuote(blocks.map { $0.mappingInlines(transform) }, callout: callout)
        case .list(var list):
            for i in list.items.indices {
                list.items[i].blocks = list.items[i].blocks.map { $0.mappingInlines(transform) }
            }
            return .list(list)
        case .table(var table):
            table.header = table.header.map(transform)
            table.rows = table.rows.map { $0.map(transform) }
            return .table(table)
        case .footnote(var note):
            note.blocks = note.blocks.map { $0.mappingInlines(transform) }
            return .footnote(note)
        case .container(let alignment, let blocks):
            return .container(alignment: alignment, blocks: blocks.map { $0.mappingInlines(transform) })
        case .details(let summary, let blocks, let isOpen):
            return .details(summary: transform(summary), blocks: blocks.map { $0.mappingInlines(transform) }, isOpen: isOpen)
        case .definitionList(var items):
            for i in items.indices {
                items[i].term = transform(items[i].term)
                items[i].definitions = items[i].definitions.map { $0.map { $0.mappingInlines(transform) } }
            }
            return .definitionList(items)
        case .codeBlock, .thematicBreak, .html, .frontMatter:
            return self
        }
    }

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
        case .html(let s), .frontMatter(_, let s): return s
        case .footnote(let note): return note.blocks.map(\.plainText).joined(separator: "\n")
        case .container(_, let blocks): return blocks.map(\.plainText).joined(separator: "\n")
        case .details(let summary, let blocks, _):
            return ([summary.plainText] + blocks.map(\.plainText)).joined(separator: "\n")
        case .definitionList(let items):
            return items.flatMap { [$0.term.plainText] + $0.definitions.flatMap { $0.map(\.plainText) } }
                .joined(separator: "\n")
        }
    }
}
