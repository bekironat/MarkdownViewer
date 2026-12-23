import Foundation

/// How a document is written as HTML. See ``MarkdownDocument/html(options:)``.
public struct HTMLOptions: Sendable, Hashable {
    /// The document's web address. Relative links and images are written as absolute URLs from
    /// here, so they still work when the HTML is saved or shown somewhere else. Ignored unless it's
    /// an `http` or `https` address, so a local file's path never ends up in the HTML.
    public var baseURL: URL?
    /// Writes code with a `<span class="hl-keyword">` around each token ``SyntaxHighlighter``
    /// recognises. ``defaultStylesheet`` colours them.
    public var highlightsCode: Bool
    /// Put before every `id`, and before the `#anchor` links that point to them. Set it when a
    /// page shows several documents, or has `id`s of its own that a document mustn't take.
    public var idPrefix: String

    public init(baseURL: URL? = nil, highlightsCode: Bool = true, idPrefix: String = "") {
        self.baseURL = baseURL
        self.highlightsCode = highlightsCode
        self.idPrefix = idPrefix
    }
}

extension MarkdownDocument {
    /// The document as an HTML fragment, to place inside a page of your own.
    ///
    /// The output is safe to show whatever the Markdown was: text and attributes are escaped,
    /// links that could run a script (`javascript:`, `data:`…) become plain text, and of the
    /// document's own HTML only simple formatting tags such as `<kbd>` are written, without
    /// attributes. Images still load from wherever the document says; parse with
    /// ``MarkdownParser/Options/untrusted`` to turn them into links.
    ///
    /// Math is written as LaTeX between `\(…\)` or `\[…\]`, and Mermaid diagrams as their source
    /// in `<pre class="mermaid">`: the forms KaTeX's auto-render, MathJax and Mermaid look for.
    /// Front matter is left out.
    public func html(options: HTMLOptions = HTMLOptions()) -> String {
        HTMLWriter.write(blocks, options: options)
    }

    /// The document as a complete HTML page, ready to save as a file.
    ///
    /// The page has no scripts and, apart from the document's images, loads nothing.
    ///
    /// - Parameters:
    ///   - title: The page's title. Defaults to the document's ``title``.
    ///   - language: The document's language, such as `en`, for screen readers and hyphenation.
    ///   - stylesheet: CSS for the page. Trusted: don't build it from the document's text.
    ///   - head: HTML added to the page's `<head>`, such as KaTeX or Mermaid scripts. Also trusted.
    ///   - options: How the document itself is written.
    public func htmlPage(title: String? = nil, language: String? = nil,
                         stylesheet: String = HTMLOptions.defaultStylesheet, head: String = "",
                         options: HTMLOptions = HTMLOptions()) -> String {
        var page = "<!DOCTYPE html>\n<html"
        if let language { page += " lang=\"" + HTMLWriter.escape(language) + "\"" }
        page += """
        >
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(HTMLWriter.escape(title ?? self.title ?? "Untitled"))</title>

        """
        if !stylesheet.isEmpty { page += "<style>\n" + stylesheet + "\n</style>\n" }
        if !head.isEmpty { page += head + "\n" }
        return page + "</head>\n<body>\n<main class=\"markdown\">\n" + html(options: options) + "</main>\n</body>\n</html>\n"
    }
}

/// Writes blocks as HTML, laid out the way cmark and cmark-gfm do so that the spec examples can
/// check it.
struct HTMLWriter {
    /// What only the spec tests change.
    struct Mode {
        /// Writes HTML the parser left as source unchanged, as the specs expect. Unsafe.
        var passesRawHTML = false
        var headingIDs = true
        var filtersURLs = true
        static let spec = Mode(passesRawHTML: true, headingIDs: false, filtersURLs: false)
    }

    private let options: HTMLOptions
    private let mode: Mode
    private var out = ""
    private var usedIDs: Set<String> = []
    private var tabSets = 0

    private init(options: HTMLOptions, mode: Mode) {
        self.options = options
        self.mode = mode
    }

    static func write(_ blocks: [MarkdownBlock], options: HTMLOptions, mode: Mode = Mode()) -> String {
        var writer = HTMLWriter(options: options, mode: mode)
        writer.blocks(blocks)
        writer.newLine()
        return writer.out
    }

    // MARK: Blocks

    /// Starts a new line unless the output is empty or already ends with one, as cmark's `cr()`.
    private mutating func newLine() {
        if let last = out.utf8.last, last != UInt8(ascii: "\n") { out += "\n" }
    }

    private mutating func blocks(_ blocks: [MarkdownBlock], tight: Bool = false) {
        var i = 0
        while i < blocks.count {
            guard case .footnote = blocks[i] else {
                block(blocks[i], tight: tight)
                i += 1
                continue
            }
            // Footnotes come one after another at the end of the document: one list for all of them.
            newLine()
            out += "<section class=\"footnotes\""
            // The anchor the parser gives them in the outline.
            id("footnotes")
            out += ">\n<ol>\n"
            while i < blocks.count, case .footnote(let note) = blocks[i] {
                footnote(note)
                i += 1
            }
            out += "</ol>\n</section>\n"
        }
    }

    private mutating func block(_ block: MarkdownBlock, tight: Bool) {
        if case .paragraph(let content) = block, tight {
            inlines(content)
            return
        }
        newLine()
        switch block {
        case .heading(let level, let content, let anchor):
            let level = min(max(level, 1), 6)
            out += "<h\(level)"
            if mode.headingIDs { id(anchor) }
            out += ">"
            inlines(content)
            out += "</h\(level)>\n"
        case .paragraph(let content):
            out += "<p>"
            inlines(content)
            out += "</p>\n"
        case .codeBlock(let language, let code):
            codeBlock(language: language, code: code)
        case .blockQuote(let children, let callout):
            if let callout {
                alert(classes: Self.alertClasses(callout), title: [.text(callout.rawValue.capitalized)], blocks: children)
            } else {
                container("<blockquote>", children, "</blockquote>")
            }
        case .list(let list):
            self.list(list)
        case .table(let table):
            self.table(table)
        case .thematicBreak:
            out += "<hr />\n"
        case .html(let source):
            if mode.passesRawHTML {
                out += source
                newLine()
            } else {
                // Nothing in it is visible, but links may point to its anchors.
                for name in HTMLSupport.anchorNames(in: source) { anchor(name) }
            }
        case .frontMatter:
            break
        case .footnote(let note):
            footnote(note)
        case .container(let alignment, let children):
            switch alignment {
            case .leading: container("<div>", children, "</div>")
            case .center: container("<div align=\"center\">", children, "</div>")
            case .trailing: container("<div align=\"right\">", children, "</div>")
            }
        case .details(let summary, let children, let isOpen):
            details(attributes: "", summary: summary, blocks: children, isOpen: isOpen)
        case .definitionList(let items):
            out += "<dl>\n"
            for item in items {
                out += "<dt>"
                inlines(item.term)
                out += "</dt>\n"
                for definition in item.definitions {
                    out += "<dd>"
                    blocks(definition, tight: definition.count == 1)
                    out += "</dd>\n"
                }
            }
            out += "</dl>\n"
        case .admonition(let note):
            admonition(note)
        case .tabs(let tabs, let selected):
            // Sections that share a `name` close each other, so tabs work without a script.
            tabSets += 1
            let name = Self.escape(options.idPrefix) + "tabs-\(tabSets)"
            out += "<div class=\"tabs\">\n"
            for (index, tab) in tabs.enumerated() {
                details(attributes: " name=\"\(name)\"", summary: tab.title, blocks: tab.blocks, isOpen: index == selected)
            }
            out += "</div>\n"
        }
    }

    private mutating func container(_ open: String, _ children: [MarkdownBlock], _ close: String) {
        out += open + "\n"
        blocks(children)
        newLine()
        out += close + "\n"
    }

    private mutating func details(attributes: String, summary: [MarkdownInline], blocks children: [MarkdownBlock], isOpen: Bool) {
        out += "<details" + attributes + (isOpen ? " open" : "") + ">\n<summary>"
        inlines(summary)
        out += "</summary>\n"
        blocks(children)
        newLine()
        out += "</details>\n"
    }

    /// GitHub's markup for alerts, so its stylesheets work on them too.
    private mutating func alert(classes: String, title: [MarkdownInline], blocks children: [MarkdownBlock]) {
        out += "<div class=\"\(classes)\">\n"
        if !title.isEmpty {
            out += "<p class=\"markdown-alert-title\">"
            inlines(title)
            out += "</p>\n"
        }
        blocks(children)
        newLine()
        out += "</div>\n"
    }

    private static func alertClasses(_ callout: Callout?) -> String {
        "markdown-alert" + (callout.map { " markdown-alert-" + $0.rawValue } ?? "")
    }

    private mutating func admonition(_ note: Admonition) {
        var classes = Self.alertClasses(note.style) + " admonition"
        let kind = note.kind.unicodeScalars.filter { $0.isASCII && ($0.properties.isAlphabetic || "0123456789-_".unicodeScalars.contains($0)) }
        if !kind.isEmpty { classes += " admonition-" + String(String.UnicodeScalarView(kind)) }
        if note.collapsible {
            let title = note.title.isEmpty ? [.text(note.kind.capitalized)] : note.title
            details(attributes: " class=\"\(classes)\"", summary: title, blocks: note.blocks, isOpen: note.isOpen)
        } else {
            alert(classes: classes, title: note.title, blocks: note.blocks)
        }
    }

    private mutating func codeBlock(language: String?, code: String) {
        if language == "math" {
            out += "<div class=\"math\">\\[" + Self.escape(code) + "\\]</div>\n"
            return
        }
        if language == "mermaid" {
            out += "<pre class=\"mermaid\">" + Self.escape(code) + "</pre>\n"
            return
        }
        out += "<pre><code"
        if let language, !language.isEmpty { out += " class=\"language-" + Self.escape(language) + "\"" }
        out += ">"
        if options.highlightsCode {
            for segment in SyntaxHighlighter.highlight(code, language: language) {
                if segment.kind == .plain {
                    out += Self.escape(segment.text)
                } else {
                    out += "<span class=\"hl-\(segment.kind)\">" + Self.escape(segment.text) + "</span>"
                }
            }
        } else {
            out += Self.escape(code)
        }
        // The parser keeps code without its final line break; cmark ends every line with one.
        if !code.isEmpty { out += "\n" }
        out += "</code></pre>\n"
    }

    private mutating func list(_ list: MarkdownList) {
        if list.ordered {
            out += list.start == 1 ? "<ol>\n" : "<ol start=\"\(list.start)\">\n"
        } else {
            out += "<ul>\n"
        }
        for item in list.items {
            newLine()
            out += "<li>"
            if let checked = item.checkbox {
                out += checked ? "<input checked=\"\" disabled=\"\" type=\"checkbox\"> "
                               : "<input disabled=\"\" type=\"checkbox\"> "
            }
            blocks(item.blocks, tight: list.tight)
            out += "</li>\n"
        }
        out += list.ordered ? "</ol>\n" : "</ul>\n"
    }

    private mutating func table(_ table: MarkdownTable) {
        out += "<table>\n<thead>\n"
        row("th", table.header, table.alignments)
        out += "</thead>\n"
        if !table.rows.isEmpty {
            out += "<tbody>\n"
            for cells in table.rows { row("td", cells, table.alignments) }
            out += "</tbody>\n"
        }
        out += "</table>\n"
    }

    private mutating func row(_ tag: String, _ cells: [[MarkdownInline]], _ alignments: [TableAlignment]) {
        out += "<tr>\n"
        for (column, cell) in cells.enumerated() {
            switch column < alignments.count ? alignments[column] : .none {
            case .none: out += "<\(tag)>"
            case .left: out += "<\(tag) align=\"left\">"
            case .center: out += "<\(tag) align=\"center\">"
            case .right: out += "<\(tag) align=\"right\">"
            }
            inlines(cell)
            out += "</\(tag)>\n"
        }
        out += "</tr>\n"
    }

    private mutating func footnote(_ note: Footnote) {
        out += "<li value=\"\(note.number)\""
        id(Footnote.anchor(for: note.label))
        out += ">\n"
        let back = " <a class=\"footnote-back\" href=\"" + fragment(Footnote.referenceAnchor(for: note.label))
            + "\" aria-label=\"Back to reference \(note.number)\">\u{21A9}\u{FE0E}</a>"
        if case .paragraph(let content)? = note.blocks.last {
            blocks(Array(note.blocks.dropLast()))
            newLine()
            out += "<p>"
            inlines(content)
            out += back + "</p>\n"
        } else {
            blocks(note.blocks)
            newLine()
            out += "<p>" + back + "</p>\n"
        }
        out += "</li>\n"
    }

    // MARK: Inlines

    private mutating func inlines(_ content: [MarkdownInline]) {
        // Formatting tags opened in this run. Closing them here keeps the output well formed
        // whatever the document's own tags do.
        var open: [String] = []
        var i = 0
        while i < content.count {
            if case .html(let tag) = content[i], !mode.passesRawHTML {
                formattingTag(tag, open: &open)
            } else if let (light, dark, next) = Self.appearancePair(content, at: i) {
                picture(light: light, dark: dark)
                i = next
                continue
            } else {
                inline(content[i])
            }
            i += 1
        }
        for name in open.reversed() { out += "</\(name)>" }
    }

    private mutating func inline(_ inline: MarkdownInline) {
        switch inline {
        case .text(let text): out += Self.escape(text)
        case .code(let code): out += "<code>" + Self.escape(code) + "</code>"
        case .emphasis(let content): wrap("em", content)
        case .strong(let content): wrap("strong", content)
        case .strikethrough(let content): wrap("del", content)
        case .link(let destination, let title, let content):
            guard let url = linkURL(destination) else {
                inlines(content)
                return
            }
            out += "<a href=\"" + url + "\""
            if let title { out += " title=\"" + Self.escape(title) + "\"" }
            out += ">"
            inlines(content)
            out += "</a>"
        case .image: image(inline)
        case .softBreak: out += "\n"
        case .lineBreak: out += "<br />\n"
        case .html(let source): out += source
        case .anchor(let name): anchor(name)
        case .footnoteReference(let label, let number):
            out += "<sup class=\"footnote-ref\"><a href=\"" + fragment(Footnote.anchor(for: label)) + "\""
            // Only the first reference: the footnote links back to that one.
            id(Footnote.referenceAnchor(for: label))
            out += ">\(number)</a></sup>"
        case .math(let latex): out += "<span class=\"math\">\\(" + Self.escape(latex) + "\\)</span>"
        case .mark(let mark, let content):
            switch mark {
            case .highlight: wrap("mark", content)
            case .superscript: wrap("sup", content)
            case .inserted: wrap("ins", content)
            }
        case .abbreviation(let text, let title):
            out += "<abbr title=\"" + Self.escape(title) + "\">" + Self.escape(text) + "</abbr>"
        }
    }

    private mutating func wrap(_ tag: String, _ content: [MarkdownInline]) {
        out += "<\(tag)>"
        inlines(content)
        out += "</\(tag)>"
    }

    /// Tags that only format text. Others in a document's inline HTML are left out.
    private static let formattingTags: Set<String> = [
        "b", "big", "cite", "code", "del", "em", "i", "ins", "kbd", "mark", "q", "s", "samp", "small", "strike",
        "strong", "sub", "sup", "tt", "u", "var",
    ]

    private mutating func formattingTag(_ tag: String, open: inout [String]) {
        guard let name = HTMLSupport.tagName(in: Substring(tag)), Self.formattingTags.contains(name) else { return }
        if !tag.hasPrefix("</") {
            open.append(name)
            out += "<\(name)>"
        } else if let index = open.lastIndex(of: name) {
            for inner in open[index...].reversed() { out += "</\(inner)>" }
            open.removeSubrange(index...)
        }
    }

    // MARK: Images

    private static let darkSuffix = "#gh-dark-mode-only"
    private static let lightSuffix = "#gh-light-mode-only"

    /// A light image and its dark version side by side, as `<picture>` and GitHub's
    /// `#gh-dark-mode-only` give, and the index after them.
    private static func appearancePair(_ content: [MarkdownInline], at i: Int) -> (MarkdownInline, MarkdownInline, Int)? {
        guard case .image(let first, _, _, _, _) = content[i],
              first.hasSuffix(lightSuffix) || first.hasSuffix(darkSuffix) else { return nil }
        var next = i + 1
        if next < content.count, content[next] == .softBreak { next += 1 }
        guard next < content.count, case .image(let second, _, _, _, _) = content[next] else { return nil }
        if first.hasSuffix(lightSuffix), second.hasSuffix(darkSuffix) { return (content[i], content[next], next + 1) }
        if first.hasSuffix(darkSuffix), second.hasSuffix(lightSuffix) { return (content[next], content[i], next + 1) }
        return nil
    }

    private mutating func picture(light: MarkdownInline, dark: MarkdownInline) {
        guard case .image(let source, _, _, _, _) = dark, let url = imageURL(source) else {
            image(light)
            return
        }
        // A comma separates the candidates of a `srcset`.
        out += "<picture><source media=\"(prefers-color-scheme: dark)\" srcset=\""
            + url.replacingOccurrences(of: ",", with: "%2C") + "\">"
        image(light, isPaired: true)
        out += "</picture>"
    }

    private mutating func image(_ image: MarkdownInline, isPaired: Bool = false) {
        guard case .image(let source, let alt, let title, let width, let height) = image else { return }
        guard let url = imageURL(source) else {
            out += Self.escape(alt)
            return
        }
        out += "<img src=\"" + url + "\" alt=\"" + Self.escape(alt) + "\""
        if let title { out += " title=\"" + Self.escape(title) + "\"" }
        if let width { out += " width=\"\(Int(width.rounded()))\"" }
        if let height { out += " height=\"\(Int(height.rounded()))\"" }
        if !isPaired {
            if source.hasSuffix(Self.darkSuffix) { out += " class=\"dark-only\"" }
            if source.hasSuffix(Self.lightSuffix) { out += " class=\"light-only\"" }
        }
        out += " />"
    }

    // MARK: Anchors and URLs

    /// Writes an `id` attribute, unless the name is empty or already used.
    private mutating func id(_ name: String) {
        guard !name.isEmpty, usedIDs.insert(name).inserted else { return }
        out += " id=\"" + Self.escape(options.idPrefix + name) + "\""
    }

    private mutating func anchor(_ name: String) {
        guard !name.isEmpty, !usedIDs.contains(name) else { return }
        // Not `<a>`: the anchor may be inside a link.
        out += "<span"
        id(name)
        out += "></span>"
    }

    private func fragment(_ anchor: String) -> String {
        "#" + Self.escape(Self.percentEncode(options.idPrefix + anchor))
    }

    /// An escaped `href`, or nil when the link isn't safe to follow.
    private func linkURL(_ destination: String) -> String? {
        if destination.hasPrefix("#") {
            // `#` alone goes to the top of the page.
            return destination == "#" ? "#" : fragment(String(destination.dropFirst()))
        }
        var destination = destination
        if let base = options.baseURL, RemoteMarkdown.isRemote(base), !Self.hasScheme(destination),
           let url = RemoteMarkdown.resolve(destination, against: base) {
            destination = RemoteMarkdown.browserURL(for: url).absoluteString
        }
        guard !mode.filtersURLs || Self.isSafe(destination, isImage: false) else { return nil }
        return Self.escape(Self.percentEncode(destination))
    }

    /// An escaped `src`, or nil when it isn't a safe image address.
    private func imageURL(_ source: String) -> String? {
        var source = source
        for suffix in [Self.darkSuffix, Self.lightSuffix] where source.hasSuffix(suffix) { source.removeLast(suffix.count) }
        if let base = options.baseURL, RemoteMarkdown.isRemote(base), !Self.hasScheme(source),
           let url = RemoteMarkdown.imageURL(source, base: base) {
            source = url.absoluteString
        }
        guard !mode.filtersURLs || Self.isSafe(source, isImage: true) else { return nil }
        return Self.escape(Self.percentEncode(source))
    }

    /// The scheme a browser would see: it skips spaces and control characters before the URL, and
    /// line breaks and tabs anywhere in it. Lowercased.
    private static func scheme(of url: String) -> String? {
        var scheme = ""
        for scalar in url.unicodeScalars {
            if scalar.value <= 0x20 || scalar.value == 0x7F { continue }
            if scalar == ":" { return scheme.lowercased() }
            if scalar == "/" || scalar == "?" || scalar == "#" { return nil }
            scheme.unicodeScalars.append(scalar)
        }
        return nil
    }

    private static func hasScheme(_ url: String) -> Bool { scheme(of: url) != nil }

    /// Refuses the schemes that run or show content of the link's own, as cmark's safe mode does.
    /// Images may be embedded, SVG too: a browser runs no scripts and loads nothing for one in `<img>`.
    static func isSafe(_ url: String, isImage: Bool) -> Bool {
        switch scheme(of: url) {
        case "javascript", "vbscript", "file", "blob", "about", "filesystem": return false
        case "data":
            let lower = url.lowercased()
            return isImage && ["data:image/png", "data:image/gif", "data:image/jpeg", "data:image/webp", "data:image/svg+xml"].contains {
                lower.hasPrefix($0 + ";") || lower.hasPrefix($0 + ",")
            }
        default: return true
        }
    }

    // MARK: Escaping

    /// Escapes text for an element's content or a quoted attribute. Works on scalars, not
    /// characters: a combining mark after `<` or `"` makes a different `Character`, but a browser
    /// still sees the `<` or `"`.
    static func escape(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == 0x26 || $0 == 0x3C || $0 == 0x3E || $0 == 0x22 }) else { return text }
        // Bytes are safe here: these four are ASCII, which never appears inside another character's bytes.
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count + text.utf8.count / 8)
        for byte in text.utf8 {
            switch byte {
            case 0x26: result.append(contentsOf: "&amp;".utf8)
            case 0x3C: result.append(contentsOf: "&lt;".utf8)
            case 0x3E: result.append(contentsOf: "&gt;".utf8)
            case 0x22: result.append(contentsOf: "&quot;".utf8)
            default: result.append(byte)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// Percent-encodes a URL as cmark's `houdini_escape_href` does: existing `%XX` escapes and
    /// URL punctuation stay, everything else is encoded byte by byte.
    static func percentEncode(_ url: String) -> String {
        let hex = Array("0123456789ABCDEF".utf8)
        var result: [UInt8] = []
        result.reserveCapacity(url.utf8.count)
        for byte in url.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: result.append(byte)
            case _ where urlPunctuation.contains(byte): result.append(byte)
            default:
                result.append(0x25)
                result.append(hex[Int(byte >> 4)])
                result.append(hex[Int(byte & 15)])
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static let urlPunctuation = Set("-_.+!*'(),%#@?=;:/&$~".utf8)
}

extension HTMLOptions {
    /// The stylesheet ``MarkdownDocument/htmlPage(title:language:stylesheet:head:options:)`` uses
    /// unless you give another. Follows the reader's light or dark appearance, and prints.
    public static let defaultStylesheet = """
    :root { color-scheme: light dark; --text: #1f2328; --muted: #59636e; --page: #fff; --link: #0969da;
      --line: #d1d9e0; --code: #f6f8fa; --stripe: #fafbfc; --mark: #ffe58f;
      --note: #0969da; --tip: #1a7f37; --important: #8250df; --warning: #9a6700; --caution: #cf222e;
      --keyword: #ad3da4; --type: #703daa; --string: #d12f1b; --number: #272ad8; --comment: #707f8c;
      --attribute: #947100; --function: #326d74; --macro: #78492a; --property: #3e8087; --variable: #0f68a0;
      --inserted: #1a7f37; --deleted: #cf222e; }
    @media (prefers-color-scheme: dark) {
      :root { --text: #e6e8eb; --muted: #9da5ae; --page: #16171a; --link: #6cb0ff;
        --line: #3a3d44; --code: #1c1d21; --stripe: #1a1b1f; --mark: #8a6d00;
        --note: #6cb0ff; --tip: #57c26a; --important: #b48cf5; --warning: #d9a83a; --caution: #ff7b72;
        --keyword: #ff7ab2; --type: #dabaff; --string: #ff8170; --number: #d9c97c; --comment: #7f8c98;
        --attribute: #cc9768; --function: #67b7a4; --macro: #ffa14f; --property: #6bdfff; --variable: #4eb0cc;
        --inserted: #7ee787; --deleted: #ff7b72; }
      .light-only { display: none; }
    }
    @media (prefers-color-scheme: light) { .dark-only { display: none; } }
    body { margin: 0; background: var(--page); color: var(--text); font: 17px/1.6 -apple-system, system-ui, sans-serif; }
    .markdown { max-width: 46rem; margin: 0 auto; padding: 2rem 1.25rem; overflow-wrap: break-word; }
    h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.8em 0 .6em; }
    h1, h2 { padding-bottom: .3em; border-bottom: 1px solid var(--line); }
    .markdown > :first-child { margin-top: 0; }
    a { color: var(--link); }
    img { max-width: 100%; height: auto; }
    hr { border: 0; border-top: 1px solid var(--line); margin: 2em 0; }
    code, kbd, samp, pre { font-family: ui-monospace, Menlo, Consolas, monospace; font-size: .88em; }
    code { background: var(--code); padding: .15em .35em; border-radius: 4px; }
    kbd { border: 1px solid var(--line); border-bottom-width: 2px; border-radius: 4px; padding: .1em .35em; }
    pre { background: var(--code); padding: 1em; border-radius: 8px; overflow-x: auto; line-height: 1.45; }
    pre code { background: none; padding: 0; font-size: 1em; }
    mark { background: var(--mark); color: inherit; }
    blockquote { margin: 1em 0; padding: 0 1em; border-left: 4px solid var(--line); color: var(--muted); }
    table { display: block; overflow-x: auto; border-collapse: collapse; margin: 1em 0; }
    th, td { border: 1px solid var(--line); padding: .4em .8em; }
    th { background: var(--code); }
    tbody tr:nth-child(even) { background: var(--stripe); }
    dt { font-weight: 600; }
    dd { margin: 0 0 .8em 1.5em; }
    li:has(> input[type=checkbox]) { list-style: none; }
    li > input[type=checkbox] { margin-left: -1.4em; }
    li > input[type=checkbox] + p { display: inline; }
    details { margin: 1em 0; }
    summary { cursor: pointer; font-weight: 600; }
    .tabs { border: 1px solid var(--line); border-radius: 8px; padding: 0 1em; }
    .math { font-family: ui-serif, Georgia, serif; }
    div.math { overflow-x: auto; text-align: center; margin: 1em 0; white-space: pre-wrap; }
    .markdown-alert { --tint: var(--muted); margin: 1em 0; padding: .6em 1em; border-left: 4px solid var(--tint); }
    .markdown-alert > :last-child { margin-bottom: 0; }
    .markdown-alert-title, .markdown-alert > summary { margin: 0 0 .4em; font-weight: 600; color: var(--tint); }
    .markdown-alert-note { --tint: var(--note); }
    .markdown-alert-tip { --tint: var(--tip); }
    .markdown-alert-important { --tint: var(--important); }
    .markdown-alert-warning { --tint: var(--warning); }
    .markdown-alert-caution { --tint: var(--caution); }
    .footnotes { margin-top: 3em; border-top: 1px solid var(--line); font-size: .9em; color: var(--muted); }
    .footnote-ref a, .footnote-back { text-decoration: none; }
    .hl-keyword, .hl-tag { color: var(--keyword); }
    .hl-type { color: var(--type); }
    .hl-string { color: var(--string); }
    .hl-number { color: var(--number); }
    .hl-comment, .hl-meta { color: var(--comment); }
    .hl-attribute, .hl-lifetime { color: var(--attribute); }
    .hl-function { color: var(--function); }
    .hl-macro, .hl-preprocessor { color: var(--macro); }
    .hl-property { color: var(--property); }
    .hl-variable { color: var(--variable); }
    .hl-inserted { color: var(--inserted); }
    .hl-deleted { color: var(--deleted); }
    @media print { .markdown { max-width: none; padding: 0; } pre { white-space: pre-wrap; } }
    """
}
