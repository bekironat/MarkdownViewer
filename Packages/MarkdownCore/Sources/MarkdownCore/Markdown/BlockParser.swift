import Foundation

/// Entry point: turns Markdown source into a `MarkdownDocument`.
///
/// Supports CommonMark block structure (ATX/setext headings, fenced and indented code,
/// block quotes, nested lists, thematic breaks, HTML blocks, link reference definitions)
/// plus the GitHub extensions used by real-world docs: tables, task lists, strikethrough,
/// autolinks, alerts (`> [!NOTE]`), footnotes, YAML/TOML front matter and GitHub-compatible
/// heading anchors.
public enum MarkdownParser {
    /// The deepest nesting of quotes, lists, details and HTML containers a document keeps.
    public static let maxBlockNesting = 24

    /// Optional parsing behaviour.
    ///
    /// With no options, every extension the parser knows is on. The `no…` options turn groups of
    /// them off; what they would have matched is read as plain CommonMark, usually as text.
    /// ``strictCommonMark`` and ``untrusted`` combine them for common cases.
    public struct Options: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Curly quotes, en/em dashes from `--`/`---`, and `…` from `...`.
        public static let smartPunctuation = Options(rawValue: 1 << 0)

        /// HTML blocks and inline HTML (`<details>`, `<img>`, `<br>`, `<kbd>`…) are shown as text
        /// instead of being drawn. Angle-bracket autolinks such as `<https://example.com>` still work.
        public static let noRawHTML = Options(rawValue: 1 << 1)
        /// Images become links to the image, showing their alt text, so nothing is downloaded
        /// until the reader taps one. Applies to Markdown images and, unless ``noRawHTML`` is set,
        /// HTML `<img>`.
        public static let noImages = Options(rawValue: 1 << 2)
        /// `$…$` and `$$…$$` are text. A fenced code block whose language is `math` is still math.
        public static let noMath = Options(rawValue: 1 << 3)
        /// `:rocket:` emoji shortcodes are text.
        public static let noEmoji = Options(rawValue: 1 << 4)
        /// `[[Page]]` wiki links are text.
        public static let noWikiLinks = Options(rawValue: 1 << 5)
        /// Bare URLs (`https://…`, `www.…`) and email addresses in text aren't links. Links in
        /// angle brackets, `<https://…>`, still are.
        public static let noAutolinks = Options(rawValue: 1 << 6)
        /// The GitHub extensions to CommonMark other than autolinks: tables, task list
        /// checkboxes, `~~strikethrough~~`, footnotes and `> [!NOTE]` alerts.
        public static let noGitHubExtensions = Options(rawValue: 1 << 7)
        /// Syntax from beyond CommonMark and GitHub: front matter, definition lists, `{#id}`
        /// headings, MkDocs and Docusaurus admonitions, MkDocs tabs, `==highlight==`,
        /// `++inserted++`, `^superscript^`, abbreviations and `{width=…}` image sizes.
        public static let noExtendedSyntax = Options(rawValue: 1 << 8)

        /// Plain CommonMark: every extension off, so a document reads as the CommonMark spec
        /// says. HTML and images are still drawn, as CommonMark allows.
        public static let strictCommonMark: Options = [
            .noMath, .noEmoji, .noWikiLinks, .noAutolinks, .noGitHubExtensions, .noExtendedSyntax,
        ]
        /// For text the app doesn't control, such as a reply from a server or a model: no raw
        /// HTML, no images downloaded without a tap, and no wiki links that would open local files.
        public static let untrusted: Options = [.noRawHTML, .noImages, .noWikiLinks]
    }

    /// Parses `source` into a document.
    ///
    /// Parsing never fails: anything that isn't valid Markdown is shown as text. Hostile input
    /// is bounded (nesting depth, link and diagram sizes), so this is safe to run on untrusted text.
    public static func parse(_ source: String, options: Options = []) -> MarkdownDocument {
        var document = parseBlocks(source, options: options)
        if let transform = inlineTransform(for: options) {
            document.blocks = document.blocks.map { $0.mappingInlines(transform) }
            document.outline = document.outline.map { item in
                var item = item
                if case .heading(_, let content, _) = document.blocks[item.blockIndex] { item.title = content.plainText }
                return item
            }
        }
        return document
    }

    /// Parses `source` with no options.
    public static func parse(_ source: String) -> MarkdownDocument {
        parse(source, options: [])
    }

    /// The change options make to inline content once a block is parsed, if any: images become
    /// links, then punctuation is made smart.
    static func inlineTransform(for options: Options) -> (([MarkdownInline]) -> [MarkdownInline])? {
        switch (options.contains(.noImages), options.contains(.smartPunctuation)) {
        case (false, false): nil
        case (true, false): { ImagesAsLinks.apply($0) }
        case (false, true): { SmartPunctuation.apply($0) }
        case (true, true): { SmartPunctuation.apply(ImagesAsLinks.apply($0)) }
        }
    }

    /// The document before ``inlineTransform(for:)``.
    private static func parseBlocks(_ source: String, options: Options) -> MarkdownDocument {
        var lines = normalizeLines(source)
        let frontMatter = options.contains(.noExtendedSyntax) ? nil : FrontMatter.extract(from: &lines)
        var blockParser = BlockParser()
        blockParser.options = options
        let raw = blockParser.parseBlocks(lines[...])
        let inlineParser = InlineParser(references: blockParser.references, footnotes: Set(blockParser.footnotes.keys),
                                        abbreviations: blockParser.abbreviations, options: options)
        var slugger = Slugger()
        var converter = BlockConverter(inlineParser: inlineParser)
        var blocks: [MarkdownBlock] = []
        var anchors: [String: Int] = [:]
        var outline: [OutlineItem] = []
        blocks.reserveCapacity(raw.count + 1)

        if let frontMatter {
            blocks.append(.frontMatter(language: frontMatter.language, text: frontMatter.text))
        }
        for converted in converter.convertBlocks(raw, slugger: &slugger) {
            let block = converted.limitingNesting(to: maxBlockNesting)
            let index = blocks.count
            blocks.append(block)
            collectAnchors(in: block, index: index, anchors: &anchors, outline: &outline)
        }

        appendFootnotes(blockParser.footnotes, to: &blocks, anchors: &anchors, outline: &outline,
                        converter: &converter, slugger: &slugger)
        return MarkdownDocument(blocks: blocks, anchors: anchors, outline: outline, metadataTitle: frontMatter?.title)
    }

    /// Numbers footnote references in reading order and appends the referenced footnotes.
    static func appendFootnotes(
        _ footnotes: [String: [RawBlock]], to blocks: inout [MarkdownBlock],
        anchors: inout [String: Int], outline: inout [OutlineItem],
        converter: inout BlockConverter, slugger: inout Slugger
    ) {
        guard !footnotes.isEmpty else { return }
        // Number references in reading order, then append the referenced footnotes in that
        // order (GitHub drops definitions nothing refers to). A footnote may itself refer to
        // a later one, so the list can grow while it's being walked.
        var numbering = FootnoteNumbering()
        for i in blocks.indices { blocks[i] = numbering.apply(to: blocks[i], blockIndex: i) }
        var next = 0
        if !numbering.order.isEmpty, anchors["footnotes"] == nil {
            // A "Footnotes" entry at the document's section level, so the outline reaches them.
            let level = outline.map(\.level).filter { $0 > 1 }.min() ?? 2
            outline.append(OutlineItem(level: level, title: "Footnotes", anchor: "footnotes", blockIndex: blocks.count))
            anchors["footnotes"] = blocks.count
        }
        while next < numbering.order.count {
            let label = numbering.order[next]
            next += 1
            let index = blocks.count
            let content = converter.convertBlocks(footnotes[label] ?? [], slugger: &slugger).map {
                numbering.apply(to: $0, blockIndex: index)
            }
            blocks.append(MarkdownBlock.footnote(Footnote(number: next, label: label, blocks: content)).limitingNesting(to: maxBlockNesting))
            anchors[Footnote.anchor(for: label)] = index
        }
        anchors.merge(numbering.referenceAnchors) { existing, _ in existing }
    }

    static func normalizeLines(_ source: String) -> [String] {
        MarkdownStream.splitLines(source.utf8[...], atDocumentStart: true).lines
    }

    /// Expands tabs in a line's indentation, including tabs after block markers such as `>`, `-`,
    /// `1.` and `#`, so `>\t\tcode` and `#\tTitle` line up as if typed with spaces (tab stops of 4).
    static func expandLeadingTabs(_ line: String) -> String {
        guard line.utf8.contains(0x09) else { return line }
        var out = ""
        var column = 0
        var index = line.startIndex
        while index < line.endIndex {
            let ch = line[index]
            if ch == "\t" {
                let width = 4 - column % 4
                out += String(repeating: " ", count: width)
                column += width
            } else if ch == " " || ch == ">" || ch == "-" || ch == "+" || ch == "*" || ch == "#"
                        || ch == "." || ch == ")" || (ch.isASCII && ch.isNumber) {
                out.append(ch)
                column += 1
            } else {
                break
            }
            index = line.index(after: index)
        }
        return out + line[index...]
    }

    static func collectAnchors(
        in block: MarkdownBlock, index: Int,
        anchors: inout [String: Int], outline: inout [OutlineItem]
    ) {
        switch block {
        case .heading(let level, let content, let anchor):
            if anchors[anchor] == nil { anchors[anchor] = index }
            outline.append(OutlineItem(level: level, title: content.plainText, anchor: anchor, blockIndex: index))
            collectInlineAnchors(content, index: index, anchors: &anchors)
        case .paragraph(let content):
            collectInlineAnchors(content, index: index, anchors: &anchors)
        case .blockQuote(let blocks, _), .container(_, let blocks):
            for b in blocks { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
        case .details(let summary, let blocks, _):
            collectInlineAnchors(summary, index: index, anchors: &anchors)
            for b in blocks { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
        case .list(let list):
            for item in list.items {
                for b in item.blocks { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
            }
        case .html(let html):
            for name in HTMLSupport.anchorNames(in: html) where anchors[name] == nil {
                anchors[name] = index
            }
        case .definitionList(let items):
            for item in items {
                collectInlineAnchors(item.term, index: index, anchors: &anchors)
                for b in item.definitions.joined() { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
            }
        case .admonition(let note):
            collectInlineAnchors(note.title, index: index, anchors: &anchors)
            for b in note.blocks { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
        case .tabs(let tabs, _):
            for tab in tabs {
                collectInlineAnchors(tab.title, index: index, anchors: &anchors)
                for b in tab.blocks { collectAnchors(in: b, index: index, anchors: &anchors, outline: &outline) }
            }
        case .table, .codeBlock, .thematicBreak, .frontMatter, .footnote:
            break
        }
    }

    private static func collectInlineAnchors(_ inlines: [MarkdownInline], index: Int, anchors: inout [String: Int]) {
        for inline in inlines {
            switch inline {
            case .anchor(let name): if anchors[name] == nil { anchors[name] = index }
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .link(_, _, let c), .mark(_, let c):
                collectInlineAnchors(c, index: index, anchors: &anchors)
            default: break
            }
        }
    }
}

// MARK: - Raw block tree (before inline parsing)

indirect enum RawBlock: Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, code: String)
    case quote([RawBlock])
    case list(ordered: Bool, start: Int, tight: Bool, items: [(checkbox: Bool?, blocks: [RawBlock])])
    case table(alignments: [TableAlignment], header: [String], rows: [[String]])
    case thematicBreak
    case html(String)
    /// Terms, each with zero or more definitions.
    case definitionList([(term: String, definitions: [[RawBlock]])])
    /// `title` nil means the default title (the kind, capitalized); empty means none.
    case admonition(kind: String, title: String?, collapsible: Bool, isOpen: Bool, blocks: [RawBlock])
    case tabs([(title: String, blocks: [RawBlock])], selected: Int)
}

// MARK: - Front matter

enum FrontMatter {
    /// Removes a leading `---` … `---` (YAML) or `+++` … `+++` (TOML) block and returns it.
    /// Only a block whose first line looks like `key: value` / `key = value` counts, so a document
    /// that merely opens with a horizontal rule is left alone.
    static func extract(from lines: inout [String]) -> (language: String, text: String, title: String?)? {
        guard let opener = lines.first?.trimmingCharacters(in: .whitespaces), opener == "---" || opener == "+++" else {
            return nil
        }
        let yaml = opener == "---"
        let closers: Set<String> = yaml ? ["---", "..."] : ["+++"]
        guard let end = lines.indices.dropFirst().first(where: { closers.contains(lines[$0].trimmingCharacters(in: .whitespaces)) }),
              end > 1, isKeyValue(lines[1], yaml: yaml) else {
            return nil
        }
        let body = Array(lines[1..<end])
        lines.removeSubrange(0...end)
        return (yaml ? "yaml" : "toml", body.joined(separator: "\n"), title(in: body, yaml: yaml))
    }

    static func isKeyValue(_ line: String, yaml: Bool) -> Bool {
        let pattern = yaml ? #"^[A-Za-z0-9_][\w\- ]*:(\s|$)"# : #"^([A-Za-z0-9_][\w\-]*\s*=|\[)"#
        return line.range(of: pattern, options: .regularExpression) != nil
    }

    private static func title(in body: [String], yaml: Bool) -> String? {
        let pattern = yaml ? #"^title\s*:\s*(.+)$"# : #"^title\s*=\s*(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        for line in body {
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  let valueRange = Range(match.range(at: 1), in: line) else { continue }
            var value = line[valueRange].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let f = value.first, f == value.last, f == "\"" || f == "'" {
                value = String(value.dropFirst().dropLast())
            }
            return value.isEmpty ? nil : value
        }
        return nil
    }
}

// MARK: - Footnote numbering

/// Gives each `[^label]` its number, in the order footnotes are first referenced.
struct FootnoteNumbering {
    private(set) var order: [String] = []
    private var numbers: [String: Int] = [:]
    /// `fnref-label` → block holding the first reference, for the footnote's back link.
    private(set) var referenceAnchors: [String: Int] = [:]

    mutating func apply(to block: MarkdownBlock, blockIndex: Int) -> MarkdownBlock {
        block.mappingInlines { number($0, blockIndex: blockIndex) }
    }

    private mutating func number(_ inlines: [MarkdownInline], blockIndex: Int) -> [MarkdownInline] {
        var out: [MarkdownInline] = []
        out.reserveCapacity(inlines.count)
        for inline in inlines {
            switch inline {
            case .footnoteReference(let label, _):
                let n: Int
                if let existing = numbers[label] {
                    n = existing
                } else {
                    order.append(label)
                    n = order.count
                    numbers[label] = n
                    referenceAnchors[Footnote.referenceAnchor(for: label)] = blockIndex
                }
                out.append(.footnoteReference(label: label, number: n))
            case .emphasis(let c): out.append(.emphasis(number(c, blockIndex: blockIndex)))
            case .strong(let c): out.append(.strong(number(c, blockIndex: blockIndex)))
            case .strikethrough(let c): out.append(.strikethrough(number(c, blockIndex: blockIndex)))
            case .mark(let kind, let c): out.append(.mark(kind, number(c, blockIndex: blockIndex)))
            case .link(let destination, let title, let c):
                out.append(.link(destination: destination, title: title, content: number(c, blockIndex: blockIndex)))
            default: out.append(inline)
            }
        }
        return out
    }
}

struct LinkReference: Sendable, Equatable {
    var destination: String
    var title: String?
}

// MARK: - Block parser

struct BlockParser {
    /// Which extensions to recognize.
    var options: MarkdownParser.Options = []
    var references: [String: LinkReference] = [:]
    /// Normalized footnote label → its definition's blocks (the first definition wins).
    var footnotes: [String: [RawBlock]] = [:]
    /// `*[word]: expansion` definitions.
    var abbreviations = Abbreviations()
    /// How many quotes, list items and footnotes enclose the lines being parsed.
    private var depth = 0
    /// When set, the line each top-level block starts on (parallel to the returned blocks).
    /// `MarkdownStream` uses it to know where the unfinished end of a document begins.
    var topLevelStarts: [Int]?
    /// Deeper nesting is kept as plain text. Unbounded nesting would let a few hundred bytes of
    /// `>>>>…` exhaust the stack.
    static let maxNesting = 16

    private var gitHubExtensions: Bool { !options.contains(.noGitHubExtensions) }
    private var extendedSyntax: Bool { !options.contains(.noExtendedSyntax) }
    private var mathBlocks: Bool { !options.contains(.noMath) }
    private var rawHTML: Bool { !options.contains(.noRawHTML) }

    /// Parses the content of a quote, list item or footnote, one level deeper.
    private mutating func parseNested(_ lines: ArraySlice<String>) -> [RawBlock] {
        guard depth < Self.maxNesting else {
            let text = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
            return text.isEmpty ? [] : [.paragraph(text)]
        }
        depth += 1
        defer { depth -= 1 }
        return parseBlocks(lines)
    }

    mutating func parseBlocks(_ lines: ArraySlice<String>) -> [RawBlock] {
        var blocks: [RawBlock] = []
        var paragraph: [String] = []
        var i = lines.startIndex

        func flush(_ blocks: inout [RawBlock], _ paragraph: inout [String], _ parser: inout BlockParser) {
            guard !paragraph.isEmpty else { return }
            var remaining = parser.extractReferences(from: paragraph)
            if let last = remaining.last {
                // Spaces at the end of a paragraph are not a line break.
                remaining[remaining.count - 1] = last.droppingTrailingSpaces
                blocks.append(.paragraph(remaining.joined(separator: "\n")))
            }
            paragraph.removeAll()
        }

        let recording = depth == 0 && topLevelStarts != nil
        var paragraphStart = i

        while i < lines.endIndex {
            // A document the reader has left stops parsing early; its result is thrown away.
            if Task.isCancelled { break }
            if paragraph.isEmpty { paragraphStart = i }
            let iterationStart = i
            let pendingParagraph = !paragraph.isEmpty
            defer {
                if recording {
                    // Merged blocks (setext headings, definition lists) keep the earliest start;
                    // a block that consumed the pending paragraph starts where the paragraph did.
                    topLevelStarts!.removeLast(max(0, topLevelStarts!.count - blocks.count))
                    var first = true
                    while topLevelStarts!.count < blocks.count {
                        let consumed = first && pendingParagraph && paragraph.isEmpty
                        topLevelStarts!.append(consumed ? paragraphStart : iterationStart)
                        first = false
                    }
                }
            }
            let line = lines[i]
            if line.isBlankLine {
                flush(&blocks, &paragraph, &self)
                i += 1
                continue
            }
            let indent = line.leadingSpaces
            let trimmed = line.droppingLeadingSpaces(indent)

            // Indented code (cannot interrupt a paragraph).
            if indent >= 4 {
                if !paragraph.isEmpty {
                    paragraph.append(String(trimmed))
                    i += 1
                    continue
                }
                var codeLines: [String] = []
                while i < lines.endIndex, lines[i].isBlankLine || lines[i].leadingSpaces >= 4 {
                    codeLines.append(String(lines[i].droppingLeadingSpaces(4)))
                    i += 1
                }
                while codeLines.last?.isBlankLine == true { codeLines.removeLast() }
                blocks.append(.code(language: nil, code: codeLines.joined(separator: "\n")))
                continue
            }

            if extendedSyntax, paragraph.isEmpty, trimmed.hasPrefix("*["), abbreviations.define(from: trimmed) {
                i += 1
                continue
            }

            if let fence = Fence(trimmed) {
                flush(&blocks, &paragraph, &self)
                i += 1
                var codeLines: [String] = []
                var closed = false
                while i < lines.endIndex {
                    let l = lines[i]
                    if fence.isClosing(l) { i += 1; closed = true; break }
                    codeLines.append(String(l.droppingLeadingSpaces(min(indent, l.leadingSpaces))))
                    i += 1
                }
                // A fence left open runs to the end, where the text's final line break leaves an
                // empty last line that isn't part of the code.
                if !closed, codeLines.last == "" { codeLines.removeLast() }
                blocks.append(.code(language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            if mathBlocks, trimmed.hasPrefix("$$"), let (latex, next) = Self.displayMath(lines, from: i) {
                flush(&blocks, &paragraph, &self)
                blocks.append(.code(language: "math", code: latex))
                i = next
                continue
            }

            // Only with indented content below, so `!!! Wow` in prose stays text.
            if extendedSyntax, trimmed.hasPrefix("!!!") || trimmed.hasPrefix("???"), let opener = Self.mkdocsAdmonition(trimmed),
               var bodyEnd = Optional(i + 1), case let content = Self.indentedBody(lines, from: &bodyEnd), !content.isEmpty {
                flush(&blocks, &paragraph, &self)
                i = bodyEnd
                let body = parseNested(content[...])
                blocks.append(.admonition(kind: opener.kind, title: opener.title, collapsible: opener.collapsible,
                                          isOpen: opener.isOpen, blocks: body))
                continue
            }

            if extendedSyntax, trimmed.hasPrefix("==="), let tab = Self.mkdocsTab(trimmed),
               var bodyEnd = Optional(i + 1), case let content = Self.indentedBody(lines, from: &bodyEnd), !content.isEmpty {
                flush(&blocks, &paragraph, &self)
                i = bodyEnd
                let body = parseNested(content[...])
                // Consecutive `===` sections are one set of tabs.
                var tabs: [(title: String, blocks: [RawBlock])] = []
                var selected = 0
                if case .tabs? = blocks.last, case .tabs(let existing, let current) = blocks.removeLast() {
                    tabs = existing
                    selected = current
                }
                if tab.selected { selected = tabs.count }
                tabs.append((tab.title, body))
                blocks.append(.tabs(tabs, selected: selected))
                continue
            }

            if extendedSyntax, trimmed.hasPrefix(":::"), let opener = Self.docusaurusAdmonition(trimmed) {
                flush(&blocks, &paragraph, &self)
                i += 1
                var body: [String] = []
                let closer = String(repeating: ":", count: opener.colons)
                while i < lines.endIndex {
                    let l = lines[i]
                    i += 1
                    if l.trimmingCharacters(in: .whitespaces) == closer { break }
                    body.append(String(l.droppingLeadingSpaces(min(indent, l.leadingSpaces))))
                }
                blocks.append(.admonition(kind: opener.kind, title: opener.title, collapsible: false, isOpen: true,
                                          blocks: parseNested(body[...])))
                continue
            }

            if extendedSyntax, let firstLine = Self.definitionMarker(trimmed) {
                var items: [(term: String, definitions: [[RawBlock]])]?
                if !paragraph.isEmpty {
                    // `Term` (one per line) right above `: definition`.
                    // `removeLast()` hands over the only reference, so the list grows in place.
                    var existing: [(term: String, definitions: [[RawBlock]])] = []
                    if case .definitionList? = blocks.last, case .definitionList(let list) = blocks.removeLast() {
                        existing = list
                    }
                    existing += paragraph.map { ($0.trimmingCharacters(in: .whitespaces), []) }
                    items = existing
                    paragraph.removeAll()
                } else if case .definitionList? = blocks.last, case .definitionList(let list) = blocks.removeLast() {
                    items = list  // another definition for the last term
                } else if i > lines.startIndex, lines[i - 1].isBlankLine,
                          case .paragraph(let text)? = blocks.last, !text.utf8.contains(0x0A) {
                    items = [(text, [])]  // a blank line between term and definition
                    blocks.removeLast()
                }
                if var list = items {
                    items = nil  // the only reference left is `list`, so appending doesn't copy
                    // Continuation lines are indented to the definition text (`: text` → 2 spaces).
                    let contentIndent = min(indent + trimmed.count - firstLine.count, 4)
                    let definition = parseDefinition(firstLine: firstLine, contentIndent: contentIndent, lines: lines, from: &i)
                    list[list.count - 1].definitions.append(definition)
                    blocks.append(.definitionList(list))
                    continue
                }
            }

            if let (level, text) = Self.atxHeading(trimmed) {
                flush(&blocks, &paragraph, &self)
                blocks.append(.heading(level: level, text: text))
                i += 1
                continue
            }

            if !paragraph.isEmpty, let level = Self.setextLevel(trimmed) {
                let remaining = extractReferences(from: paragraph)
                paragraph.removeAll()
                if !remaining.isEmpty {
                    blocks.append(.heading(level: level, text: remaining.joined(separator: "\n").trimmingCharacters(in: .whitespaces)))
                    i += 1
                    continue
                }
                // Only references: fall through and treat the line normally.
            }

            if Self.isThematicBreak(trimmed) {
                flush(&blocks, &paragraph, &self)
                blocks.append(.thematicBreak)
                i += 1
                continue
            }

            if gitHubExtensions, let (label, firstLine) = Self.footnoteDefinition(trimmed) {
                flush(&blocks, &paragraph, &self)
                i += 1
                parseFootnote(label: label, firstLine: firstLine, lines: lines, from: &i)
                continue
            }

            if trimmed.hasPrefix(">") {
                flush(&blocks, &paragraph, &self)
                var quoteLines: [String] = []
                var lastWasParagraphText = false
                var quoteFence: Fence?
                while i < lines.endIndex {
                    let l = lines[i]
                    let lIndent = l.leadingSpaces
                    let lt = l.droppingLeadingSpaces(lIndent)
                    if lIndent < 4, lt.hasPrefix(">") {
                        var content = lt.dropFirst()
                        if content.first == " " { content = content.dropFirst() }
                        let text = String(content)
                        quoteLines.append(text)
                        // Only a paragraph can be continued lazily: not code, and not inside a fence.
                        if let fence = quoteFence {
                            if fence.isClosing(text) { quoteFence = nil }
                            lastWasParagraphText = false
                        } else if text.isBlankLine {
                            lastWasParagraphText = false
                        } else if text.leadingSpaces >= 4 {
                            // Indented code, unless it continues a paragraph.
                        } else if let fence = Fence(Substring(text).droppingLeadingSpaces(text.leadingSpaces)) {
                            quoteFence = fence
                            lastWasParagraphText = false
                        } else {
                            lastWasParagraphText = true
                        }
                        i += 1
                    } else if lastWasParagraphText, !l.isBlankLine, !startsBlock(l) {
                        quoteLines.append(Self.lazyContinuation(l))
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(parseNested(quoteLines[...])))
                continue
            }

            if gitHubExtensions, i + 1 < lines.endIndex, trimmed.utf8.contains(0x7C),
               let alignments = Self.tableDelimiterRow(lines[i + 1]),
               Self.splitTableRow(String(trimmed)).count == alignments.count {
                flush(&blocks, &paragraph, &self)
                let header = Self.splitTableRow(String(trimmed))
                i += 2
                var rows: [[String]] = []
                while i < lines.endIndex, !lines[i].isBlankLine, !startsBlock(lines[i]) || lines[i].utf8.contains(0x7C) {
                    var cells = Self.splitTableRow(lines[i].trimmingCharacters(in: .whitespaces))
                    if cells.count < header.count { cells += Array(repeating: "", count: header.count - cells.count) }
                    if cells.count > header.count { cells = Array(cells.prefix(header.count)) }
                    rows.append(cells)
                    i += 1
                }
                blocks.append(.table(alignments: alignments, header: header, rows: rows))
                continue
            }

            if let marker = ListMarker(trimmed) {
                // A list may interrupt a paragraph only if the item isn't empty
                // and, for ordered lists, starts at 1.
                let canInterrupt = !marker.isEmptyItem && (!marker.ordered || marker.number == 1)
                if paragraph.isEmpty || canInterrupt {
                    flush(&blocks, &paragraph, &self)
                    blocks.append(parseList(lines, from: &i))
                    continue
                }
            }

            if rawHTML, trimmed.hasPrefix("<"), HTMLSupport.isBlockStart(trimmed) {
                if paragraph.isEmpty || !trimmed.hasPrefix("<a") {
                    flush(&blocks, &paragraph, &self)
                    var htmlLines: [String] = []
                    let isComment = trimmed.hasPrefix("<!--")
                    // `<a id="x"></a>` on its own line is an anchor, not the start of a raw HTML block:
                    // a heading or paragraph on the next line is still Markdown.
                    let isAnchor = HTMLSupport.tagName(in: trimmed) == "a"
                    while i < lines.endIndex {
                        let l = lines[i]
                        if !isComment, l.isBlankLine { break }
                        if isAnchor, !htmlLines.isEmpty, !l.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("<") { break }
                        htmlLines.append(l)
                        i += 1
                        if isComment, l.contains("-->") { break }
                    }
                    blocks.append(.html(htmlLines.joined(separator: "\n")))
                    continue
                }
            }

            paragraph.append(String(trimmed))
            i += 1
        }
        flush(&blocks, &paragraph, &self)
        if recording, topLevelStarts!.count < blocks.count { topLevelStarts!.append(paragraphStart) }
        return blocks
    }

    // MARK: Admonitions and tabs

    /// `!!! note`, `!!! warning "Title"`, `??? tip` (collapsed) or `???+ tip` (expanded), as in
    /// MkDocs Material. Words between the type and the title (`inline end`) are ignored.
    static func mkdocsAdmonition(_ trimmed: Substring) -> (kind: String, title: String?, collapsible: Bool, isOpen: Bool)? {
        let collapsible = trimmed.hasPrefix("???")
        var rest = trimmed.dropFirst(3)
        var isOpen = !collapsible
        if collapsible, rest.first == "+" { isOpen = true; rest = rest.dropFirst() }
        guard let first = rest.first, first == " " || first == "\t" else { return nil }
        rest = rest.drop(while: { $0 == " " || $0 == "\t" })
        let kind = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        guard let initial = kind.first, initial.isLetter, kind.count <= 40 else { return nil }
        rest = rest.dropFirst(kind.count)
        var title: String?
        if let open = rest.firstIndex(of: "\"") {
            guard let close = rest.lastIndex(of: "\""), close > open,
                  rest[rest.index(after: close)...].allSatisfy(\.isWhitespace) else { return nil }
            title = String(rest[rest.index(after: open)..<close])
            rest = rest[..<open]
        }
        guard rest.allSatisfy({ $0.isWhitespace || $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return (kind.lowercased(), title, collapsible, isOpen)
    }

    /// `=== "Title"` (or `===+` for the tab shown first), as in MkDocs Material.
    static func mkdocsTab(_ trimmed: Substring) -> (title: String, selected: Bool)? {
        var rest = trimmed.dropFirst(3)
        let selected = rest.first == "+"
        if selected { rest = rest.dropFirst() }
        guard let first = rest.first, first == " " || first == "\t" else { return nil }
        let quoted = rest.trimmingCharacters(in: .whitespaces)
        guard quoted.count >= 2, quoted.hasPrefix("\""), quoted.hasSuffix("\"") else { return nil }
        return (String(quoted.dropFirst().dropLast()), selected)
    }

    /// `:::note`, `:::tip Title` or `:::warning[Title]` (Docusaurus), closed by a line of the same
    /// number of colons.
    static func docusaurusAdmonition(_ trimmed: Substring) -> (colons: Int, kind: String, title: String?)? {
        let colons = trimmed.prefix(while: { $0 == ":" }).count
        var rest = trimmed.dropFirst(colons).drop(while: { $0 == " " })
        let kind = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        guard let initial = kind.first, initial.isLetter, kind.count <= 40 else { return nil }
        rest = rest.dropFirst(kind.count)
        var title: String?
        if rest.first == "[" {
            guard let close = rest.lastIndex(of: "]") else { return nil }
            title = String(rest[rest.index(after: rest.startIndex)..<close])
            rest = rest[rest.index(after: close)...]
        } else if let first = rest.first {
            guard first == " " || first == "\t" else { return nil }
            let text = rest.trimmingCharacters(in: .whitespaces)
            rest = ""
            if !text.isEmpty { title = text }
        }
        guard rest.allSatisfy(\.isWhitespace) else { return nil }
        return (colons, kind.lowercased(), title)
    }

    /// Lines indented by four spaces (blank lines included while indented lines follow), with
    /// the indent removed. Leaves `i` on the first line after them.
    static func indentedBody(_ lines: ArraySlice<String>, from i: inout Int) -> [String] {
        var body: [String] = []
        var end = i
        var k = i
        while k < lines.endIndex, lines[k].isBlankLine || lines[k].leadingSpaces >= 4 {
            if !lines[k].isBlankLine { end = k + 1 }
            k += 1
        }
        while i < end {
            body.append(String(lines[i].droppingLeadingSpaces(min(4, lines[i].leadingSpaces))))
            i += 1
        }
        return body
    }

    // MARK: Definition lists

    /// The text after a `: ` definition marker (PHP Markdown Extra / Pandoc).
    static func definitionMarker(_ trimmed: Substring) -> Substring? {
        guard trimmed.hasPrefix(":") else { return nil }
        let rest = trimmed.dropFirst()
        guard let first = rest.first, first == " " || first == "\t" else { return nil }
        let body = rest.drop(while: { $0 == " " || $0 == "\t" })
        return body.isEmpty ? nil : body
    }

    /// One definition: its first line plus indented (or lazy) lines after it. Leaves `i` on the
    /// line after the definition.
    private mutating func parseDefinition(firstLine: Substring, contentIndent: Int, lines: ArraySlice<String>,
                                          from i: inout Int) -> [RawBlock] {
        var body = [String(firstLine)]
        i += 1
        var previousBlank = false
        while i < lines.endIndex {
            let l = lines[i]
            if l.isBlankLine {
                // Blank lines continue the definition only if indented content follows them.
                var next = i + 1
                while next < lines.endIndex, lines[next].isBlankLine { next += 1 }
                guard next < lines.endIndex, lines[next].leadingSpaces >= 2 else { break }
                body.append(contentsOf: repeatElement("", count: next - i))
                previousBlank = true
                i = next
                continue
            }
            let indent = l.leadingSpaces
            if indent >= 2 {
                body.append(String(l.droppingLeadingSpaces(min(indent, contentIndent))))
            } else if !previousBlank, !startsBlock(l),
                      // a line followed by `: …` is the next term, not more of this definition
                      !(i + 1 < lines.endIndex && Self.definitionMarker(lines[i + 1].droppingLeadingSpaces(lines[i + 1].leadingSpaces)) != nil) {
                body.append(l)  // lazy continuation
            } else {
                break
            }
            previousBlank = false
            i += 1
        }
        return parseNested(body[...])
    }

    // MARK: Lists

    private mutating func parseList(_ lines: ArraySlice<String>, from i: inout Int) -> RawBlock {
        guard let first = ListMarker(lines[i].droppingLeadingSpaces(lines[i].leadingSpaces)) else {
            return .paragraph(lines[i])
        }
        var items: [(checkbox: Bool?, blocks: [RawBlock])] = []
        var tight = true
        var blankBetweenItems = false

        while i < lines.endIndex {
            let line = lines[i]
            let indent = line.leadingSpaces
            guard indent < 4 else { break }
            let trimmed = line.droppingLeadingSpaces(indent)
            guard let marker = ListMarker(trimmed), marker.isSameType(as: first),
                  !Self.isThematicBreak(trimmed) else { break }
            if blankBetweenItems { tight = false }

            let contentIndent = indent + marker.contentOffset
            var itemLines: [String] = [String(trimmed.dropFirst(min(marker.contentOffset, trimmed.count)))]
            i += 1
            // An item whose marker line is empty starts on the next line; if that line is blank,
            // the item stays empty (an item can begin with at most one blank line).
            let startsEmpty = itemLines[0].isBlankLine
            if startsEmpty { itemLines.removeAll() }
            var emptyItemClosed = false
            if startsEmpty, i < lines.endIndex, lines[i].isBlankLine {
                emptyItemClosed = true
                while i < lines.endIndex, lines[i].isBlankLine { i += 1 }
            }
            var previousBlank = false
            var openFence: Fence? = itemLines.first.flatMap { Fence(Substring($0)) }
            while !emptyItemClosed, i < lines.endIndex {
                let l = lines[i]
                if l.isBlankLine {
                    itemLines.append("")
                    previousBlank = true
                    i += 1
                    continue
                }
                let li = l.leadingSpaces
                if li >= contentIndent {
                    let content = String(l.droppingLeadingSpaces(contentIndent))
                    itemLines.append(content)
                    updateFence(&openFence, with: content)
                    previousBlank = false
                    i += 1
                    continue
                }
                if let fence = openFence {
                    // Inside an under-indented fenced block: keep going until it closes.
                    itemLines.append(String(l.droppingLeadingSpaces(li)))
                    if fence.isClosing(l) { openFence = nil }
                    i += 1
                    continue
                }
                if previousBlank || itemLines.isEmpty { break }
                if !startsBlock(l) {
                    itemLines.append(Self.lazyContinuation(l))
                    i += 1
                    continue
                }
                break
            }
            var trailingBlank = emptyItemClosed
            while itemLines.last?.isBlankLine == true {
                itemLines.removeLast()
                trailingBlank = true
            }
            blankBetweenItems = trailingBlank
            if Self.hasInternalBlankLine(itemLines) { tight = false }

            var checkbox: Bool?
            if gitHubExtensions, let firstLine = itemLines.first {
                let lower = firstLine.lowercased()
                if lower.hasPrefix("[ ] ") || lower == "[ ]" {
                    checkbox = false
                    itemLines[0] = String(firstLine.dropFirst(min(4, firstLine.count)))
                } else if lower.hasPrefix("[x] ") || lower == "[x]" {
                    checkbox = true
                    itemLines[0] = String(firstLine.dropFirst(min(4, firstLine.count)))
                }
            }
            items.append((checkbox, parseNested(itemLines[...])))
        }
        return .list(ordered: first.ordered, start: first.number, tight: tight, items: items)
    }

    private func updateFence(_ fence: inout Fence?, with line: String) {
        if let f = fence {
            if f.isClosing(line) { fence = nil }
        } else {
            fence = Fence(Substring(line).droppingLeadingSpaces(line.leadingSpaces))
        }
    }

    /// Whether a blank line separates two of the item's own blocks, which makes the list loose.
    /// Blank lines inside a nested list (between its items, or within one) don't count: they
    /// make only the nested list loose.
    private static func hasInternalBlankLine(_ lines: [String]) -> Bool {
        var inFence: Fence?
        var sawBlank = false
        var nested: (marker: ListMarker, contentIndent: Int)?
        for line in lines {
            if let f = inFence {
                if f.isClosing(line) { inFence = nil }
                continue
            }
            if line.isBlankLine { sawBlank = true; continue }
            let indent = line.leadingSpaces
            let trimmed = line.droppingLeadingSpaces(indent)
            let marker = indent < 4 ? ListMarker(trimmed) : nil
            if sawBlank {
                sawBlank = false
                guard let nested else { return true }
                let continuesNested = indent >= nested.contentIndent
                    || (marker.map { $0.isSameType(as: nested.marker) && !isThematicBreak(trimmed) } ?? false)
                if !continuesNested { return true }
            }
            if let marker, !isThematicBreak(trimmed) {
                if nested == nil || indent < nested!.contentIndent { nested = (marker, indent + marker.contentOffset) }
            }
            inFence = Fence(trimmed)
        }
        return false
    }

    /// A lazy continuation line, which can only continue a paragraph. Lines that would read as
    /// something else when the container's content is parsed (`===` or `--` underlines, or
    /// indented lines such as `    - e`) are indented so they stay paragraph text.
    static func lazyContinuation(_ line: String) -> String {
        let indent = line.leadingSpaces
        let trimmed = line.droppingLeadingSpaces(indent)
        if indent >= 4 || setextLevel(trimmed) != nil { return "    " + trimmed }
        return String(trimmed)
    }

    // MARK: Footnote definitions

    /// `[^label]: text`, with continuation paragraphs indented by four spaces.
    static func footnoteDefinition(_ line: Substring) -> (label: String, firstLine: String)? {
        guard line.hasPrefix("[^"), let close = line.firstIndex(of: "]") else { return nil }
        let label = line[line.index(line.startIndex, offsetBy: 2)..<close]
        let colon = line.index(after: close)
        guard !label.isEmpty, !label.contains(where: \.isWhitespace), colon < line.endIndex, line[colon] == ":" else {
            return nil
        }
        let rest = line[line.index(after: colon)...].drop(while: { $0 == " " })
        return (String(label), String(rest))
    }

    private mutating func parseFootnote(label: String, firstLine: String, lines: ArraySlice<String>, from i: inout Int) {
        var noteLines = [firstLine]
        var previousBlank = false
        while i < lines.endIndex {
            let l = lines[i]
            if l.isBlankLine {
                noteLines.append("")
                previousBlank = true
            } else if l.leadingSpaces >= 4 {
                noteLines.append(String(l.droppingLeadingSpaces(4)))
                previousBlank = false
            } else if !previousBlank, !startsBlock(l) {
                noteLines.append(String(l.droppingLeadingSpaces(l.leadingSpaces)))  // lazy continuation
            } else {
                break
            }
            i += 1
        }
        while noteLines.last?.isBlankLine == true { noteLines.removeLast() }
        let key = Footnote.normalize(label)
        let blocks = parseNested(noteLines[...])
        if footnotes[key] == nil { footnotes[key] = blocks }
    }

    // MARK: Link reference definitions

    /// Removes `[label]: destination "title"` definitions from the start of a paragraph. A
    /// definition may spread over several lines: the label, destination and title can each wrap.
    mutating func extractReferences(from paragraph: [String]) -> [String] {
        var lines = paragraph[...]
        while lines.first?.hasPrefix("[") == true, let ref = Self.reference(atStartOf: lines) {
            let key = Self.normalizeLabel(ref.label)
            if references[key] == nil {
                references[key] = LinkReference(destination: ref.destination, title: ref.title)
            }
            lines = lines.dropFirst(ref.lineCount)
        }
        return Array(lines)
    }

    static func normalizeLabel(_ label: String) -> String {
        label.folding(options: .caseInsensitive, locale: nil)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    typealias ReferenceDefinition = (label: String, destination: String, title: String?, lineCount: Int)

    /// The link reference definition at the start of `lines`, and how many lines it takes.
    static func reference(atStartOf lines: ArraySlice<String>) -> ReferenceDefinition? {
        // Nearly every definition is one or two lines long. Only when reading ran into the end of
        // those few lines is a longer stretch tried; more than 64 lines isn't worth looking at.
        var ranOut = false
        let short = parseReference(lines.prefix(3), ranOut: &ranOut)
        guard ranOut, lines.count > 3 else { return short }
        return parseReference(lines.prefix(64), ranOut: &ranOut)
    }

    /// Reads a definition from `lines`. `ranOut` is set when the answer could change with more lines.
    private static func parseReference(_ lines: ArraySlice<String>, ranOut: inout Bool) -> ReferenceDefinition? {
        let text = Array(lines.joined(separator: "\n"))
        var i = 0
        var reachedEnd = false
        defer { ranOut = reachedEnd }
        func at(_ k: Int) -> Character? {
            if k < text.count { return text[k] }
            reachedEnd = true
            return nil
        }
        func isEscapable(_ c: Character?) -> Bool { c.map { $0.isASCII && ($0.isPunctuation || $0.isSymbol) } ?? false }
        /// Skips spaces, tabs and at most one line break. Returns false on a second line break.
        func skipSpace() -> Bool {
            var newlines = 0
            while let c = at(i), c == " " || c == "\t" || c == "\n" {
                if c == "\n" { newlines += 1 }
                if newlines > 1 { return false }
                i += 1
            }
            return true
        }
        /// Whether only spaces and tabs remain on the line at `k`; returns the end of that line.
        func lineEnd(from k: Int) -> Int? {
            var k = k
            while let c = at(k), c == " " || c == "\t" { k += 1 }
            return at(k) == nil || at(k) == "\n" ? k : nil
        }

        guard at(0) == "[" else { return nil }
        i = 1
        var label = ""
        while let c = at(i), c != "]" {
            if c == "[" { return nil }
            if c == "\\", isEscapable(at(i + 1)) { label.append(c); label.append(text[i + 1]); i += 2; continue }
            label.append(c)
            i += 1
            if label.count > 999 { return nil }
        }
        guard at(i) == "]", at(i + 1) == ":", !label.allSatisfy(\.isWhitespace), !label.hasPrefix("^") else { return nil }
        i += 2
        guard skipSpace() else { return nil }

        var destination = ""
        if at(i) == "<" {
            i += 1
            while let c = at(i), c != ">" {
                if c == "<" || c == "\n" { return nil }
                if c == "\\", isEscapable(at(i + 1)) { destination.append(c); destination.append(text[i + 1]); i += 2; continue }
                destination.append(c)
                i += 1
            }
            guard at(i) == ">" else { return nil }
            i += 1
            if let c = at(i), c != " ", c != "\t", c != "\n" { return nil }
        } else {
            var depth = 0
            while let c = at(i), c != " ", c != "\t", c != "\n", !(c.asciiValue.map { $0 < 0x20 || $0 == 0x7F } ?? false) {
                if c == "\\", isEscapable(at(i + 1)) { destination.append(c); destination.append(text[i + 1]); i += 2; continue }
                if c == "(" { depth += 1 }
                if c == ")" {
                    if depth == 0 { break }
                    depth -= 1
                }
                destination.append(c)
                i += 1
            }
            guard !destination.isEmpty, depth == 0 else { return nil }
        }
        let afterDestination = i

        func result(title: String?, end: Int) -> (String, String, String?, Int) {
            let lineCount = text[..<end].filter { $0 == "\n" }.count + 1
            return (label, Entities.unescapeAndDecode(destination), title.map(Entities.unescapeAndDecode), lineCount)
        }

        // A title, separated from the destination by whitespace, may follow on the same line or the next.
        if skipSpace(), i > afterDestination, let open = at(i), open == "\"" || open == "'" || open == "(" {
            let close: Character = open == "(" ? ")" : open
            i += 1
            var title = ""
            var closed = false
            while let c = at(i) {
                if c == close { closed = true; i += 1; break }
                if open == "(" && c == "(" { break }
                if c == "\\", isEscapable(at(i + 1)) { title.append(c); title.append(text[i + 1]); i += 2; continue }
                title.append(c)
                i += 1
            }
            if closed, let end = lineEnd(from: i) { return result(title: title, end: end) }
        }
        // No valid title: the definition ends with the destination, if nothing else is on its line.
        guard let end = lineEnd(from: afterDestination) else { return nil }
        return result(title: nil, end: end)
    }

    // MARK: Line classification

    static func atxHeading(_ line: Substring) -> (Int, String)? {
        var level = 0
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == "#", level < 7 {
            level += 1
            idx = line.index(after: idx)
        }
        guard (1...6).contains(level) else { return nil }
        if idx < line.endIndex, line[idx] != " " { return nil }
        var text = line[idx...].trimmingCharacters(in: .whitespaces)
        // Closing sequence: trailing #s preceded by a space.
        if let lastNonHash = text.lastIndex(where: { $0 != "#" }) {
            let tail = text[text.index(after: lastNonHash)...]
            if !tail.isEmpty, text[lastNonHash] == " " {
                text = String(text[...lastNonHash]).trimmingCharacters(in: .whitespaces)
            }
        } else {
            text = ""
        }
        return (level, text)
    }

    static func setextLevel(_ line: Substring) -> Int? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let f = t.first, f == "=" || f == "-" else { return nil }
        guard t.allSatisfy({ $0 == f }) else { return nil }
        return f == "=" ? 1 : 2
    }

    static func isThematicBreak(_ line: Substring) -> Bool {
        guard let f = line.first, f == "-" || f == "*" || f == "_" else { return false }
        var count = 0
        for ch in line {
            if ch == f { count += 1 } else if ch != " " && ch != "\t" { return false }
        }
        return count >= 3
    }

    /// Whether a line starts a non-paragraph block (used to end lazy continuations).
    func startsBlock(_ line: String) -> Bool {
        let indent = line.leadingSpaces
        guard indent < 4 else { return false }
        let t = line.droppingLeadingSpaces(indent)
        return Fence(t) != nil
            || Self.atxHeading(t) != nil
            || Self.isThematicBreak(t)
            || t.hasPrefix(">")
            || ListMarker(t) != nil
            || (gitHubExtensions && Self.footnoteDefinition(t) != nil)
            || (mathBlocks && t.hasPrefix("$$"))
            || (extendedSyntax && Self.definitionMarker(t) != nil)
            || (rawHTML && t.hasPrefix("<") && HTMLSupport.isBlockStart(t) && !t.hasPrefix("<a"))
    }

    /// `$$ … $$` display math, on one line or several: its LaTeX and the line after it. An opening
    /// `$$` with no closing one before a blank line (or within 200 lines) isn't math.
    static func displayMath(_ lines: ArraySlice<String>, from start: Int) -> (String, Int)? {
        let first = lines[start].trimmingCharacters(in: .whitespaces).dropFirst(2)
        if first.hasSuffix("$$"), first.count >= 3 {
            return (String(first.dropLast(2)).trimmingCharacters(in: .whitespaces), start + 1)
        }
        guard !first.contains("$$") else { return nil }
        var body = first.isEmpty ? [] : [String(first)]
        var k = start + 1
        while k < lines.endIndex, k - start <= 200 {
            let line = lines[k]
            if line.isBlankLine { return nil }
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasSuffix("$$") {
                let last = t.dropLast(2)
                if !last.isEmpty { body.append(String(last)) }
                return (body.joined(separator: "\n"), k + 1)
            }
            body.append(t)
            k += 1
        }
        return nil
    }

    static func tableDelimiterRow(_ line: String) -> [TableAlignment]? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.utf8.contains(0x2D), t.utf8.allSatisfy({ $0 == 0x7C || $0 == 0x3A || $0 == 0x2D || $0 == 0x20 }) else { return nil }
        guard t.utf8.contains(0x7C) || t.utf8.contains(0x3A) else { return nil }
        let cells = splitTableRow(t)
        guard !cells.isEmpty else { return nil }
        var result: [TableAlignment] = []
        for cell in cells {
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard c.utf8.contains(0x2D) else { return nil }
            let left = c.hasPrefix(":"), right = c.hasSuffix(":")
            result.append(left && right ? .center : left ? .left : right ? .right : .none)
        }
        return result
    }

    /// Splits a table row on unescaped pipes that aren't inside code spans.
    static func splitTableRow(_ row: String) -> [String] {
        var s = Substring(row.trimmingCharacters(in: .whitespaces))
        if s.hasPrefix("|") { s = s.dropFirst() }
        if s.hasSuffix("|") && !s.hasSuffix("\\|") { s = s.dropLast() }
        var cells: [String] = []
        var current = ""
        var backticks = 0  // length of the open code span's backtick run, 0 if none
        var i = s.startIndex
        while i < s.endIndex {
            let ch = s[i]
            if ch == "\\", s.index(after: i) < s.endIndex, s[s.index(after: i)] == "|" {
                current.append("|")
                i = s.index(i, offsetBy: 2)
                continue
            }
            if ch == "`" {
                var run = 0
                var j = i
                while j < s.endIndex, s[j] == "`" { run += 1; j = s.index(after: j) }
                if backticks == 0 {
                    // Only open a span if a closing run exists later.
                    if s[j...].contains(String(repeating: "`", count: run)) { backticks = run }
                } else if run == backticks {
                    backticks = 0
                }
                current += String(repeating: "`", count: run)
                i = j
                continue
            }
            if ch == "|", backticks == 0 {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
            i = s.index(after: i)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}

// MARK: - Fences and list markers

struct Fence {
    let character: Character
    let length: Int
    let language: String?

    init?(_ line: Substring) {
        guard let f = line.first, f == "`" || f == "~" else { return nil }
        let run = line.prefix(while: { $0 == f }).count
        guard run >= 3 else { return nil }
        let info = line.dropFirst(run).trimmingCharacters(in: .whitespaces)
        if f == "`", info.utf8.contains(0x60) { return nil }
        character = f
        length = run
        let word = Entities.unescapeAndDecode(info)
            .split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init)
        language = word.map { $0.lowercased() }.flatMap { $0.isEmpty ? nil : $0 }
    }

    func isClosing(_ line: String) -> Bool {
        let indent = line.leadingSpaces
        guard indent < 4 else { return false }
        let t = line.droppingLeadingSpaces(indent)
        let run = t.prefix(while: { $0 == character }).count
        guard run >= length else { return false }
        return t.dropFirst(run).allSatisfy { $0 == " " || $0 == "\t" }
    }
}

struct ListMarker {
    let ordered: Bool
    let bullet: Character   // '-', '+', '*' or the ordered delimiter '.' / ')'
    let number: Int
    let contentOffset: Int
    let isEmptyItem: Bool

    init?(_ line: Substring) {
        guard let first = line.first else { return nil }
        var markerWidth: Int
        if first == "-" || first == "+" || first == "*" {
            ordered = false
            bullet = first
            number = 1
            markerWidth = 1
        } else if first.isASCII, first.isNumber {
            let digits = line.prefix(while: { $0.isASCII && $0.isNumber })
            guard digits.count <= 9 else { return nil }
            let delimIndex = line.index(line.startIndex, offsetBy: digits.count)
            guard delimIndex < line.endIndex, line[delimIndex] == "." || line[delimIndex] == ")" else { return nil }
            ordered = true
            bullet = line[delimIndex]
            number = Int(digits) ?? 1
            markerWidth = digits.count + 1
        } else {
            return nil
        }
        let rest = line.dropFirst(markerWidth)
        if rest.isEmpty || rest.allSatisfy({ $0 == " " }) {
            isEmptyItem = true
            contentOffset = markerWidth + 1
            return
        }
        guard rest.first == " " else { return nil }
        isEmptyItem = false
        let spaces = rest.prefix(while: { $0 == " " }).count
        contentOffset = markerWidth + (spaces > 4 ? 1 : spaces)
    }

    func isSameType(as other: ListMarker) -> Bool {
        ordered == other.ordered && bullet == other.bullet
    }
}

// MARK: - String helpers

extension StringProtocol {
    // These run on every line, most of them several times, so they read bytes, not characters.

    var isBlankLine: Bool { utf8.allSatisfy { $0 == 0x20 || $0 == 0x09 } }

    var leadingSpaces: Int {
        var count = 0
        for byte in utf8 {
            if byte == 0x20 { count += 1 } else { break }
        }
        return count
    }

    func droppingLeadingSpaces(_ n: Int) -> SubSequence {
        let bytes = utf8
        var idx = bytes.startIndex
        var dropped = 0
        while dropped < n, idx < bytes.endIndex, bytes[idx] == 0x20 {
            idx = bytes.index(after: idx)
            dropped += 1
        }
        return self[idx...]
    }

    /// The text without the spaces and tabs at its end.
    var droppingTrailingSpaces: String {
        let bytes = utf8
        var idx = bytes.startIndex, end = idx
        while idx < bytes.endIndex {
            let byte = bytes[idx]
            idx = bytes.index(after: idx)
            if byte != 0x20, byte != 0x09 { end = idx }
        }
        return String(self[..<end])
    }
}
