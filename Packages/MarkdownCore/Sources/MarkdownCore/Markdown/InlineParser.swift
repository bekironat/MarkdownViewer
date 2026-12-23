import Foundation

/// CommonMark-style inline parser (code spans, emphasis via the delimiter algorithm,
/// links/images incl. reference links, autolinks, entities, inline HTML) with GFM
/// strikethrough and bare-URL autolinks.
struct InlineParser: Sendable {
    let references: [String: LinkReference]
    /// Normalized labels of the document's footnote definitions; `[^x]` without one stays text.
    let footnotes: Set<String>
    let abbreviations: Abbreviations
    /// Which extensions to recognize.
    let options: MarkdownParser.Options
    private let abbreviationMatcher: NSRegularExpression?

    init(references: [String: LinkReference], footnotes: Set<String> = [], abbreviations: Abbreviations = Abbreviations(),
         options: MarkdownParser.Options = []) {
        self.references = references
        self.footnotes = footnotes
        self.abbreviations = abbreviations
        self.options = options
        abbreviationMatcher = abbreviations.matcher()
    }

    /// Whether `other` would read every text the same way.
    func isEquivalent(to other: InlineParser) -> Bool {
        options == other.options && footnotes == other.footnotes && references == other.references
            && abbreviations == other.abbreviations
    }

    func parse(_ text: String) -> [MarkdownInline] {
        var state = State(text: text, references: references, footnotes: footnotes, options: options)
        state.run()
        let inlines = state.finish()
        guard let abbreviationMatcher else { return inlines }
        return abbreviations.mark(inlines, with: abbreviationMatcher)
    }

    /// Emphasis nested deeper than this stays literal, so hostile input can't build a tree
    /// deep enough to exhaust the stack when it's rendered.
    static let maxNesting = 16

    /// How deeply emphasis and links nest in `inlines`.
    static func nestingDepth(_ inlines: [MarkdownInline]) -> Int {
        var deepest = 0
        for inline in inlines {
            switch inline {
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .link(_, _, let c), .mark(_, let c):
                deepest = max(deepest, 1 + nestingDepth(c))
            default: break
            }
        }
        return deepest
    }

    // MARK: - Nodes

    fileprivate struct Delimiter {
        var char: Character
        var count: Int
        let originalCount: Int
        let canOpen: Bool
        let canClose: Bool
    }

    fileprivate enum Node {
        case inline(MarkdownInline)
        case delimiter(Delimiter)
        case bracket(isImage: Bool, active: Bool, textStart: Int)
    }

    fileprivate struct State {
        let chars: [Character]
        /// `chars` as ASCII bytes, 0 where a character isn't ASCII. Cheaper to test than characters.
        let codes: [UInt8]
        /// Whether `codes` holds the whole text, so strings can be made from it directly.
        let isASCII: Bool
        let references: [String: LinkReference]
        let footnotes: Set<String>
        let options: MarkdownParser.Options
        var pos = 0
        var nodes: [Node] = []
        var pendingText = ""
        /// Indexes in `nodes` of the `[` / `![` still waiting for their `]`, innermost last.
        var openBrackets: [Int] = []
        /// How many of `openBrackets` are images (`![`), which a finished link doesn't deactivate.
        var openImageBrackets = 0
        /// Link openers (`[`) below this index are inactive: a link can't contain another link.
        var inactiveBelow = 0
        /// Set once a `<!--` found no `-->` after it: no later one will either.
        var noCommentEnd = false

        /// ASCII characters that may mean something; runs of anything else are copied as they are.
        static let special: [Bool] = {
            var table = Array(repeating: false, count: 256)
            for byte in "\\`*_~=+^![]$:<&\nhwfHWF@".utf8 { table[Int(byte)] = true }
            return table
        }()

        init(text: String, references: [String: LinkReference], footnotes: Set<String>, options: MarkdownParser.Options) {
            let bytes = Array(text.utf8)
            // A carriage return may be half of a `\r\n` character; everything else in ASCII stands alone.
            isASCII = bytes.allSatisfy { $0 < 0x80 && $0 != 0x0D }
            if isASCII {
                codes = bytes
                chars = bytes.map { Character(Unicode.Scalar($0)) }
            } else {
                chars = Array(text)
                codes = chars.map { $0.utf8.count == 1 ? $0.utf8.first! : 0 }
            }
            self.references = references
            self.footnotes = footnotes
            self.options = options
        }

        var atEnd: Bool { pos >= chars.count }
        /// The text of `chars[range]`.
        func string(_ range: Range<Int>) -> String {
            isASCII ? String(decoding: codes[range], as: UTF8.self) : String(chars[range])
        }

        func string(_ range: ClosedRange<Int>) -> String { string(range.lowerBound..<range.upperBound + 1) }

        func char(at i: Int) -> Character? { i >= 0 && i < chars.count ? chars[i] : nil }

        mutating func flushText() {
            guard !pendingText.isEmpty else { return }
            nodes.append(.inline(.text(pendingText)))
            pendingText = ""
        }

        mutating func append(_ inline: MarkdownInline) {
            flushText()
            nodes.append(.inline(inline))
        }

        mutating func run() {
            while !atEnd {
                var end = pos
                while end < codes.count, !Self.special[Int(codes[end])] { end += 1 }
                if end > pos {
                    pendingText += string(pos..<end)
                    pos = end
                    continue
                }
                let c = chars[pos]
                switch c {
                case "\\": handleBackslash()
                case "`": handleBackticks()
                case "*", "_": handleDelimiterRun(c)
                case "~":
                    if options.contains(.noGitHubExtensions) { pendingText.append(c); pos += 1 } else { handleDelimiterRun(c) }
                case "=", "+", "^":
                    if options.contains(.noExtendedSyntax) { pendingText.append(c); pos += 1 } else { handleDelimiterRun(c) }
                case "!":
                    if char(at: pos + 1) == "[" {
                        flushText()
                        openBrackets.append(nodes.count)
                        openImageBrackets += 1
                        nodes.append(.bracket(isImage: true, active: true, textStart: pos))
                        pos += 2
                    } else {
                        pendingText.append(c); pos += 1
                    }
                case "[":
                    if char(at: pos + 1) == "[", !options.contains(.noWikiLinks), handleWikiLink() {
                        continue
                    } else if !options.contains(.noGitHubExtensions), let (label, end) = footnoteReference(at: pos) {
                        append(.footnoteReference(label: label, number: 0))
                        pos = end
                    } else {
                        flushText()
                        openBrackets.append(nodes.count)
                        nodes.append(.bracket(isImage: false, active: true, textStart: pos))
                        pos += 1
                    }
                case "]": handleCloseBracket()
                case "$":
                    if options.contains(.noMath) || !handleMath() { pendingText.append(c); pos += 1 }
                case ":":
                    if options.contains(.noEmoji) || !handleEmoji() { pendingText.append(c); pos += 1 }
                case "<": handleAngle()
                case "&": handleEntity()
                case "\n": handleNewline()
                case "h", "w", "f", "H", "W", "F":
                    if options.contains(.noAutolinks) || !handleBareURL() { pendingText.append(c); pos += 1 }
                case "@":
                    if options.contains(.noAutolinks) || !handleBareEmail() { pendingText.append(c); pos += 1 }
                default:
                    pendingText.append(c)
                    pos += 1
                }
            }
            flushText()
        }

        mutating func finish() -> [MarkdownInline] {
            processEmphasis(from: 0)
            return Self.wrapHTMLLinks(Self.mergeText(nodes.map(Self.toInline)))
        }

        /// Inline `<a href="…">text</a>` becomes a real link.
        static func wrapHTMLLinks(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
            guard inlines.contains(where: { if case .html(let t) = $0 { return t.lowercased().hasPrefix("<a ") }; return false })
            else { return inlines }
            // Tags after the last `</a>` have nothing to pair with; looking each time would be quadratic.
            let lastClose = inlines.lastIndex { if case .html(let t) = $0 { return t.lowercased().hasPrefix("</a") }; return false } ?? -1
            var out: [MarkdownInline] = []
            var i = 0
            while i < inlines.count {
                if i < lastClose, case .html(let tag) = inlines[i], tag.lowercased().hasPrefix("<a "),
                   let href = HTMLSupport.attribute("href", in: tag),
                   let close = inlines[(i + 1)...].firstIndex(where: {
                       if case .html(let t) = $0 { return t.lowercased().hasPrefix("</a") }; return false
                   }) {
                    out.append(.link(destination: Entities.decode(href), title: HTMLSupport.attribute("title", in: tag),
                                     content: Array(inlines[(i + 1)..<close])))
                    i = close + 1
                } else {
                    out.append(inlines[i])
                    i += 1
                }
            }
            return out
        }

        // MARK: Handlers

        /// `[^label]` for a defined footnote: its normalized label and the index after `]`.
        func footnoteReference(at start: Int) -> (String, Int)? {
            guard !footnotes.isEmpty, char(at: start + 1) == "^" else { return nil }
            var i = start + 2
            while i < chars.count, chars[i] != "]" {
                if chars[i].isWhitespace || chars[i] == "[" { return nil }
                i += 1
            }
            guard i < chars.count, i > start + 2 else { return nil }
            let label = Footnote.normalize(string((start + 2)..<i))
            return footnotes.contains(label) ? (label, i + 1) : nil
        }

        mutating func handleBackslash() {
            if let next = char(at: pos + 1) {
                if next == "\n" {
                    append(.lineBreak)
                    pos += 2
                    return
                }
                if next.isASCII, next.isPunctuation || next.isSymbol {
                    pendingText.append(next)
                    pos += 2
                    return
                }
            }
            pendingText.append("\\")
            pos += 1
        }

        mutating func handleBackticks() {
            let start = pos
            var run = 0
            while char(at: pos) == "`" { run += 1; pos += 1 }
            // Find a closing run of exactly the same length.
            var i = pos
            while i < chars.count {
                if chars[i] == "`" {
                    var r = 0
                    let s = i
                    while i < chars.count, chars[i] == "`" { r += 1; i += 1 }
                    if r == run {
                        var content = string(pos..<s).replacingOccurrences(of: "\n", with: " ")
                        if content.count >= 2, content.first == " ", content.last == " ",
                           !content.allSatisfy({ $0 == " " }) {
                            content = String(content.dropFirst().dropLast())
                        }
                        append(.code(content))
                        pos = i
                        return
                    }
                } else {
                    i += 1
                }
            }
            pendingText += string(start..<pos)
        }

        mutating func handleDelimiterRun(_ c: Character) {
            let start = pos
            var count = 0
            while char(at: pos) == c { count += 1; pos += 1 }
            // `~`/`~~` strike through; `==` highlights, `++` marks inserted text, `^` raises.
            // Other run lengths of these are plain text.
            let valid = switch c {
            case "~": count <= 2
            case "=", "+": count == 2
            case "^": count == 1
            default: true
            }
            if !valid || (c == "_" && !options.contains(.noAutolinks) && isInsideEmailAddress(from: pos)) {
                pendingText += String(repeating: c, count: count)
                return
            }
            let before = char(at: start - 1)
            let after = char(at: pos)
            let beforeWS = before.map { $0.isWhitespace } ?? true
            let afterWS = after.map { $0.isWhitespace } ?? true
            let beforePunct = before.map(Self.isPunctuation) ?? false
            let afterPunct = after.map(Self.isPunctuation) ?? false
            let leftFlanking = !afterWS && (!afterPunct || beforeWS || beforePunct)
            let rightFlanking = !beforeWS && (!beforePunct || afterWS || afterPunct)
            let canOpen: Bool
            let canClose: Bool
            if c == "_" {
                canOpen = leftFlanking && (!rightFlanking || beforePunct)
                canClose = rightFlanking && (!leftFlanking || afterPunct)
            } else {
                canOpen = leftFlanking
                canClose = rightFlanking
            }
            flushText()
            nodes.append(.delimiter(Delimiter(char: c, count: count, originalCount: count, canOpen: canOpen, canClose: canClose)))
        }

        /// Removes the innermost open bracket from `openBrackets`.
        mutating func popBracket(isImage: Bool) {
            openBrackets.removeLast()
            if isImage { openImageBrackets -= 1 }
        }

        mutating func handleCloseBracket() {
            flushText()
            guard let openerIndex = openBrackets.last,
                  case .bracket(let isImage, _, let textStart) = nodes[openerIndex] else {
                pendingText.append("]"); pos += 1
                return
            }
            popBracket(isImage: isImage)
            if !isImage, openerIndex < inactiveBelow {
                nodes[openerIndex] = .inline(.text("["))
                pendingText.append("]"); pos += 1
                return
            }
            // Reference labels are at most 999 characters; longer text can't be one.
            let labelStart = textStart + (isImage ? 2 : 1)
            let labelText = pos - labelStart <= 999 ? string(labelStart..<pos) : nil
            let afterBracket = pos + 1
            var destination: String?
            var title: String?
            var end = afterBracket

            if char(at: afterBracket) == "(", let inline = parseInlineLink(from: afterBracket + 1) {
                destination = inline.destination
                title = inline.title
                end = inline.end
            } else if char(at: afterBracket) == "[",
                      let close = chars[(afterBracket + 1)...].prefix(1000).firstIndex(of: "]") {
                let ref = string((afterBracket + 1)..<close)
                if let label = ref.isEmpty ? labelText : ref, let r = references[BlockParser.normalizeLabel(label)] {
                    destination = r.destination; title = r.title; end = close + 1
                }
            }
            if destination == nil, let labelText, let r = references[BlockParser.normalizeLabel(labelText)] {
                destination = r.destination; title = r.title; end = afterBracket
            }

            guard let dest = destination else {
                nodes[openerIndex] = .inline(.text(isImage ? "![" : "["))
                pendingText.append("]"); pos += 1
                return
            }

            processEmphasis(from: openerIndex + 1)
            let contentNodes = Array(nodes[(openerIndex + 1)...])
            let content = Self.mergeText(contentNodes.map(Self.toInline))
            nodes.removeSubrange(openerIndex...)
            inactiveBelow = min(inactiveBelow, openerIndex)
            if isImage {
                var width: Double?, height: Double?
                if char(at: end) == "{", !options.contains(.noExtendedSyntax), let (attributes, after) = imageAttributes(from: end) {
                    width = attributes.width; height = attributes.height; end = after
                }
                nodes.append(.inline(.image(source: dest, alt: content.plainText, title: title,
                                            width: width, height: height)))
            } else {
                // Links can't nest: an autolinked URL in the link text is just text.
                let flattened = content.flatMap { inline -> [MarkdownInline] in
                    if case .link(_, _, let inner) = inline { return inner }
                    return [inline]
                }
                nodes.append(.inline(.link(destination: dest, title: title, content: flattened)))
                // No links inside links: every earlier `[` is now inactive.
                inactiveBelow = nodes.count
            }
            pos = end
        }

        /// `{width=300 height=200}` after an image (Pandoc / kramdown attribute syntax). Classes,
        /// IDs and other keys are accepted and ignored; percentages aren't sizes. Returns nil, and
        /// the braces stay text, unless every part looks like an attribute.
        func imageAttributes(from open: Int) -> ((width: Double?, height: Double?), Int)? {
            guard let close = chars[(open + 1)...].prefix(200).firstIndex(of: "}") else { return nil }
            let body = string((open + 1)..<close)
            let parts = body.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard !parts.isEmpty else { return nil }
            var width: Double?, height: Double?
            for part in parts {
                if part.hasPrefix(".") || part.hasPrefix("#") { continue }
                guard let eq = part.firstIndex(of: "="), eq != part.startIndex else { return nil }
                let key = part[..<eq].lowercased()
                var value = part[part.index(after: eq)...]
                if value.count >= 2, let q = value.first, q == "\"" || q == "'", value.last == q {
                    value = value.dropFirst().dropLast()
                }
                var number = String(value)
                if number.hasSuffix("px") { number.removeLast(2) }
                let size = Double(number).flatMap { $0 > 0 && $0 <= 4000 ? $0 : nil }
                if key == "width" { width = size } else if key == "height" { height = size }
            }
            return ((width, height), close + 1)
        }

        /// `[[Page]]`, `[[Page|label]]`, `[[Page#Section]]` or `[[#Section]]`: a link to `Page.md`
        /// next to the document (wiki and Obsidian style).
        mutating func handleWikiLink() -> Bool {
            let start = pos + 2
            var i = start
            while i < chars.count, i - start < 300 {
                let c = chars[i]
                if c == "]" { break }
                if c == "[" || c == "\n" { return false }
                i += 1
            }
            guard i + 1 < chars.count, chars[i] == "]", chars[i + 1] == "]", i > start else { return false }
            let body = string(start..<i)
            let parts = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let target = parts[0].trimmingCharacters(in: .whitespaces)
            let label = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            let page: Substring
            let section: Substring?
            if let hash = target.firstIndex(of: "#") {
                page = target[..<hash]
                section = target[target.index(after: hash)...]
            } else {
                page = target[...]
                section = nil
            }
            guard !page.isEmpty || !(section ?? "").isEmpty else { return false }
            var destination = ""
            if !page.isEmpty {
                let file = page.lowercased().hasSuffix(".md") ? String(page) : page + ".md"
                // `:` is escaped too, so `[[zoommtg:x]]` names a page rather than another app's link.
                destination = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["?", "#", ":"])) ?? file
            }
            if let section, !section.isEmpty { destination += "#" + Slugger.baseSlug(String(section)) }
            let text = label.isEmpty ? (section.map { page.isEmpty ? String($0) : "\(page) › \($0)" } ?? String(page)) : label
            append(.link(destination: destination, title: nil, content: [.text(text)]))
            pos = i + 2
            return true
        }

        func parseInlineLink(from start: Int) -> (destination: String, title: String?, end: Int)? {
            var i = start
            // Only ASCII spaces, tabs and line breaks separate a destination and title (not U+00A0).
            func skipWS() { while i < chars.count, chars[i] == " " || chars[i] == "\t" || chars[i] == "\n" { i += 1 } }
            skipWS()
            var dest = ""
            // Escapes and entities are kept as written here and resolved once at the end.
            if char(at: i) == "<" {
                i += 1
                while i < chars.count, chars[i] != ">" {
                    if chars[i] == "\n" || chars[i] == "<" { return nil }
                    if chars[i] == "\\", let n = char(at: i + 1), n.isASCII, n.isPunctuation || n.isSymbol {
                        dest.append(chars[i]); dest.append(n); i += 2; continue
                    }
                    dest.append(chars[i]); i += 1
                }
                guard char(at: i) == ">" else { return nil }
                i += 1
            } else {
                var depth = 0
                while i < chars.count {
                    let c = chars[i]
                    if c == " " || c == "\t" || c == "\n" || (c.asciiValue.map { $0 < 0x20 || $0 == 0x7F } ?? false) { break }
                    if c == "\\", let n = char(at: i + 1), n.isASCII, n.isPunctuation || n.isSymbol {
                        dest.append(c); dest.append(n); i += 2; continue
                    }
                    if c == "(" {
                        depth += 1
                        // The limit cmark uses. Without one, `[a](b[a](b…` rescans the rest every time.
                        if depth > 32 { return nil }
                    }
                    if c == ")" {
                        if depth == 0 { break }
                        depth -= 1
                    }
                    dest.append(c); i += 1
                }
            }
            skipWS()
            var title: String?
            if let q = char(at: i), q == "\"" || q == "'" || q == "(" {
                let close: Character = q == "(" ? ")" : q
                i += 1
                var t = ""
                while i < chars.count, chars[i] != close {
                    if t.count > 4096 { return nil }   // keeps unclosed titles from scanning the whole paragraph
                    if chars[i] == "\\", let n = char(at: i + 1), n.isASCII, n.isPunctuation || n.isSymbol {
                        t.append(chars[i]); t.append(n); i += 2; continue
                    }
                    t.append(chars[i]); i += 1
                }
                guard char(at: i) == close else { return nil }
                i += 1
                title = t
                skipWS()
            }
            guard char(at: i) == ")" else { return nil }
            return (Entities.unescapeAndDecode(dest), title.map(Entities.unescapeAndDecode), i + 1)
        }

        mutating func handleAngle() {
            // Autolink: <https://…> or <user@example.com>
            if let close = chars[pos...].prefix(2048).firstIndex(of: ">") {
                let inner = string((pos + 1)..<close)
                if !inner.utf8.contains(0x20), !inner.utf8.contains(0x3C), !inner.isEmpty {
                    if let colon = inner.firstIndex(of: ":"), inner.distance(from: inner.startIndex, to: colon) >= 2,
                       inner[..<colon].allSatisfy({ $0.isLetter || $0.isNumber || "+.-".contains($0) }) {
                        append(.link(destination: inner, title: nil, content: [.text(inner)]))
                        pos = close + 1
                        return
                    }
                    if Self.isEmailAutolink(inner) {
                        append(.link(destination: "mailto:" + inner, title: nil, content: [.text(inner)]))
                        pos = close + 1
                        return
                    }
                }
                // Inline HTML.
                let tagText = string(pos...close)
                if options.contains(.noRawHTML) {
                    // Not HTML: the `<` is text and what follows is parsed as usual.
                    pendingText.append("<")
                    pos += 1
                    return
                }
                if !noCommentEnd, tagText.hasPrefix("<!--") {
                    var k = pos + 4
                    while k + 2 < chars.count, !(chars[k] == "-" && chars[k + 1] == "-" && chars[k + 2] == ">") { k += 1 }
                    if k + 2 < chars.count {
                        pos = k + 3
                        flushText()
                        return
                    }
                    noCommentEnd = true
                }
                if let name = HTMLSupport.tagName(in: Substring(tagText)), HTMLSupport.knownTags.contains(name) {
                    let isClosing = tagText.hasPrefix("</")
                    if name == "br" {
                        append(.lineBreak)
                    } else if name == "a", !isClosing,
                              let anchor = HTMLSupport.attribute("id", in: tagText) ?? HTMLSupport.attribute("name", in: tagText),
                              HTMLSupport.attribute("href", in: tagText) == nil {
                        append(.anchor(anchor))
                    } else if name == "img", let src = HTMLSupport.attribute("src", in: tagText) {
                        let attributes = HTMLTreeBuilder.attributes(in: tagText, after: "img")
                        append(.image(source: src, alt: attributes["alt"] ?? "", title: attributes["title"],
                                      width: HTMLConverter.dimension(attributes["width"]),
                                      height: HTMLConverter.dimension(attributes["height"])))
                    } else {
                        append(.html(tagText))
                    }
                    pos = close + 1
                    return
                }
            }
            pendingText.append("<")
            pos += 1
        }

        mutating func handleEntity() {
            if let semi = chars[pos...].prefix(34).firstIndex(of: ";") {
                let body = string((pos + 1)..<semi)
                if let decoded = Entities.decode(entity: body) {
                    pendingText += decoded
                    pos = semi + 1
                    return
                }
            }
            pendingText.append("&")
            pos += 1
        }

        mutating func handleNewline() {
            var trailing = 0
            while pendingText.last == " " { pendingText.removeLast(); trailing += 1 }
            pos += 1
            while char(at: pos) == " " { pos += 1 }
            append(trailing >= 2 ? .lineBreak : .softBreak)
        }

        /// GitHub emoji shortcodes, `:rocket:`. Unknown names stay text.
        mutating func handleEmoji() -> Bool {
            var i = pos + 1
            while i < chars.count, i - pos <= 64, let a = chars[i].asciiValue,
                  (a >= 97 && a <= 122) || (a >= 48 && a <= 57) || a == 95 || a == 43 || a == 45 { i += 1 }
            guard i < chars.count, chars[i] == ":", i > pos + 1,
                  let emoji = EmojiTable.shortcodes[string((pos + 1)..<i)] else { return false }
            pendingText += emoji
            pos = i + 1
            return true
        }

        /// Math as GitHub writes it: `$…$`, `$$…$$` and `` $`…`$ ``. A `$` opens only before a
        /// non-space and closes only after one, and not right before a digit, so prices stay text.
        mutating func handleMath() -> Bool {
            if char(at: pos + 1) == "`" {
                var i = pos + 1
                var run = 0
                while char(at: i) == "`" { run += 1; i += 1 }
                var k = i
                while k < chars.count, k - pos < 4000 {
                    guard chars[k] == "`" else { k += 1; continue }
                    let closeStart = k
                    var r = 0
                    while char(at: k) == "`" { r += 1; k += 1 }
                    if r == run {
                        guard char(at: k) == "$" else { return false }
                        append(.math(string(i..<closeStart).trimmingCharacters(in: .whitespaces)))
                        pos = k + 1
                        return true
                    }
                }
                return false
            }
            let display = char(at: pos + 1) == "$"
            let start = pos + (display ? 2 : 1)
            guard let first = char(at: start), !first.isWhitespace, first != "$" else { return false }
            var k = start
            while k < chars.count, k - start < 4000 {
                let c = chars[k]
                if c == "\\" { k += 2; continue }
                if c == "$" {
                    if display {
                        guard char(at: k + 1) == "$" else { return false }
                    } else {
                        guard !chars[k - 1].isWhitespace, !(char(at: k + 1)?.isNumber ?? false) else { return false }
                    }
                    let latex = string(start..<k).replacingOccurrences(of: "\n", with: " ")
                    append(.math(latex.trimmingCharacters(in: .whitespaces)))
                    pos = k + (display ? 2 : 1)
                    return true
                }
                k += 1
            }
            return false
        }

        /// `<user@example.com>`: the email address form CommonMark accepts between angle brackets.
        static func isEmailAutolink(_ text: String) -> Bool {
            guard let at = text.firstIndex(of: "@") else { return false }
            let local = text[..<at]
            let domain = text[text.index(after: at)...]
            let localChars = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.!#$%&'*+/=?^_`{|}~-")
            guard !local.isEmpty, local.allSatisfy(localChars.contains) else { return false }
            let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
            return !domain.isEmpty && labels.allSatisfy { label in
                guard (1...63).contains(label.count), label.first != "-", label.last != "-" else { return false }
                return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
        }

        /// Whether the text from `start` continues an email address's local part up to its `@`,
        /// so an `_` there (`first_last@example.com`) is part of the address, not emphasis.
        func isInsideEmailAddress(from start: Int) -> Bool {
            var i = start
            while i < chars.count, i - start < 64, chars[i].isASCII,
                  chars[i].isLetter || chars[i].isNumber || ".-_+".contains(chars[i]) { i += 1 }
            guard char(at: i) == "@", let next = char(at: i + 1) else { return false }
            return next.isASCII && (next.isLetter || next.isNumber)
        }

        /// GFM extended email autolinks: `user@example.com` in text. Called at the `@`; the
        /// local part is already in `pendingText`.
        mutating func handleBareEmail() -> Bool {
            func isLocal(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber || ".-_+".contains(c)) }
            let local = String(pendingText.reversed().prefix(while: isLocal).reversed())
            guard !local.isEmpty, local.count <= 64 else { return false }
            var i = pos + 1
            var sawDot = false
            while i < chars.count, i - pos <= 255, chars[i].isASCII,
                  chars[i].isLetter || chars[i].isNumber || "-_.".contains(chars[i]) {
                if chars[i] == "." { sawDot = true }
                i += 1
            }
            var domain = string((pos + 1)..<i)
            while domain.hasSuffix(".") { domain.removeLast() }
            guard sawDot, domain.contains("."), let last = domain.last, last != "-", last != "_",
                  !domain.hasPrefix(".") else { return false }
            pendingText.removeLast(local.count)
            let address = local + "@" + domain
            append(.link(destination: "mailto:" + address, title: nil, content: [.text(address)]))
            pos += 1 + domain.count
            return true
        }

        /// GFM extended autolinks: `https://…`, `http://…`, `ftp://…`, `www.…`.
        mutating func handleBareURL() -> Bool {
            if let prev = char(at: pos - 1), prev.isLetter || prev.isNumber || prev == "/" { return false }
            let rest = string(pos..<min(chars.count, pos + 8)).lowercased()
            let hasScheme = rest.hasPrefix("https://") || rest.hasPrefix("http://") || rest.hasPrefix("ftp://")
            guard hasScheme || rest.hasPrefix("www.") else { return false }
            // Inside an open `[`, the URL ends at `]` so `[https://x](https://x)` stays a link.
            let insideBracket = openImageBrackets > 0 || (openBrackets.last.map { $0 >= inactiveBelow } ?? false)
            var i = pos
            while i < chars.count, !chars[i].isWhitespace, chars[i] != "<", !(insideBracket && chars[i] == "]") { i += 1 }
            // Trim trailing punctuation and unbalanced closing parens.
            var unclosed = 0   // closing parens minus opening ones
            for k in pos..<i { if chars[k] == ")" { unclosed += 1 } else if chars[k] == "(" { unclosed -= 1 } }
            while i > pos {
                let last = chars[i - 1]
                if last == ";" {
                    // `&hl;` looks like an entity, so it isn't part of the URL.
                    var amp = i - 2
                    while amp > pos, chars[amp].isASCII, chars[amp].isLetter || chars[amp].isNumber { amp -= 1 }
                    i = amp >= pos && chars[amp] == "&" && amp < i - 2 ? amp : i - 1
                } else if "?!.,:*_~'\"".contains(last) {
                    i -= 1
                } else if last == ")", unclosed > 0 {
                    unclosed -= 1
                    i -= 1
                } else {
                    break
                }
            }
            let minLength = hasScheme ? (rest.hasPrefix("https") ? 9 : 8) : 5
            guard i - pos >= minLength else { return false }
            let url = string(pos..<i)
            append(.link(destination: hasScheme ? url : "https://" + url, title: nil, content: [.text(url)]))
            pos = i
            return true
        }

        // MARK: Emphasis

        /// Pairs up the delimiters in `nodes[bottom...]`.
        ///
        /// The nodes are taken off and put back one at a time, so a pair is always wrapped at the end
        /// of the array. Replacing it in the middle would move everything after it for every pair.
        mutating func processEmphasis(from bottom: Int) {
            guard bottom < nodes.count else { return }
            let pending = Array(nodes[bottom...])
            nodes.removeSubrange(bottom...)
            // CommonMark's "openers bottom": once a closer of some kind found no opener, later closers
            // of that kind needn't look below it again. Keeps the search linear.
            var openersBottom: [Int: Int] = [:]
            // Openers at or below `floor` would wrap content that is already nested too deeply.
            var floor = bottom - 1
            for node in pending {
                guard case .delimiter(var closer) = node, closer.canClose else {
                    nodes.append(node)
                    continue
                }
                let kind = Self.delimiterKind(closer)
                // One closer can end several openers: `***a***`.
                while closer.count > 0 {
                    guard let oi = openerIndex(for: closer, above: max(floor, openersBottom[kind] ?? bottom - 1)),
                          case .delimiter(var opener) = nodes[oi] else {
                        openersBottom[kind] = nodes.count - 1
                        break
                    }
                    let inner = Self.mergeText(nodes[(oi + 1)...].map(Self.toInline))
                    // Pandoc's rule: a superscript holds no spaces, so `2^10 and 3^4` stays text.
                    if closer.char == "^", inner.isEmpty || inner.plainText.contains(where: \.isWhitespace) {
                        openersBottom[kind] = nodes.count - 1
                        break
                    }
                    if InlineParser.nestingDepth(inner) >= InlineParser.maxNesting {
                        floor = max(floor, oi)
                        break
                    }
                    let use: Int
                    let wrapped: MarkdownInline
                    if closer.char == "~" {
                        use = closer.count
                        wrapped = .strikethrough(inner)
                    } else if let mark = Self.mark(for: closer.char) {
                        use = closer.count
                        wrapped = .mark(mark, inner)
                    } else if opener.count >= 2 && closer.count >= 2 {
                        use = 2
                        wrapped = .strong(inner)
                    } else {
                        use = 1
                        wrapped = .emphasis(inner)
                    }
                    opener.count -= use
                    closer.count -= use
                    nodes.removeSubrange(oi...)
                    if opener.count > 0 { nodes.append(.delimiter(opener)) }
                    nodes.append(.inline(wrapped))
                    // Nodes between the opener and the closer are gone; bottoms past the opener move to it.
                    for (key, value) in openersBottom where value > oi { openersBottom[key] = oi }
                }
                if closer.count > 0 { nodes.append(.delimiter(closer)) }
            }
        }

        /// The nearest delimiter after index `limit` that `closer`, which comes next, can close.
        private func openerIndex(for closer: Delimiter, above limit: Int) -> Int? {
            var index = nodes.count - 1
            while index > limit {
                if case .delimiter(let opener) = nodes[index], opener.char == closer.char, opener.canOpen {
                    if closer.char != "*", closer.char != "_" {
                        if opener.count == closer.count { return index }
                    } else {
                        let oddMatch = (opener.canClose || closer.canOpen)
                            && (opener.originalCount + closer.originalCount) % 3 == 0
                            && !(opener.originalCount % 3 == 0 && closer.originalCount % 3 == 0)
                        if !oddMatch { return index }
                    }
                }
                index -= 1
            }
            return nil
        }

        private static func delimiterKind(_ d: Delimiter) -> Int {
            let char = ["*", "_", "~", "=", "+", "^"].firstIndex(of: d.char) ?? 0
            return char * 6 + (d.canOpen ? 3 : 0) + d.originalCount % 3
        }

        private static func mark(for char: Character) -> InlineMark? {
            switch char {
            case "=": .highlight
            case "+": .inserted
            case "^": .superscript
            default: nil
            }
        }

        static func toInline(_ node: Node) -> MarkdownInline {
            switch node {
            case .inline(let i): return i
            case .delimiter(let d): return .text(String(repeating: d.char, count: d.count))
            case .bracket(let isImage, _, _): return .text(isImage ? "![" : "[")
            }
        }

        static func mergeText(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
            var out: [MarkdownInline] = []
            out.reserveCapacity(inlines.count)
            // Adjacent text is gathered in one buffer: rebuilding the string per piece is quadratic.
            var text = ""
            for inline in inlines {
                if case .text(let t) = inline {
                    text += t
                    continue
                }
                if !text.isEmpty {
                    out.append(.text(text))
                    text = ""
                }
                out.append(inline)
            }
            if !text.isEmpty { out.append(.text(text)) }
            return out
        }

        static func isPunctuation(_ c: Character) -> Bool {
            c.isPunctuation || c.isSymbol
        }
    }
}
