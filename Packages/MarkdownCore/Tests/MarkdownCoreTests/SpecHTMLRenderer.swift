import Foundation
@testable import MarkdownCore

/// Writes a parsed document as HTML the way cmark and cmark-gfm do, so the parser can be checked
/// against the CommonMark and GFM spec examples. Only the tests use it.
///
/// Blocks and inlines that the specs don't cover (math, admonitions, tabs…) get a plausible
/// rendering, but no spec example expects them.
struct SpecHTMLRenderer {
    private var out = ""

    static func render(_ document: MarkdownDocument) -> String {
        var renderer = SpecHTMLRenderer()
        for block in document.blocks { renderer.block(block, tight: false) }
        return renderer.out
    }

    /// Starts a new line unless the output is empty or already ends with one, as cmark's `cr()`.
    private mutating func cr() {
        if let last = out.last, last != "\n" { out += "\n" }
    }

    private mutating func block(_ block: MarkdownBlock, tight: Bool) {
        switch block {
        case .heading(let level, let content, _):
            cr()
            out += "<h\(level)>"
            inlines(content)
            out += "</h\(level)>\n"
        case .paragraph(let content):
            if tight {
                inlines(content)
            } else {
                cr()
                out += "<p>"
                inlines(content)
                out += "</p>\n"
            }
        case .codeBlock(let language, let code):
            cr()
            out += "<pre><code"
            if let language, !language.isEmpty { out += " class=\"language-\(Self.escape(language))\"" }
            // The parser keeps code without its final line break; cmark ends every line with one.
            out += ">" + Self.escape(code)
            if !code.isEmpty { out += "\n" }
            out += "</code></pre>\n"
        case .blockQuote(let blocks, let callout):
            cr()
            out += callout.map { "<blockquote class=\"\($0.rawValue)\">\n" } ?? "<blockquote>\n"
            for child in blocks { self.block(child, tight: false) }
            cr()
            out += "</blockquote>\n"
        case .list(let list):
            cr()
            if list.ordered {
                out += list.start == 1 ? "<ol>\n" : "<ol start=\"\(list.start)\">\n"
            } else {
                out += "<ul>\n"
            }
            for item in list.items {
                cr()
                out += "<li>"
                if let checked = item.checkbox {
                    out += checked ? "<input checked=\"\" disabled=\"\" type=\"checkbox\"> "
                                   : "<input disabled=\"\" type=\"checkbox\"> "
                }
                for child in item.blocks { self.block(child, tight: list.tight) }
                out += "</li>\n"
            }
            cr()
            out += list.ordered ? "</ol>\n" : "</ul>\n"
        case .table(let table):
            cr()
            out += "<table>\n<thead>\n<tr>\n"
            for (column, cell) in table.header.enumerated() { tableCell("th", cell, table.alignments[column]) }
            out += "</tr>\n</thead>\n"
            if !table.rows.isEmpty {
                out += "<tbody>\n"
                for row in table.rows {
                    out += "<tr>\n"
                    for (column, cell) in row.enumerated() { tableCell("td", cell, table.alignments[column]) }
                    out += "</tr>\n"
                }
                out += "</tbody>\n"
            }
            out += "</table>\n"
        case .thematicBreak:
            cr()
            out += "<hr />\n"
        case .html(let source):
            cr()
            out += source
            cr()
        case .frontMatter:
            break
        case .footnote(let note):
            cr()
            out += "<section class=\"footnote\" id=\"\(Footnote.anchor(for: note.label))\">\n"
            for child in note.blocks { self.block(child, tight: false) }
            cr()
            out += "</section>\n"
        case .container(let alignment, let blocks):
            cr()
            out += "<div align=\"\(alignment.rawValue)\">\n"
            for child in blocks { self.block(child, tight: false) }
            cr()
            out += "</div>\n"
        case .details(let summary, let blocks, let isOpen):
            cr()
            out += isOpen ? "<details open>\n<summary>" : "<details>\n<summary>"
            inlines(summary)
            out += "</summary>\n"
            for child in blocks { self.block(child, tight: false) }
            cr()
            out += "</details>\n"
        case .definitionList(let items):
            cr()
            out += "<dl>\n"
            for item in items {
                out += "<dt>"
                inlines(item.term)
                out += "</dt>\n"
                for definition in item.definitions {
                    out += "<dd>"
                    for child in definition { self.block(child, tight: true) }
                    out += "</dd>\n"
                }
            }
            out += "</dl>\n"
        case .admonition(let note):
            cr()
            out += "<div class=\"admonition \(Self.escape(note.kind))\">\n"
            for child in note.blocks { self.block(child, tight: false) }
            cr()
            out += "</div>\n"
        case .tabs(let tabs, _):
            for tab in tabs {
                cr()
                out += "<div class=\"tab\">\n"
                for child in tab.blocks { self.block(child, tight: false) }
                cr()
                out += "</div>\n"
            }
        }
    }

    private mutating func tableCell(_ tag: String, _ content: [MarkdownInline], _ alignment: TableAlignment) {
        switch alignment {
        case .none: out += "<\(tag)>"
        case .left: out += "<\(tag) align=\"left\">"
        case .center: out += "<\(tag) align=\"center\">"
        case .right: out += "<\(tag) align=\"right\">"
        }
        inlines(content)
        out += "</\(tag)>\n"
    }

    private mutating func inlines(_ content: [MarkdownInline]) {
        for inline in content { self.inline(inline) }
    }

    private mutating func inline(_ inline: MarkdownInline) {
        switch inline {
        case .text(let text): out += Self.escape(text)
        case .code(let code): out += "<code>" + Self.escape(code) + "</code>"
        case .emphasis(let content): wrap("em", content)
        case .strong(let content): wrap("strong", content)
        case .strikethrough(let content): wrap("del", content)
        case .link(let destination, let title, let content):
            out += "<a href=\"" + Self.escape(Self.normalizeURL(destination)) + "\""
            if let title { out += " title=\"" + Self.escape(title) + "\"" }
            out += ">"
            inlines(content)
            out += "</a>"
        case .image(let source, let alt, let title, _, _):
            out += "<img src=\"" + Self.escape(Self.normalizeURL(source)) + "\" alt=\"" + Self.escape(alt) + "\""
            if let title { out += " title=\"" + Self.escape(title) + "\"" }
            out += " />"
        case .softBreak: out += "\n"
        case .lineBreak: out += "<br />\n"
        case .html(let source): out += source
        case .anchor(let name): out += "<a id=\"" + Self.escape(name) + "\"></a>"
        case .footnoteReference(let label, let number):
            out += "<sup><a href=\"#\(Footnote.anchor(for: label))\">\(number)</a></sup>"
        case .math(let latex): out += "<span class=\"math\">" + Self.escape(latex) + "</span>"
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

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            default: result.append(character)
            }
        }
        return result
    }

    /// Percent-encodes a URL as cmark's `houdini_escape_href` does: existing `%XX` escapes and
    /// URL punctuation stay, everything else is encoded byte by byte.
    static func normalizeURL(_ url: String) -> String {
        let safe = Set("-_.+!*'(),%#@?=;:/,+&$~".utf8)
        let bytes = Array(url.utf8)
        var result = ""
        for byte in bytes {
            let isAlnum = (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
            if isAlnum || safe.contains(byte) {
                result.unicodeScalars.append(Unicode.Scalar(byte))
            } else {
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }
}

/// Makes two HTML fragments comparable: line breaks between tags and around the output are
/// ignored, and `<br>`/`<hr>` match their self-closing forms. Everything else must match.
func normalizeSpecHTML(_ html: String) -> String {
    var text = html
    text = text.replacingOccurrences(of: #">\s*\n\s*<"#, with: "><", options: .regularExpression)
    text = text.replacingOccurrences(of: "<br>", with: "<br />")
    text = text.replacingOccurrences(of: "<hr>", with: "<hr />")
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}
