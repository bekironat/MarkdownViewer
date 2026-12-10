import MarkdownCore
import SwiftUI

/// Internal links are wrapped in this scheme so the reader's `OpenURLAction` can tell them
/// apart from web links and resolve them (anchors, relative files) itself.
public enum InternalLink {
    /// The URL scheme internal links use.
    public static let scheme = "mdviewer-link"

    /// The URL a link with `destination` opens: web, mail and phone links as they are, anything
    /// else (anchors, relative paths, wiki links) wrapped in scheme.
    public static func url(for destination: String) -> URL? {
        let trimmed = destination.trimmingCharacters(in: .whitespaces)
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
           ["http", "https", "mailto", "tel", "sms", "facetime"].contains(scheme) {
            return url
        }
        var components = URLComponents()
        components.scheme = scheme
        components.host = "go"
        components.queryItems = [URLQueryItem(name: "to", value: trimmed)]
        return components.url
    }

    /// The original destination of an internal link, or nil if `url` isn't one.
    public static func destination(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "to" })?.value
    }
}

struct InlineStyle {
    var textStyle: Font.TextStyle = .body
    var weight: Font.Weight = .regular
    var italic = false
    var code = false
    var strike = false
    var underline = false
    var link: URL?
    var color: Color?
    var superscript = false
    var subscriptText = false
    var highlight = false
    /// Overrides the theme's body design (headings use the heading design).
    var design: Font.Design?
    var theme = MarkdownTheme.default
}

enum InlineRenderer {
    static func render(_ inlines: [MarkdownInline], style: InlineStyle = InlineStyle(), theme: MarkdownTheme = .default,
                       searchTerm: String = "") -> AttributedString {
        var output = AttributedString()
        var current = style
        current.theme = theme
        var htmlStack: [(tag: String, saved: InlineStyle)] = []
        append(inlines, style: &current, htmlStack: &htmlStack, into: &output)
        if !searchTerm.isEmpty { highlight(searchTerm, in: &output, color: theme.searchHighlight) }
        return output
    }

    private static func append(_ inlines: [MarkdownInline], style: inout InlineStyle,
                               htmlStack: inout [(tag: String, saved: InlineStyle)], into out: inout AttributedString) {
        for inline in inlines {
            switch inline {
            case .text(let text):
                out.append(leaf(text, style))
            case .code(let code):
                var s = style
                s.code = true
                out.append(leaf(code.replacingOccurrences(of: " ", with: "\u{00A0}"), s))
            case .emphasis(let children):
                var s = style; s.italic = true
                append(children, style: &s, htmlStack: &htmlStack, into: &out)
            case .strong(let children):
                var s = style; s.weight = .semibold
                append(children, style: &s, htmlStack: &htmlStack, into: &out)
            case .strikethrough(let children):
                var s = style; s.strike = true
                append(children, style: &s, htmlStack: &htmlStack, into: &out)
            case .link(let destination, _, let children):
                var s = style; s.link = InternalLink.url(for: destination)
                append(children, style: &s, htmlStack: &htmlStack, into: &out)
            case .image(let source, let alt, _, _, _):
                var s = style
                s.link = InternalLink.url(for: source)
                s.color = .secondary
                out.append(leaf("🖼 " + (alt.isEmpty ? "image" : alt), s))
            case .softBreak:
                out.append(leaf(" ", style))
            case .lineBreak:
                out.append(leaf("\n", style))
            case .html(let tag):
                applyHTML(tag, style: &style, stack: &htmlStack)
            case .anchor:
                break
            case .math(let latex):
                out.append(math(latex, style: style))
            case .mark(let kind, let children):
                var s = style
                switch kind {
                case .highlight: s.highlight = true
                case .superscript: s.superscript = true
                case .inserted: s.underline = true
                }
                append(children, style: &s, htmlStack: &htmlStack, into: &out)
            case .abbreviation(let text, let title):
                var piece = leaf(text, style)
                if style.link == nil, let url = AbbreviationLink.url(word: text, title: title) {
                    piece.link = url
                    piece.underlineStyle = Text.LineStyle(pattern: .dot)
                }
                out.append(piece)
            case .footnoteReference(let label, let number):
                var s = style
                s.link = InternalLink.url(for: "#" + Footnote.anchor(for: label))
                s.textStyle = smaller(smaller(style.textStyle))
                s.weight = .semibold
                s.superscript = true
                // Thin spaces on both sides widen the tap target of a one-digit superscript.
                out.append(leaf("\u{2009}\(number)\u{2009}", s))
            }
        }
    }

    /// Simple inline HTML support: `<b>`, `<i>`, `<code>`, `<kbd>`, `<sub>`, `<sup>`, `<s>`, `<u>`, `<mark>`.
    private static func applyHTML(_ tag: String, style: inout InlineStyle, stack: inout [(tag: String, saved: InlineStyle)]) {
        let lower = tag.lowercased()
        let closing = lower.hasPrefix("</")
        let name = lower.trimmingCharacters(in: CharacterSet(charactersIn: "</>"))
            .split(whereSeparator: { $0 == " " || $0 == "/" }).first.map(String.init) ?? ""
        if closing {
            if let i = stack.lastIndex(where: { $0.tag == name }) {
                style = stack[i].saved
                stack.removeSubrange(i...)
            }
            return
        }
        if lower.hasSuffix("/>") { return }
        let saved = style
        switch name {
        case "b", "strong": style.weight = .semibold
        case "i", "em", "cite", "var": style.italic = true
        case "code", "kbd", "tt", "samp": style.code = true
        case "s", "del", "strike": style.strike = true
        case "u", "ins": style.underline = true
        case "sup": style.superscript = true
        case "sub": style.subscriptText = true
        case "mark": style.highlight = true
        case "small": style.textStyle = .footnote
        default: return
        }
        stack.append((name, saved))
    }

    private static func leaf(_ text: String, _ style: InlineStyle) -> AttributedString {
        var a = AttributedString(text)
        let textStyle = style.code ? smaller(style.textStyle) : style.textStyle
        let design = style.code ? style.theme.codeFontDesign : (style.design ?? style.theme.bodyFontDesign)
        var font = Font.system(textStyle, design: design).weight(style.weight)
        if style.italic { font = font.italic() }
        a.font = font
        if style.code { a.backgroundColor = style.theme.inlineCodeBackground }
        if style.highlight { a.backgroundColor = style.theme.searchHighlight }
        if style.strike { a.strikethroughStyle = .single }
        if style.underline { a.underlineStyle = .single }
        if let color = style.color { a.foregroundColor = color }
        if style.superscript { a.baselineOffset = 6 }
        if style.subscriptText { a.baselineOffset = -3 }
        if let link = style.link { a.link = link }
        return a
    }

    /// LaTeX as readable text in a serif face, with real raised and lowered runs for `^` and `_`.
    static func math(_ latex: String, style: InlineStyle) -> AttributedString {
        var out = AttributedString()
        for run in LaTeXText.runs(latex) {
            var textStyle = style.textStyle
            for _ in 0..<min(abs(run.level), 2) { textStyle = smaller(smaller(textStyle)) }
            var piece = AttributedString(run.text)
            piece.font = Font.system(textStyle, design: .serif).weight(style.weight)
            if run.level != 0 { piece.baselineOffset = CGFloat(run.level) * (run.level > 0 ? 6 : 4) }
            if let link = style.link { piece.link = link }
            if let color = style.color { piece.foregroundColor = color }
            out.append(piece)
        }
        return out
    }

    private static func smaller(_ style: Font.TextStyle) -> Font.TextStyle {
        switch style {
        case .body: .callout
        case .callout: .subheadline
        case .subheadline: .footnote
        case .footnote: .caption
        default: style
        }
    }

    static func highlight(_ term: String, in string: inout AttributedString, color: Color = .searchHighlight) {
        var searchRange = string.startIndex..<string.endIndex
        while let found = string[searchRange].range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
            string[found].backgroundColor = color
            searchRange = found.upperBound..<string.endIndex
        }
    }
}
