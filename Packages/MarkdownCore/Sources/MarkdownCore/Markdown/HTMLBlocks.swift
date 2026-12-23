import Foundation

// Raw HTML in Markdown: the subset READMEs actually use (centered logos, badge rows,
// <details>, HTML headings, tables and lists) turned into ordinary Markdown blocks so the
// native renderer can draw it. Anything unknown falls back to its text content.

// MARK: - Tree

indirect enum HTMLNode {
    case element(name: String, attributes: [String: String], children: [HTMLNode])
    case text(String)
    /// Markdown that sat between an opening and a closing tag in separate HTML blocks,
    /// e.g. the body of `<details>` … `</details>`.
    case blocks([MarkdownBlock])
}

/// A forgiving HTML tree builder. It can be fed several HTML blocks in turn with Markdown
/// inserted in between, which is how `<details>` and `<div align="center">` wrap Markdown.
struct HTMLTreeBuilder {
    private struct Open {
        var name: String
        var attributes: [String: String]
        var children: [HTMLNode] = []
    }

    private var stack: [Open] = [Open(name: "#root", attributes: [:])]
    /// Elements opened past `maxDepth`, by name: they're dropped (their content stays) and so are
    /// their closing tags.
    private var ignored: [String: Int] = [:]
    static let maxDepth = 16
    /// Grouping containers closed here that this builder never opened, in order.
    private(set) var unmatchedClosers: [String] = []

    /// Grouping containers still open, outermost first.
    var openContainers: [String] { stack.dropFirst().map(\.name).filter { Self.groupingTags.contains($0) } }

    static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
    ]
    /// Elements whose content is never shown.
    static let skippedTags: Set<String> = ["script", "style", "template", "head", "title", "noscript"]
    /// Containers that may wrap Markdown across HTML blocks.
    static let groupingTags: Set<String> = [
        "details", "div", "center", "section", "article", "aside", "blockquote", "figure", "header", "footer",
        "main", "nav", "table", "ul", "ol", "dl",
    ]
    /// Opening one of these closes an open `<p>`, as in browsers.
    static let blockTags: Set<String> = groupingTags.union([
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "hr", "summary", "li", "dt", "dd", "figcaption",
    ])


    static func parse(_ html: String) -> [HTMLNode] {
        var builder = HTMLTreeBuilder()
        builder.feed(html)
        return builder.finish()
    }

    mutating func insert(_ blocks: [MarkdownBlock]) {
        stack[stack.count - 1].children.append(.blocks(blocks))
    }

    mutating func finish() -> [HTMLNode] {
        while stack.count > 1 { popTop() }
        return stack[0].children
    }

    mutating func feed(_ html: String) {
        let s = Array(html)
        var text = ""
        var i = 0

        func flushText() {
            guard !text.isEmpty else { return }
            stack[stack.count - 1].children.append(.text(text))
            text = ""
        }
        func starts(_ prefix: String, at index: Int) -> Bool {
            let p = Array(prefix)
            guard index + p.count <= s.count else { return false }
            for k in 0..<p.count where s[index + k].lowercased() != String(p[k]) { return false }
            return true
        }
        func find(_ needle: String, from index: Int) -> Int? {
            var k = index
            while k < s.count {
                if starts(needle, at: k) { return k }
                k += 1
            }
            return nil
        }

        while i < s.count {
            guard s[i] == "<", i + 1 < s.count else {
                text.append(s[i])
                i += 1
                continue
            }
            let next = s[i + 1]
            if starts("<!--", at: i) {
                flushText()
                i = (find("-->", from: i + 4).map { $0 + 3 }) ?? s.count
                continue
            }
            if next == "!" || next == "?" {
                flushText()
                i = (find(">", from: i).map { $0 + 1 }) ?? s.count
                continue
            }
            let closing = next == "/"
            let nameStart = closing ? i + 2 : i + 1
            guard nameStart < s.count, s[nameStart].isLetter, let end = Self.tagEnd(in: s, from: i) else {
                text.append("<")
                i += 1
                continue
            }
            flushText()
            let tagText = String(s[i...end])
            i = end + 1
            var nameEnd = nameStart
            while nameEnd < s.count, s[nameEnd].isLetter || s[nameEnd].isNumber || s[nameEnd] == "-" { nameEnd += 1 }
            let name = String(s[nameStart..<min(nameEnd, end)]).lowercased()
            if closing {
                close(name)
                continue
            }
            if Self.skippedTags.contains(name) {
                // Drop the element and everything up to its closing tag.
                i = (find("</" + name, from: i).flatMap { find(">", from: $0) }.map { $0 + 1 }) ?? s.count
                continue
            }
            let selfClosing = tagText.hasSuffix("/>")
            open(name, attributes: Self.attributes(in: tagText, after: name), selfClosing: selfClosing)
        }
        flushText()
    }

    /// Index of the `>` ending the tag that starts at `start`, skipping quoted attribute values.
    private static func tagEnd(in s: [Character], from start: Int) -> Int? {
        var quote: Character?
        var k = start + 1
        while k < s.count {
            let c = s[k]
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == ">" {
                return k
            } else if c == "<" {
                return nil
            }
            k += 1
        }
        return nil
    }

    private static let attributeRegex = try? NSRegularExpression(
        pattern: #"([A-Za-z_:][-A-Za-z0-9_:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?"#)

    static func attributes(in tag: String, after name: String) -> [String: String] {
        var body = tag.dropFirst(1 + name.count)
        if body.hasSuffix("/>") { body = body.dropLast(2) } else if body.hasSuffix(">") { body = body.dropLast() }
        guard let regex = attributeRegex else { return [:] }
        let text = String(body)
        let ns = text as NSString
        var result: [String: String] = [:]
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            var value = ""
            for group in 2...4 where match.range(at: group).location != NSNotFound {
                value = ns.substring(with: match.range(at: group))
            }
            if result[key] == nil { result[key] = Entities.decode(value) }
        }
        return result
    }

    private mutating func open(_ name: String, attributes: [String: String], selfClosing: Bool) {
        // Implicitly closed elements.
        if Self.blockTags.contains(name), stack.last?.name == "p" { popTop() }
        switch name {
        case "li": closeOpen("li", within: ["ul", "ol"])
        case "dt", "dd": closeOpen("dt", within: ["dl"]); closeOpen("dd", within: ["dl"])
        case "tr": closeOpen("tr", within: ["table"])
        case "td", "th": closeOpen("td", within: ["tr", "table"]); closeOpen("th", within: ["tr", "table"])
        case "p": if stack.last?.name == "p" { popTop() }
        default: break
        }
        if Self.voidTags.contains(name) || selfClosing {
            stack[stack.count - 1].children.append(.element(name: name, attributes: attributes, children: []))
        } else if stack.count > Self.maxDepth {
            ignored[name, default: 0] += 1
        } else {
            stack.append(Open(name: name, attributes: attributes))
        }
    }

    /// Closes the innermost `name` if it's open inside the innermost of `scope`.
    private mutating func closeOpen(_ name: String, within scope: Set<String>) {
        guard let index = stack.lastIndex(where: { $0.name == name }) else { return }
        let scopeIndex = stack.lastIndex(where: { scope.contains($0.name) }) ?? 0
        guard index > scopeIndex else { return }
        while stack.count > index { popTop() }
    }

    private mutating func close(_ name: String) {
        if let count = ignored[name], count > 0 {
            ignored[name] = count - 1
            return
        }
        if Self.groupingTags.contains(name), !stack.dropFirst().contains(where: { $0.name == name }) {
            unmatchedClosers.append(name)
        }
        guard let index = stack.lastIndex(where: { $0.name == name }), index > 0 else { return }
        while stack.count > index { popTop() }
    }

    private mutating func popTop() {
        let top = stack.removeLast()
        stack[stack.count - 1].children.append(.element(name: top.name, attributes: top.attributes, children: top.children))
    }
}

// MARK: - Tree → Markdown blocks

struct HTMLConverter {
    private static let inlineTags: Set<String> = [
        "a", "abbr", "b", "big", "cite", "code", "del", "em", "font", "i", "img", "ins", "kbd", "mark", "picture",
        "q", "s", "samp", "small", "span", "strike", "strong", "sub", "sup", "tt", "u", "var", "br", "label",
    ]
    /// Tags the inline renderer styles itself (`<sub>`, `<kbd>`…): kept as tag pairs around their content.
    private static let styledTags: Set<String> = ["kbd", "sub", "sup", "mark", "u", "ins", "small", "var", "cite", "samp"]

    static func blocks(from nodes: [HTMLNode], slugger: inout Slugger) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        var run: [MarkdownInline] = []

        func flush() {
            let inlines = tidy(run)
            run.removeAll()
            if !inlines.isEmpty { out.append(.paragraph(inlines)) }
        }

        for node in nodes {
            switch node {
            case .text(let text):
                run.append(.text(collapse(text)))
            case .blocks(let blocks):
                flush()
                out += blocks
            case .element(let name, let attributes, let children):
                if inlineTags.contains(name) {
                    run += inlines(from: [node])
                } else {
                    flush()
                    out += block(name: name, attributes: attributes, children: children, slugger: &slugger)
                }
            }
        }
        flush()
        return out
    }

    private static func block(name: String, attributes: [String: String], children: [HTMLNode],
                              slugger: inout Slugger) -> [MarkdownBlock] {
        var result: [MarkdownBlock]
        var idHandled = false
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let content = tidy(inlines(from: children))
            guard !content.isEmpty else { return [] }
            let level = Int(String(name.last!)) ?? 1
            let anchor = attributes["id"] ?? slugger.slug(for: content.plainText)
            idHandled = true
            result = [.heading(level: level, content: content, anchor: anchor)]
        case "details":
            var summary: [MarkdownInline] = []
            var body: [HTMLNode] = []
            for child in children {
                if summary.isEmpty, case .element("summary", _, let summaryChildren) = child {
                    summary = tidy(inlines(from: summaryChildren))
                } else {
                    body.append(child)
                }
            }
            result = [.details(summary: summary.isEmpty ? [.text("Details")] : summary,
                               blocks: blocks(from: body, slugger: &slugger),
                               isOpen: attributes["open"] != nil)]
        case "blockquote":
            result = [.blockQuote(blocks(from: children, slugger: &slugger), callout: nil)]
        case "ul", "ol":
            var items: [MarkdownListItem] = []
            for child in children {
                if case .element("li", _, let itemChildren) = child {
                    items.append(MarkdownListItem(checkbox: nil, blocks: blocks(from: itemChildren, slugger: &slugger)))
                } else if case .element = child {
                    items.append(MarkdownListItem(checkbox: nil, blocks: blocks(from: [child], slugger: &slugger)))
                }
            }
            guard !items.isEmpty else { return [] }
            let start = Int(attributes["start"] ?? "") ?? 1
            result = [.list(MarkdownList(ordered: name == "ol", start: start, tight: true, items: items))]
        case "dl":
            var items: [DefinitionItem] = []
            for child in children {
                guard case .element(let childName, _, let childChildren) = child else { continue }
                if childName == "dt" {
                    items.append(DefinitionItem(term: tidy(inlines(from: childChildren)), definitions: []))
                } else if childName == "dd" {
                    if items.isEmpty { items.append(DefinitionItem(term: [], definitions: [])) }
                    items[items.count - 1].definitions.append(blocks(from: childChildren, slugger: &slugger))
                }
            }
            guard !items.isEmpty else { return [] }
            result = [.definitionList(items)]
        case "pre":
            var code = Entities.decode(rawText(children))
            if code.hasPrefix("\n") { code.removeFirst() }
            while code.hasSuffix("\n") { code.removeLast() }
            result = [.codeBlock(language: language(in: children), code: code)]
        case "hr":
            result = [.thematicBreak]
        case "table":
            result = table(children).map { [.table($0)] } ?? []
        case "video", "audio":
            let source = attributes["src"] ?? firstSource(in: children)
            guard let source else { return [] }
            let label = (name == "video" ? "▶︎ Video: " : "▶︎ Audio: ") + (URL(string: source)?.lastPathComponent ?? source)
            result = [.paragraph([.link(destination: source, title: nil, content: [.text(label)])])]
        case "input", "button", "select", "textarea", "iframe", "object", "svg", "canvas", "form":
            return []
        default:
            // p, div, center, section, summary outside details, figure, unknown tags: their content.
            result = blocks(from: children, slugger: &slugger)
        }
        if !idHandled, let id = attributes["id"] ?? (name == "a" ? attributes["name"] : nil), !id.isEmpty {
            result.insert(.paragraph([.anchor(id)]), at: 0)
        }
        let alignment = alignment(of: name, attributes: attributes)
        if alignment != .leading, !result.isEmpty {
            return [.container(alignment: alignment, blocks: result)]
        }
        return result
    }

    private static func alignment(of name: String, attributes: [String: String]) -> BlockAlignment {
        if name == "center" { return .center }
        let value = (attributes["align"] ?? styleTextAlign(attributes["style"]) ?? "").lowercased()
        switch value {
        case "center", "middle": return .center
        case "right", "end": return .trailing
        default: return .leading
        }
    }

    private static func styleTextAlign(_ style: String?) -> String? {
        guard let style, let range = style.range(of: #"text-align\s*:\s*[a-z]+"#, options: [.regularExpression, .caseInsensitive])
        else { return nil }
        return style[range].split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Inlines

    static func inlines(from nodes: [HTMLNode]) -> [MarkdownInline] {
        var out: [MarkdownInline] = []
        for node in nodes {
            switch node {
            case .text(let text):
                out.append(.text(collapse(text)))
            case .blocks(let blocks):
                // Markdown inside an inline element: keep its text.
                for block in blocks {
                    if case .paragraph(let inlines) = block { out += inlines } else { out.append(.text(block.plainText)) }
                }
            case .element(let name, let attributes, let children):
                if let id = attributes["id"], !id.isEmpty, name != "a" { out.append(.anchor(id)) }
                switch name {
                case "br":
                    out.append(.lineBreak)
                case "img":
                    if let image = image(attributes) { out.append(image) }
                case "picture":
                    out += picture(children)
                case "a":
                    let content = inlines(from: children)
                    if let href = attributes["href"], !href.isEmpty {
                        out.append(.link(destination: href, title: attributes["title"], content: content))
                    } else {
                        if let anchor = attributes["id"] ?? attributes["name"], !anchor.isEmpty { out.append(.anchor(anchor)) }
                        out += content
                    }
                case "b", "strong":
                    out.append(.strong(inlines(from: children)))
                case "i", "em":
                    out.append(.emphasis(inlines(from: children)))
                case "s", "del", "strike":
                    out.append(.strikethrough(inlines(from: children)))
                case "code", "tt":
                    out.append(.code(Entities.decode(rawText(children))))
                case "q":
                    out.append(.text("“"))
                    out += inlines(from: children)
                    out.append(.text("”"))
                case _ where styledTags.contains(name):
                    out.append(.html("<\(name)>"))
                    out += inlines(from: children)
                    out.append(.html("</\(name)>"))
                case "p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "summary", "figcaption":
                    // A block inside inline content: keep it on its own line.
                    if !out.isEmpty { out.append(.lineBreak) }
                    out += inlines(from: children)
                case "td", "th":
                    out += inlines(from: children)
                    out.append(.text(" "))
                case "input", "button", "select", "textarea", "iframe", "svg", "video", "audio", "table":
                    continue
                default:
                    out += inlines(from: children)
                }
            }
        }
        return out
    }

    private static func image(_ attributes: [String: String], fragment: String? = nil) -> MarkdownInline? {
        var source = attributes["src"] ?? attributes["data-src"]
        if source == nil, let set = attributes["srcset"] { source = firstSrcset(set) }
        guard var source, !source.isEmpty else { return nil }
        if let fragment { source += "#" + fragment }
        return .image(source: source, alt: attributes["alt"] ?? "", title: attributes["title"],
                      width: dimension(attributes["width"]), height: dimension(attributes["height"]))
    }

    /// `<picture>` with light/dark `<source>`s becomes one image per scheme, tagged the way GitHub tags
    /// Markdown images (`#gh-dark-mode-only`), so the renderer shows the right one.
    private static func picture(_ children: [HTMLNode]) -> [MarkdownInline] {
        var dark: String?
        var light: String?
        var fallback: [String: String]?
        for child in children {
            guard case .element(let name, let attributes, _) = child else { continue }
            if name == "source", let set = attributes["srcset"], let src = firstSrcset(set) {
                let media = attributes["media"]?.lowercased() ?? ""
                if media.contains("dark") { dark = src } else if media.contains("light") { light = src }
            } else if name == "img" {
                fallback = attributes
            }
        }
        guard var attributes = fallback ?? (light ?? dark).map({ ["src": $0] }) else { return [] }
        guard let dark else { return image(attributes).map { [$0] } ?? [] }
        var out: [MarkdownInline] = []
        if let light { attributes["src"] = light }
        if let lightImage = image(attributes, fragment: "gh-light-mode-only") { out.append(lightImage) }
        attributes["src"] = dark
        if let darkImage = image(attributes, fragment: "gh-dark-mode-only") { out.append(darkImage) }
        return out
    }

    private static func firstSrcset(_ set: String) -> String? {
        set.split(separator: ",").first?.split(separator: " ").first.map(String.init)
    }

    private static func firstSource(in nodes: [HTMLNode]) -> String? {
        for node in nodes {
            if case .element("source", let attributes, _) = node, let src = attributes["src"] { return src }
        }
        return nil
    }

    /// `width="120"`, `width="120px"`; percentages are ignored.
    static func dimension(_ value: String?) -> Double? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.hasSuffix("%") else { return nil }
        let number = value.hasSuffix("px") ? String(value.dropLast(2)) : value
        // Bounded like `{width=…}`: a document can't ask for a view thousands of screens tall.
        guard let d = Double(number), d > 0, d <= 4000 else { return nil }
        return d
    }

    // MARK: Tables and code

    private static func table(_ children: [HTMLNode]) -> MarkdownTable? {
        var rows: [[(inlines: [MarkdownInline], align: TableAlignment, header: Bool)]] = []
        func collect(_ nodes: [HTMLNode]) {
            for node in nodes {
                guard case .element(let name, _, let kids) = node else { continue }
                if name == "tr" {
                    var row: [(inlines: [MarkdownInline], align: TableAlignment, header: Bool)] = []
                    for cell in kids {
                        guard case .element(let cellName, let attributes, let cellKids) = cell,
                              cellName == "td" || cellName == "th" else { continue }
                        let align: TableAlignment
                        switch (attributes["align"] ?? styleTextAlign(attributes["style"]) ?? "").lowercased() {
                        case "center": align = .center
                        case "right": align = .right
                        case "left": align = .left
                        default: align = .none
                        }
                        let span = max(1, min(Int(attributes["colspan"] ?? "") ?? 1, 20))
                        row.append((tidy(inlines(from: cellKids)), align, cellName == "th"))
                        for _ in 1..<span { row.append(([], align, cellName == "th")) }
                    }
                    if !row.isEmpty { rows.append(row) }
                } else if ["thead", "tbody", "tfoot"].contains(name) {
                    collect(kids)
                }
            }
        }
        collect(children)
        guard !rows.isEmpty else { return nil }
        let columns = rows.map(\.count).max() ?? 0
        func padded(_ row: [(inlines: [MarkdownInline], align: TableAlignment, header: Bool)]) -> [[MarkdownInline]] {
            row.map(\.inlines) + Array(repeating: [], count: columns - row.count)
        }
        // A first row of <th> (or the only row) is the header; otherwise the header is empty.
        let hasHeader = rows[0].allSatisfy(\.header) || rows.count == 1
        let header = hasHeader ? padded(rows[0]) : Array(repeating: [], count: columns)
        let body = (hasHeader ? Array(rows.dropFirst()) : rows).map(padded)
        let source = hasHeader ? rows[0] : (rows.first ?? [])
        let alignments = (0..<columns).map { $0 < source.count ? source[$0].align : .none }
        return MarkdownTable(alignments: alignments, header: header, rows: body)
    }

    private static func rawText(_ nodes: [HTMLNode]) -> String {
        nodes.map { node -> String in
            switch node {
            case .text(let t): return t
            case .element("br", _, _): return "\n"
            case .element(_, _, let kids): return rawText(kids)
            case .blocks(let blocks): return blocks.map(\.plainText).joined(separator: "\n")
            }
        }.joined()
    }

    private static func language(in nodes: [HTMLNode]) -> String? {
        for node in nodes {
            guard case .element("code", let attributes, _) = node, let classes = attributes["class"] else { continue }
            for name in classes.split(separator: " ") {
                for prefix in ["language-", "lang-"] where name.hasPrefix(prefix) {
                    return String(name.dropFirst(prefix.count)).lowercased()
                }
            }
        }
        return nil
    }

    // MARK: Whitespace

    /// HTML whitespace rules: runs of spaces and newlines are one space.
    private static func collapse(_ text: String) -> String {
        let decoded = Entities.decode(text)
        var out = ""
        var lastWasSpace = false
        for ch in decoded {
            if ch == " " || ch == "\n" || ch == "\t" || ch == "\r" {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        return out
    }

    /// Merges adjacent text, trims spaces at the ends and around line breaks, and drops runs with
    /// nothing in them.
    static func tidy(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
        var merged: [MarkdownInline] = []
        for inline in inlines {
            if case .text(let t) = inline, case .text(let previous)? = merged.last {
                merged[merged.count - 1] = .text(previous + t)
            } else {
                merged.append(inline)
            }
        }
        var result: [MarkdownInline] = []
        for (i, inline) in merged.enumerated() {
            guard case .text(var t) = inline else { result.append(inline); continue }
            let atStart = result.isEmpty || { if case .lineBreak? = result.last { return true }; return false }()
            let atEnd = i == merged.count - 1 || { if case .lineBreak = merged[i + 1] { return true }; return false }()
            if atStart { t = String(t.drop(while: { $0 == " " })) }
            if atEnd { while t.hasSuffix(" ") { t.removeLast() } }
            if t.hasPrefix(" "), case .text(let prev)? = result.last, prev.hasSuffix(" ") { t.removeFirst() }
            if !t.isEmpty { result.append(.text(t)) }
        }
        while case .lineBreak? = result.last { result.removeLast() }
        while case .lineBreak? = result.first { result.removeFirst() }
        return result
    }
}

// MARK: - Visibility

extension MarkdownBlock {
    /// Whether the block shows anything. HTML comments and lone anchors don't.
    public var hasVisibleContent: Bool {
        switch self {
        case .paragraph(let inlines):
            return inlines.contains {
                switch $0 {
                case .anchor, .html: return false
                case .text(let t): return !t.trimmingCharacters(in: .whitespaces).isEmpty
                default: return true
                }
            }
        case .container(_, let blocks): return blocks.contains(where: \.hasVisibleContent)
        case .html: return false
        default: return true
        }
    }
}

extension BlockConverter {
    /// Converts a run of raw blocks, letting an HTML block that leaves a container open
    /// (`<details>`, `<div align="center">`…) wrap the Markdown up to the block that closes it.
    mutating func convertBlocks(_ raws: [RawBlock], slugger: inout Slugger) -> [MarkdownBlock] {
        let closing = Self.closingBlocks(in: raws)
        var out: [MarkdownBlock] = []
        var i = 0
        while i < raws.count, !Task.isCancelled {
            guard case .html(let html) = raws[i] else {
                out.append(convert(raws[i], slugger: &slugger))
                i += 1
                continue
            }
            var builder = HTMLTreeBuilder()
            builder.feed(html)
            if let end = closing[i] {
                var sources = [html]
                for k in (i + 1)...end {
                    if case .html(let h) = raws[k] {
                        builder.feed(h)
                        sources.append(h)
                    } else {
                        builder.insert([convert(raws[k], slugger: &slugger)])
                    }
                }
                out.append(Self.single(HTMLConverter.blocks(from: builder.finish(), slugger: &slugger),
                                       source: sources.joined(separator: "\n")))
                i = end + 1
            } else {
                out.append(Self.single(HTMLConverter.blocks(from: builder.finish(), slugger: &slugger), source: html))
                i += 1
            }
        }
        return out
    }

    /// For each HTML block that leaves a container (`<details>`, `<div>`…) open, the index of the
    /// later HTML block that closes all of them; blocks whose containers never close are absent.
    /// One pass over the blocks with a stack of open containers, so it stays linear however many
    /// containers are left unclosed.
    static func closingBlocks(in raws: [RawBlock]) -> [Int: Int] {
        var stack: [(name: String, owner: Int)] = []
        var openCount: [Int: Int] = [:]
        var closing: [Int: Int] = [:]
        for (k, raw) in raws.enumerated() {
            guard case .html(let html) = raw else { continue }
            var summary = HTMLTreeBuilder()
            summary.feed(html)
            for name in summary.unmatchedClosers {
                // Like a browser: close the innermost open `name` and everything inside it.
                guard let index = stack.lastIndex(where: { $0.name == name }) else { continue }
                for entry in stack[index...] {
                    openCount[entry.owner, default: 0] -= 1
                    if openCount[entry.owner] == 0 { closing[entry.owner] = k }
                }
                stack.removeSubrange(index...)
            }
            let opened = summary.openContainers
            if !opened.isEmpty {
                stack.append(contentsOf: opened.map { ($0, k) })
                openCount[k] = opened.count
            }
        }
        return closing
    }

    /// `result[k]` is true when no HTML container (`<details>`, `<div>`…) is left open after
    /// `raws[0..<k]`, so nothing later can pull those blocks into a container.
    static func balancedPrefixes(in raws: [RawBlock]) -> [Bool] {
        var stack: [String] = []
        var result = [true]
        result.reserveCapacity(raws.count + 1)
        for raw in raws {
            if case .html(let html) = raw {
                var summary = HTMLTreeBuilder()
                summary.feed(html)
                for name in summary.unmatchedClosers {
                    if let index = stack.lastIndex(of: name) { stack.removeSubrange(index...) }
                }
                stack.append(contentsOf: summary.openContainers)
            }
            result.append(stack.isEmpty)
        }
        return result
    }

    /// One block for the slot: the converted content, or the raw HTML when nothing in it is visible
    /// (comments, `<a id>` anchors), which keeps anchor lookup working.
    private static func single(_ blocks: [MarkdownBlock], source: String) -> MarkdownBlock {
        guard blocks.contains(where: \.hasVisibleContent) else { return .html(source) }
        return blocks.count == 1 ? blocks[0] : .container(alignment: .leading, blocks: blocks)
    }
}
