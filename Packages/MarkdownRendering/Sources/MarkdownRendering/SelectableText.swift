import MarkdownCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The whole document as one selectable text, so a selection can run across headings,
/// paragraphs, lists and tables. Formatting is kept (headings, emphasis, code, lists, quotes,
/// links); diagrams show their source and images their description.
public struct SelectableMarkdownView: View {
    let document: MarkdownDocument

    public init(_ document: MarkdownDocument) {
        self.document = document
    }

    public var body: some View {
        SelectableTextView(text: MarkdownAttributedText.make(document))
            .ignoresSafeArea(.container, edges: .bottom)
    }
}

#if canImport(UIKit)
private struct SelectableTextView: UIViewRepresentable {
    let text: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.dataDetectorTypes = []
        view.backgroundColor = .systemBackground
        view.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 40, right: 16)
        view.attributedText = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.attributedText != text { view.attributedText = text }
    }
}
#else
private struct SelectableTextView: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.textContainerInset = NSSize(width: 16, height: 20)
            view.textStorage?.setAttributedString(text)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.attributedString() != text else { return }
        view.textStorage?.setAttributedString(text)
    }
}
#endif

/// Builds one attributed string from a document's blocks.
@MainActor
enum MarkdownAttributedText {
    #if canImport(UIKit)
    static var label: PlatformColor { .label }
    static var secondary: PlatformColor { .secondaryLabel }
    static var link: PlatformColor { .link }
    static func font(_ style: UIFont.TextStyle) -> PlatformFont { .preferredFont(forTextStyle: style) }
    #else
    static var label: PlatformColor { .labelColor }
    static var secondary: PlatformColor { .secondaryLabelColor }
    static var link: PlatformColor { .linkColor }
    static func font(_ style: NSFont.TextStyle) -> PlatformFont { .preferredFont(forTextStyle: style) }
    #endif

    static func make(_ document: MarkdownDocument) -> NSAttributedString {
        var builder = Builder()
        for block in document.blocks { builder.add(block, depth: 0) }
        return builder.output
    }

    @MainActor
    struct Builder {
        let output = NSMutableAttributedString()
        let body = MarkdownAttributedText.font(.body)

        mutating func add(_ block: MarkdownBlock, depth: Int, prefix: String = "", tight: Bool = false) {
            let indent = CGFloat(depth) * 22
            switch block {
            case .heading(let level, let content, _):
                let style: [PlatformFont.TextStyle] = [.title1, .title2, .title3, .headline, .subheadline, .subheadline]
                let font = MarkdownAttributedText.font(style[min(max(level, 1), 6) - 1]).bold
                paragraph(inlines(content, font: font), indent: indent, spacingBefore: 14)
            case .paragraph(let content):
                paragraph(prefixed(prefix, inlines(content, font: body)), indent: indent, hanging: prefix.isEmpty ? 0 : 22, tight: tight)
            case .codeBlock(let language, let code):
                let font = PlatformFont.monospacedSystemFont(ofSize: body.pointSize * 0.88, weight: .regular)
                let text = NSMutableAttributedString(string: code, attributes: [.font: font, .foregroundColor: MarkdownAttributedText.label])
                if let language, !language.isEmpty {
                    text.insert(NSAttributedString(string: language.uppercased() + "\n", attributes: [
                        .font: MarkdownAttributedText.font(.caption1), .foregroundColor: MarkdownAttributedText.secondary,
                    ]), at: 0)
                }
                text.addAttribute(.backgroundColor, value: PlatformColor(Color.codeBackground), range: NSRange(location: 0, length: text.length))
                paragraph(text, indent: indent + 8, tight: true)
            case .blockQuote(let children, let callout):
                if let callout {
                    paragraph(NSAttributedString(string: callout.rawValue.capitalized, attributes: [
                        .font: body.bold, .foregroundColor: PlatformColor(MarkdownTheme.default.calloutColor(callout)),
                    ]), indent: indent + 14)
                }
                let start = output.length
                children.forEach { add($0, depth: depth + 1) }
                output.addAttribute(.foregroundColor, value: MarkdownAttributedText.secondary,
                                    range: NSRange(location: start, length: output.length - start))
            case .list(let list):
                for (offset, item) in list.items.enumerated() {
                    var marker = list.ordered ? "\(list.start + offset)." : (depth % 2 == 0 ? "•" : "◦")
                    if let checked = item.checkbox { marker = checked ? "☑" : "☐" }
                    for (index, child) in item.blocks.enumerated() {
                        if index == 0, case .paragraph = child {
                            add(child, depth: depth, prefix: marker + "\t", tight: list.tight)
                        } else {
                            if index == 0 { paragraph(NSAttributedString(string: marker, attributes: [.font: body]), indent: indent, tight: true) }
                            add(child, depth: depth + 1, tight: list.tight)
                        }
                    }
                    if item.blocks.isEmpty { paragraph(NSAttributedString(string: marker), indent: indent) }
                }
            case .table(let table):
                let header = NSMutableAttributedString()
                for (c, cell) in table.header.enumerated() {
                    if c > 0 { header.append(NSAttributedString(string: "\t")) }
                    header.append(inlines(cell, font: body.bold))
                }
                paragraph(header, indent: indent, tabs: true)
                for row in table.rows {
                    let line = NSMutableAttributedString()
                    for (c, cell) in row.enumerated() {
                        if c > 0 { line.append(NSAttributedString(string: "\t")) }
                        line.append(inlines(cell, font: body))
                    }
                    paragraph(line, indent: indent, tabs: true)
                }
            case .thematicBreak:
                paragraph(NSAttributedString(string: "———", attributes: [.font: body, .foregroundColor: MarkdownAttributedText.secondary]),
                          indent: indent)
            case .html(let html):
                let text = HTMLBlockView.visibleText(html)
                if !text.isEmpty { paragraph(plain(text), indent: indent) }
            case .frontMatter:
                break
            case .footnote(let note):
                let start = output.length
                for (index, child) in note.blocks.enumerated() {
                    add(child, depth: depth, prefix: index == 0 ? "\(note.number).\t" : "")
                }
                output.addAttribute(.font, value: MarkdownAttributedText.font(.footnote),
                                    range: NSRange(location: start, length: output.length - start))
            case .container(_, let children):
                children.forEach { add($0, depth: depth) }
            case .details(let summary, let children, _):
                paragraph(inlines(summary, font: body.bold), indent: indent)
                children.forEach { add($0, depth: depth + 1) }
            case .definitionList(let items):
                for item in items {
                    paragraph(inlines(item.term, font: body.bold), indent: indent)
                    for definition in item.definitions { definition.forEach { add($0, depth: depth + 1) } }
                }
            case .admonition(let note):
                if !note.title.isEmpty { paragraph(inlines(note.title, font: body.bold), indent: indent) }
                note.blocks.forEach { add($0, depth: depth + 1) }
            case .tabs(let tabs, _):
                for tab in tabs {
                    paragraph(inlines(tab.title, font: body.bold), indent: indent)
                    tab.blocks.forEach { add($0, depth: depth + 1) }
                }
            }
        }

        private func plain(_ text: String) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: body, .foregroundColor: MarkdownAttributedText.label])
        }

        private func prefixed(_ prefix: String, _ text: NSAttributedString) -> NSAttributedString {
            guard !prefix.isEmpty else { return text }
            let out = NSMutableAttributedString(string: prefix, attributes: [.font: body, .foregroundColor: MarkdownAttributedText.label])
            out.append(text)
            return out
        }

        /// Appends `text` as a paragraph of its own.
        private mutating func paragraph(_ text: NSAttributedString, indent: CGFloat, hanging: CGFloat = 0,
                                        spacingBefore: CGFloat = 0, tabs: Bool = false, tight: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = indent
            style.headIndent = indent + hanging
            style.paragraphSpacing = tight ? 2 : 8
            style.paragraphSpacingBefore = spacingBefore
            style.lineSpacing = 2
            style.tabStops = tabs
                ? (1...12).map { NSTextTab(textAlignment: .left, location: indent + CGFloat($0) * 140) }
                : [NSTextTab(textAlignment: .left, location: indent + max(hanging, 22))]
            let piece = NSMutableAttributedString(attributedString: text)
            if output.length > 0 { piece.insert(NSAttributedString(string: "\n"), at: 0) }
            piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
            output.append(piece)
        }

        // MARK: Inlines

        func inlines(_ content: [MarkdownInline], font: PlatformFont) -> NSAttributedString {
            let out = NSMutableAttributedString()
            append(content, font: font, extra: [:], into: out)
            return out
        }

        private func append(_ content: [MarkdownInline], font: PlatformFont, extra: [NSAttributedString.Key: Any],
                            into out: NSMutableAttributedString) {
            func text(_ string: String, _ font: PlatformFont, _ more: [NSAttributedString.Key: Any] = [:]) {
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: MarkdownAttributedText.label]
                attributes.merge(extra) { _, new in new }
                attributes.merge(more) { _, new in new }
                out.append(NSAttributedString(string: string, attributes: attributes))
            }
            for inline in content {
                switch inline {
                case .text(let s): text(s, font)
                case .code(let s):
                    text(s, PlatformFont.monospacedSystemFont(ofSize: font.pointSize * 0.9, weight: .regular),
                         [.backgroundColor: PlatformColor(Color.inlineCodeBackground)])
                case .emphasis(let c): append(c, font: font.italic, extra: extra, into: out)
                case .strong(let c): append(c, font: font.bold, extra: extra, into: out)
                case .strikethrough(let c):
                    append(c, font: font, extra: extra.merging([.strikethroughStyle: NSUnderlineStyle.single.rawValue]) { _, n in n }, into: out)
                case .mark(let kind, let c):
                    let more: [NSAttributedString.Key: Any] = switch kind {
                    case .highlight: [.backgroundColor: PlatformColor(Color.searchHighlight)]
                    case .inserted: [.underlineStyle: NSUnderlineStyle.single.rawValue]
                    case .superscript: [.baselineOffset: font.pointSize * 0.35]
                    }
                    append(c, font: kind == .superscript ? font.withSize(font.pointSize * 0.75) : font,
                           extra: extra.merging(more) { _, n in n }, into: out)
                case .link(let destination, _, let c):
                    var more: [NSAttributedString.Key: Any] = [.foregroundColor: MarkdownAttributedText.link]
                    if let url = URL(string: destination), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                        more[.link] = url
                    }
                    append(c, font: font, extra: extra.merging(more) { _, n in n }, into: out)
                case .image(_, let alt, _, _, _):
                    if !alt.isEmpty { text(alt, font, [.foregroundColor: MarkdownAttributedText.secondary]) }
                case .softBreak: text(" ", font)
                case .lineBreak: text("\u{2028}", font)
                case .html(let html):
                    if html.lowercased().hasPrefix("<br") { text("\u{2028}", font) }
                case .anchor: break
                case .footnoteReference(_, let number):
                    text("\(number)", font.withSize(font.pointSize * 0.7), [.baselineOffset: font.pointSize * 0.35,
                                                                           .foregroundColor: MarkdownAttributedText.link])
                case .math(let latex):
                    for run in LaTeXText.runs(latex) {
                        let size = run.level == 0 ? font.pointSize : font.pointSize * 0.72
                        text(run.text, PlatformFont.serif(size: size, italic: false),
                             [.baselineOffset: CGFloat(run.level) * font.pointSize * 0.32])
                    }
                case .abbreviation(let word, _): text(word, font)
                }
            }
        }
    }
}

extension PlatformFont {
    #if canImport(UIKit)
    var bold: PlatformFont { withTraits(.traitBold) }
    var italic: PlatformFont { withTraits(.traitItalic) }
    private func withTraits(_ trait: UIFontDescriptor.SymbolicTraits) -> PlatformFont {
        fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(trait)).map { UIFont(descriptor: $0, size: pointSize) } ?? self
    }
    static func serif(size: CGFloat, italic: Bool) -> PlatformFont {
        let base = UIFont.systemFont(ofSize: size).fontDescriptor
        let descriptor = base.withDesign(.serif) ?? base
        return UIFont(descriptor: descriptor, size: size)
    }
    #else
    var bold: PlatformFont { withTraits(.bold) }
    var italic: PlatformFont { withTraits(.italic) }
    private func withTraits(_ trait: NSFontDescriptor.SymbolicTraits) -> PlatformFont {
        NSFont(descriptor: fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(trait)), size: pointSize) ?? self
    }
    static func serif(size: CGFloat, italic: Bool) -> PlatformFont {
        let base = NSFont.systemFont(ofSize: size).fontDescriptor
        return NSFont(descriptor: base.withDesign(.serif) ?? base, size: size) ?? .systemFont(ofSize: size)
    }
    #endif
}
