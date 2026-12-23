import Foundation

/// Generates heading anchors the way GitHub does, so `[x](#2-variables--constants)` links work.
public struct Slugger: Sendable {
    private var seen: [String: Int] = [:]

    /// Creates a slugger that has seen no headings yet.
    public init() {}

    /// The slug for a heading's text. A repeated slug gets `-1`, `-2`… as on GitHub.
    public mutating func slug(for text: String) -> String {
        let base = Self.baseSlug(text)
        if let count = seen[base] {
            seen[base] = count + 1
            let candidate = "\(base)-\(count)"
            seen[candidate] = seen[candidate] ?? 1
            return candidate
        }
        seen[base] = 1
        return base
    }

    /// Records an ID chosen by the author, so a later generated slug won't repeat it.
    public mutating func reserve(_ id: String) {
        if seen[id] == nil { seen[id] = 1 }
    }

    /// The slug for `text` before duplicates are numbered: lowercased, punctuation removed, spaces as hyphens.
    public static func baseSlug(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark,
                 .decimalNumber, .letterNumber, .otherNumber,
                 .connectorPunctuation:
                out.append(scalar)
            default:
                if scalar == " " { out.append("-") } else if scalar == "-" { out.append(scalar) }
            }
        }
        return String(out)
    }
}

enum HTMLSupport {
    /// Tags we recognise as HTML. Anything else in angle brackets (e.g. `Array<Float>`) stays literal text.
    static let knownTags: Set<String> = [
        "a", "abbr", "b", "big", "blockquote", "br", "center", "cite", "code", "dd", "del", "details", "div",
        "dl", "dt", "em", "figcaption", "figure", "font", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img",
        "ins", "kbd", "li", "mark", "ol", "p", "picture", "pre", "q", "s", "samp", "section", "small", "source",
        "span", "strike", "strong", "sub", "summary", "sup", "table", "tbody", "td", "th", "thead", "tr", "tt",
        "u", "ul", "var", "video",
    ]

    static let blockTags: Set<String> = [
        "a", "blockquote", "center", "details", "div", "dl", "figure", "h1", "h2", "h3", "h4", "h5", "h6", "hr",
        "img", "ol", "p", "picture", "pre", "section", "summary", "table", "ul", "video", "br",
    ]

    static func isBlockStart(_ line: Substring) -> Bool {
        if line.hasPrefix("<!--") { return true }
        guard let name = tagName(in: line) else { return false }
        return blockTags.contains(name)
    }

    /// The lower-cased tag name if `text` starts with an opening or closing tag.
    static func tagName(in text: Substring) -> String? {
        var s = text
        guard s.first == "<" else { return nil }
        s = s.dropFirst()
        if s.first == "/" { s = s.dropFirst() }
        let name = s.prefix(while: { $0.isLetter || $0.isNumber })
        guard let first = name.first, first.isLetter else { return nil }
        let after = s.dropFirst(name.count).first
        guard after == nil || after == " " || after == ">" || after == "/" || after == "\n" else { return nil }
        return name.lowercased()
    }

    private static func attributeRegex(_ name: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", options: [.caseInsensitive])
    }

    /// Compiling a pattern costs far more than using it, so the attributes looked up per tag are kept.
    private static let attributeRegexes: [String: NSRegularExpression] = {
        var regexes: [String: NSRegularExpression] = [:]
        for name in ["id", "name", "href", "title", "src"] { regexes[name] = attributeRegex(name) }
        return regexes
    }()

    static func attribute(_ name: String, in tag: String) -> String? {
        guard let regex = attributeRegexes[name] ?? attributeRegex(name) else { return nil }
        let ns = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1...3 {
            let r = match.range(at: group)
            if r.location != NSNotFound { return ns.substring(with: r) }
        }
        return nil
    }

    /// Names from `<a id="…">` / `<a name="…">` and `id` attributes on any tag.
    private static let openingTag = try? NSRegularExpression(pattern: "<[A-Za-z][^>]*>")

    static func anchorNames(in html: String) -> [String] {
        guard let regex = openingTag else { return [] }
        let ns = html as NSString
        var names: [String] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            if let id = attribute("id", in: tag) { names.append(id) }
            if tag.lowercased().hasPrefix("<a"), let name = attribute("name", in: tag) { names.append(name) }
        }
        return names
    }

    /// Visible text of an HTML fragment: tags removed, entities decoded.
    static func visibleText(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</?[A-Za-z][^>]*>", with: "", options: .regularExpression)
        return Entities.decode(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Entities {
    static var named: [String: String] { EntityTable.named }

    /// Decodes an entity body (without `&` and `;`), e.g. `amp`, `#39`, `#x1F600`.
    static func decode(entity body: String) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits)
            }
            guard let v = value, let scalar = Unicode.Scalar(v == 0 ? 0xFFFD : v) else { return nil }
            return String(Character(scalar))
        }
        return named[body]
    }

    /// Removes backslash escapes of ASCII punctuation and decodes entities in one pass, as in
    /// link destinations, link titles and code fence info strings. An escaped `\&` stays literal.
    static func unescapeAndDecode(_ text: String) -> String {
        guard text.utf8.contains(0x5C) else { return decode(text) }
        var out = ""
        var pending = ""  // text since the last escape, still to be entity-decoded
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            if text[i] == "\\", next < text.endIndex, text[next].isASCII, text[next].isPunctuation || text[next].isSymbol {
                out += decode(pending)
                pending = ""
                out.append(text[next])
                i = text.index(after: next)
                continue
            }
            pending.append(text[i])
            i = next
        }
        return out + decode(pending)
    }

    static func decode(_ text: String) -> String {
        guard text.utf8.contains(0x26) else { return text }
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "&", let semi = text[i...].prefix(34).firstIndex(of: ";") {
                let body = String(text[text.index(after: i)..<semi])
                if let decoded = decode(entity: body) {
                    out += decoded
                    i = text.index(after: semi)
                    continue
                }
            }
            out.append(text[i])
            i = text.index(after: i)
        }
        return out
    }
}

/// Converts raw blocks into final blocks by running the inline parser on their text.
struct BlockConverter {
    let inlineParser: InlineParser
    /// Texts parsed earlier and what they came to, for a caller that converts the same text again
    /// and again (``MarkdownStream``). Nil keeps nothing.
    var known: [String: [MarkdownInline]]?
    /// The texts this converter used; what the next one should know.
    private(set) var used: [String: [MarkdownInline]] = [:]

    init(inlineParser: InlineParser, known: [String: [MarkdownInline]]? = nil) {
        self.inlineParser = inlineParser
        self.known = known
    }

    private mutating func inlines(_ text: String) -> [MarkdownInline] {
        guard let known else { return inlineParser.parse(text) }
        let result = known[text] ?? inlineParser.parse(text)
        used[text] = result
        return result
    }

    /// A trailing `{#custom-id}` on a heading (Pandoc / kramdown / PHP Markdown Extra): the title
    /// without it, and the ID.
    static func customID(in text: String) -> (String, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("}"), let open = trimmed.lastIndex(of: "{") else { return nil }
        let inner = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        guard inner.hasPrefix("#") else { return nil }
        let id = inner.dropFirst()
        guard !id.isEmpty, id.count <= 200,
              id.allSatisfy({ !$0.isWhitespace && $0 != "{" && $0 != "}" && $0 != "#" }) else { return nil }
        let title = trimmed[..<open].trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !title.hasSuffix("\\") else { return nil }
        return (title, String(id))
    }

    mutating func convert(_ raw: RawBlock, slugger: inout Slugger) -> MarkdownBlock {
        switch raw {
        case .heading(let level, let text):
            if !inlineParser.options.contains(.noExtendedSyntax), let (title, id) = Self.customID(in: text) {
                slugger.reserve(id)
                return .heading(level: level, content: inlines(title), anchor: id)
            }
            let content = inlines(text)
            return .heading(level: level, content: content, anchor: slugger.slug(for: content.plainText))
        case .paragraph(let text):
            return .paragraph(inlines(text))
        case .code(let language, let code):
            return .codeBlock(language: language, code: code)
        case .quote(let children):
            var blocks = convertBlocks(children, slugger: &slugger)
            var callout: Callout?
            if !inlineParser.options.contains(.noGitHubExtensions),
               case .paragraph(let inlines)? = blocks.first,
               case .text(let first)? = inlines.first,
               let detected = Self.callout(from: first) {
                callout = detected.callout
                var rest = Array(inlines.dropFirst())
                if detected.remainder.isEmpty {
                    if case .softBreak? = rest.first { rest.removeFirst() }
                    if case .lineBreak? = rest.first { rest.removeFirst() }
                } else {
                    rest.insert(.text(detected.remainder), at: 0)
                }
                if rest.isEmpty { blocks.removeFirst() } else { blocks[0] = .paragraph(rest) }
            }
            return .blockQuote(blocks, callout: callout)
        case .list(let ordered, let start, let tight, let items):
            let converted = items.map { item in
                MarkdownListItem(checkbox: item.checkbox, blocks: convertBlocks(item.blocks, slugger: &slugger))
            }
            return .list(MarkdownList(ordered: ordered, start: start, tight: tight, items: converted))
        case .table(let alignments, let header, let rows):
            return .table(MarkdownTable(
                alignments: alignments,
                header: header.map { inlines($0) },
                rows: rows.map { $0.map { inlines($0) } }
            ))
        case .thematicBreak:
            return .thematicBreak
        case .html(let html):
            return .html(html)
        case .definitionList(let items):
            return .definitionList(items.map { item in
                DefinitionItem(term: inlines(item.term),
                               definitions: item.definitions.map { convertBlocks($0, slugger: &slugger) })
            })
        case .admonition(let kind, let title, let collapsible, let isOpen, let children):
            let heading = title.map { inlines($0) } ?? [.text(kind.prefix(1).uppercased() + kind.dropFirst())]
            return .admonition(Admonition(kind: kind, title: heading, blocks: convertBlocks(children, slugger: &slugger),
                                          collapsible: collapsible, isOpen: isOpen))
        case .tabs(let tabs, let selected):
            return .tabs(tabs.map { MarkdownTab(title: inlines($0.title), blocks: convertBlocks($0.blocks, slugger: &slugger)) },
                         selected: selected)
        }
    }

    private static func callout(from text: String) -> (callout: Callout, remainder: String)? {
        guard text.hasPrefix("[!"), let close = text.firstIndex(of: "]") else { return nil }
        let name = text[text.index(text.startIndex, offsetBy: 2)..<close].lowercased()
        guard let callout = Callout(rawValue: name) else { return nil }
        return (callout, text[text.index(after: close)...].trimmingCharacters(in: .whitespaces))
    }
}
