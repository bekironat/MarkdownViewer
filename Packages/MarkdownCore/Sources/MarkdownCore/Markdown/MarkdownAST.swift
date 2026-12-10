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

    /// Creates a document from parts you already have. Most code gets one from
    /// ``MarkdownParser/parse(_:options:)`` or ``MarkdownStream``.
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

/// A heading in the document's outline, for a table of contents.
public struct OutlineItem: Sendable, Hashable, Identifiable {
    /// Same as ``blockIndex``: a heading is always its own top-level block or inside one.
    public var id: Int { blockIndex }
    /// 1 for `#`, up to 6.
    public var level: Int
    /// The heading's text, without formatting.
    public var title: String
    /// The GitHub-compatible slug, or the heading's `{#id}`. Links to `#anchor` scroll here.
    public var anchor: String
    /// Index in ``MarkdownDocument/blocks`` of the top-level block that holds the heading.
    public var blockIndex: Int
}

/// A block of a Markdown document: a heading, paragraph, list, table and so on.
///
/// Container blocks (quotes, lists, details, admonitions, tabs…) hold more blocks. Inline
/// content is already parsed into ``MarkdownInline`` values.
public enum MarkdownBlock: Sendable, Equatable {
    /// `#` to `######`, setext (`===` / `---` underlines) or HTML `<h1>`–`<h6>`. `anchor` is its link target.
    case heading(level: Int, content: [MarkdownInline], anchor: String)
    /// A paragraph of inline content.
    case paragraph([MarkdownInline])
    /// Fenced or indented code. `language` is the fence's first word (`swift`, `mermaid`, `math`…), if any.
    case codeBlock(language: String?, code: String)
    /// A `>` quote. `callout` is set for GitHub alerts such as `> [!NOTE]`.
    case blockQuote([MarkdownBlock], callout: Callout?)
    /// A bulleted, numbered or task list.
    case list(MarkdownList)
    /// A GitHub table, or an HTML `<table>`.
    case table(MarkdownTable)
    /// A horizontal rule: `---`, `***` or `___`.
    case thematicBreak
    /// HTML that isn't drawn natively, as its source.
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
    /// MkDocs `!!! note "Title"` / `??? tip` or Docusaurus `:::warning Title` … `:::`.
    case admonition(Admonition)
    /// MkDocs `=== "Tab"` sections: one set of tabs. `selected` is the tab shown first.
    case tabs([MarkdownTab], selected: Int)
}

/// A titled note, tip or warning box from MkDocs or Docusaurus syntax.
public struct Admonition: Sendable, Equatable {
    /// The type as written, lowercased (`note`, `danger`, `example`…).
    public var kind: String
    /// Empty when the author asked for no title (`!!! note ""`).
    public var title: [MarkdownInline]
    /// The box's content.
    public var blocks: [MarkdownBlock]
    /// `???` (closed) or `???+` (open) make it collapsible.
    public var collapsible: Bool
    /// Whether a collapsible box starts open. Always true when it isn't collapsible.
    public var isOpen: Bool

    public init(kind: String, title: [MarkdownInline], blocks: [MarkdownBlock], collapsible: Bool = false, isOpen: Bool = true) {
        self.kind = kind
        self.title = title
        self.blocks = blocks
        self.collapsible = collapsible
        self.isOpen = isOpen
    }

    /// The GitHub alert style that fits the type, or nil for neutral types such as `example` and `quote`.
    public var style: Callout? {
        switch kind {
        case "note", "info", "abstract", "summary", "tldr", "seealso": .note
        case "tip", "hint", "success", "check", "done": .tip
        case "important", "question", "help", "faq": .important
        case "warning", "attention": .warning
        case "caution", "danger", "error", "failure", "fail", "missing", "bug": .caution
        default: nil
        }
    }
}

/// One tab of a ``MarkdownBlock/tabs(_:selected:)`` set.
public struct MarkdownTab: Sendable, Equatable {
    public var title: [MarkdownInline]
    public var blocks: [MarkdownBlock]

    public init(title: [MarkdownInline], blocks: [MarkdownBlock]) {
        self.title = title
        self.blocks = blocks
    }
}

/// Inline marks beyond CommonMark and GitHub.
public enum InlineMark: Sendable, Equatable {
    /// `==text==`
    case highlight
    /// `^text^` (no spaces inside, as in Pandoc)
    case superscript
    /// `++text++`
    case inserted
}

/// A term and its definitions in a ``MarkdownBlock/definitionList(_:)``.
public struct DefinitionItem: Sendable, Equatable {
    /// The term being defined.
    public var term: [MarkdownInline]
    /// Usually one; a term may have several, or none when several terms share the next one's.
    public var definitions: [[MarkdownBlock]]

    public init(term: [MarkdownInline], definitions: [[MarkdownBlock]]) {
        self.term = term
        self.definitions = definitions
    }
}

/// Horizontal alignment of an HTML container's blocks.
public enum BlockAlignment: String, Sendable, Equatable {
    case leading, center, trailing
}

/// A footnote's definition (`[^label]: text`).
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

/// A list and its items.
public struct MarkdownList: Sendable, Equatable {
    /// Numbered (`1.`) rather than bulleted (`-`).
    public var ordered: Bool
    /// The first number of an ordered list.
    public var start: Int
    /// No blank lines between items, so they're drawn close together.
    public var tight: Bool
    /// The list's items, in order.
    public var items: [MarkdownListItem]
}

/// One item of a ``MarkdownList``.
public struct MarkdownListItem: Sendable, Equatable {
    /// `nil` for a normal item, `true`/`false` for a checked/unchecked task item.
    public var checkbox: Bool?
    public var blocks: [MarkdownBlock]
}

/// A table column's alignment, from the `:---:` row.
public enum TableAlignment: Sendable, Equatable {
    case none, left, center, right
}

/// A table. Every row has as many cells as the header.
public struct MarkdownTable: Sendable, Equatable {
    /// One per column.
    public var alignments: [TableAlignment]
    /// The header cells.
    public var header: [[MarkdownInline]]
    /// Body rows; each row is a list of cells.
    public var rows: [[[MarkdownInline]]]
}

/// Inline content: text, emphasis, links, images, code spans and so on.
public indirect enum MarkdownInline: Sendable, Equatable {
    /// Plain text, with entities and escapes already decoded.
    case text(String)
    /// A code span, written between backticks.
    case code(String)
    /// `*italic*` or `_italic_`.
    case emphasis([MarkdownInline])
    /// `**bold**` or `__bold__`.
    case strong([MarkdownInline])
    /// `~~struck~~` or `~struck~`.
    case strikethrough([MarkdownInline])
    /// A link, autolink or `[[wiki link]]`. `destination` is as written (relative paths and `#anchors` included).
    case link(destination: String, title: String?, content: [MarkdownInline])
    /// `width`/`height` come from HTML `<img>` attributes, in points.
    case image(source: String, alt: String, title: String?, width: Double? = nil, height: Double? = nil)
    /// A line break in the source, shown as a space.
    case softBreak
    /// A hard break: two trailing spaces, a backslash or `<br>`.
    case lineBreak
    /// Inline HTML that isn't drawn natively, as its source.
    case html(String)
    /// An invisible named anchor, from `<a id="…">` or `<a name="…">`.
    case anchor(String)
    /// `[^label]`, numbered in reference order once the whole document is parsed.
    case footnoteReference(label: String, number: Int)
    /// `$…$` math: LaTeX source, drawn as readable text (see `LaTeXText`).
    case math(String)
    /// `==highlight==`, `^superscript^` or `++inserted++`.
    case mark(InlineMark, [MarkdownInline])
    /// A word defined with `*[HTML]: Hyper Text Markup Language`; `title` is its expansion.
    case abbreviation(text: String, title: String)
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
        case .emphasis(let c), .strong(let c), .strikethrough(let c), .mark(_, let c): out += c.plainText
        case .abbreviation(let text, _): out += text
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
        case .blockQuote, .list, .container, .details, .footnote, .definitionList, .admonition, .tabs:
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
        case .admonition(var note):
            note.blocks = limit(note.blocks)
            return .admonition(note)
        case .tabs(var tabs, let selected):
            for i in tabs.indices { tabs[i].blocks = limit(tabs[i].blocks) }
            return .tabs(tabs, selected: selected)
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
        case .admonition(var note):
            note.title = transform(note.title)
            note.blocks = note.blocks.map { $0.mappingInlines(transform) }
            return .admonition(note)
        case .tabs(var tabs, let selected):
            for i in tabs.indices {
                tabs[i].title = transform(tabs[i].title)
                tabs[i].blocks = tabs[i].blocks.map { $0.mappingInlines(transform) }
            }
            return .tabs(tabs, selected: selected)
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
        case .admonition(let note):
            return ([note.title.plainText] + note.blocks.map(\.plainText)).joined(separator: "\n")
        case .tabs(let tabs, _):
            return tabs.flatMap { [$0.title.plainText] + $0.blocks.map(\.plainText) }.joined(separator: "\n")
        }
    }
}
