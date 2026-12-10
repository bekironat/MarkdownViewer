import MarkdownCore
import SwiftUI

/// Draws one Markdown block, using the custom renderers and theme in the environment.
public struct BlockView: View {
    let block: MarkdownBlock
    var depth = 0
    var usesCustomRenderers = true
    @Environment(\.renderContext) private var context
    @Environment(\.blockAlignment) private var alignment
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.markdownRenderers) private var renderers
    @Environment(\.markdownTheme) private var theme

    /// Draws `block`. `depth` is how deeply it is nested in lists and quotes.
    public init(block: MarkdownBlock, depth: Int = 0) {
        self.block = block
        self.depth = depth
    }

    init(block: MarkdownBlock, depth: Int, usesCustomRenderers: Bool) {
        self.block = block
        self.depth = depth
        self.usesCustomRenderers = usesCustomRenderers
    }

    public var body: some View {
        Group {
            if usesCustomRenderers, !renderers.isEmpty, let custom = renderers.view(for: block) {
                custom
            } else {
                builtIn
            }
        }
        .tint(optional: depth == 0 ? theme.accentColor : nil)
        .modifier(AbbreviationPopoverIfNeeded(enabled: depth == 0 && block.hasAbbreviations))
    }

    @ViewBuilder private var builtIn: some View {
        switch block {
        case .heading(let level, let content, _):
            HeadingView(level: level, content: content)
        case .paragraph(let inlines):
            if let images = Self.standaloneImages(inlines, colorScheme: colorScheme) {
                if !images.isEmpty { ImageRow(images: images) }
            } else if block.hasVisibleContent {
                Text(InlineRenderer.render(inlines, theme: theme, searchTerm: context.searchTerm))
                    .lineSpacing(theme.lineSpacing)
                    .foregroundStyle(optional: theme.textColor)
                    .multilineTextAlignment(alignment.textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
            }
        case .codeBlock(let language, let code):
            if language == "mermaid" {
                MermaidBlockView(source: code)
            } else if language == "math" {
                MathBlockView(latex: code)
            } else {
                CodeBlockView(language: language, code: code)
            }
        case .blockQuote(let blocks, let callout):
            QuoteView(blocks: blocks, callout: callout, depth: depth)
        case .list(let list):
            ListBlockView(list: list, depth: depth)
        case .table(let table):
            TableBlockView(table: table)
        case .thematicBreak:
            Rectangle()
                .fill(theme.ruleColor)
                .frame(height: 1)
                .padding(.vertical, 8)
        case .html(let html):
            HTMLBlockView(html: html)
        case .frontMatter(let language, let text):
            FrontMatterView(language: language, text: text)
        case .footnote(let note):
            FootnoteView(note: note, depth: depth)
        case .container(let containerAlignment, let blocks):
            // A plain grouping (leading) keeps the alignment it's inside.
            BlockStack(blocks: blocks, depth: depth, spacing: 10)
                .environment(\.blockAlignment, containerAlignment == .leading ? alignment : containerAlignment)
        case .details(let summary, let blocks, let isOpen):
            DetailsView(summary: summary, blocks: blocks, isOpen: isOpen, depth: depth)
        case .definitionList(let items):
            DefinitionListView(items: items, depth: depth)
        case .admonition(let note):
            AdmonitionView(note: note, depth: depth)
        case .tabs(let tabs, let selected):
            TabsView(tabs: tabs, selected: selected, depth: depth)
        }
    }

    /// A paragraph made only of images (linked or not, separated by whitespace) renders them as images.
    /// Images tagged `#gh-dark-mode-only` / `#gh-light-mode-only` show only in that appearance.
    static func standaloneImages(_ inlines: [MarkdownInline], colorScheme: ColorScheme) -> [StandaloneImage]? {
        var images: [StandaloneImage] = []
        var sawImage = false
        func add(_ inline: MarkdownInline, link: String?) -> Bool {
            guard case .image(let source, let alt, _, let width, let height) = inline else { return false }
            sawImage = true
            if source.hasSuffix("#gh-dark-mode-only"), colorScheme != .dark { return true }
            if source.hasSuffix("#gh-light-mode-only"), colorScheme == .dark { return true }
            images.append(StandaloneImage(source: source, alt: alt, width: width, height: height, link: link))
            return true
        }
        for inline in inlines {
            switch inline {
            case .image: _ = add(inline, link: nil)
            case .link(let destination, _, let content):
                // A linked image, or a linked <picture> (one image per appearance).
                for item in content {
                    if case .text(let t) = item, t.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                    if !add(item, link: destination) { return nil }
                }
            case .softBreak, .lineBreak, .anchor: continue
            case .text(let t) where t.trimmingCharacters(in: .whitespaces).isEmpty: continue
            default: return nil
            }
        }
        return sawImage ? images : nil
    }
}

/// Renders a sequence of blocks (used inside lists and quotes).
struct BlockStack: View {
    let blocks: [MarkdownBlock]
    var depth = 0
    var spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block, depth: depth)
            }
        }
    }
}

struct HeadingView: View {
    @Environment(\.markdownTheme) private var theme
    let level: Int
    let content: [MarkdownInline]
    @Environment(\.renderContext) private var context
    @Environment(\.blockAlignment) private var alignment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(InlineRenderer.render(content, style: InlineStyle(textStyle: textStyle, weight: weight, design: theme.headingFontDesign),
                                       theme: theme, searchTerm: context.searchTerm))
                .foregroundStyle(headingColor)
                .multilineTextAlignment(alignment.textAlignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
                .accessibilityAddTraits(.isHeader)
            if level <= 2, theme.headingRules {
                Rectangle().fill(theme.ruleColor).frame(height: 1)
            }
        }
        .padding(.top, level <= 2 ? 14 : 8)
    }

    private var textStyle: Font.TextStyle {
        switch level {
        case 1: .largeTitle
        case 2: .title2
        case 3: .title3
        case 4: .headline
        default: .subheadline
        }
    }

    private var weight: Font.Weight { level <= 2 ? .bold : .semibold }

    private var headingColor: AnyShapeStyle {
        if let color = theme.headingColor { return AnyShapeStyle(level >= 5 ? color.opacity(0.75) : color) }
        return level >= 5 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }
}

struct QuoteView: View {
    @Environment(\.markdownTheme) private var theme
    let blocks: [MarkdownBlock]
    let callout: Callout?
    let depth: Int

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(tint.opacity(callout == nil ? 0.35 : 0.9))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 8) {
                if let callout {
                    Label(callout.rawValue.capitalized, systemImage: icon(callout))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                }
                BlockStack(blocks: blocks, depth: depth + 1, spacing: 8)
                    .foregroundStyle(callout == nil ? .secondary : .primary)
            }
            .padding(.vertical, 4)
        }
        .padding(.vertical, callout == nil ? 0 : 6)
        .padding(.trailing, callout == nil ? 0 : 8)
        .background {
            if callout != nil {
                RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.08))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var tint: Color {
        guard let callout else { return theme.quoteBarColor ?? .secondary }
        return theme.calloutColor(callout)
    }

    private func icon(_ callout: Callout) -> String { callout.symbolName }
}

struct ListBlockView: View {
    let list: MarkdownList
    let depth: Int
    @Environment(\.renderContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: list.tight ? 5 : 10) {
            ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(index: index, item: item)
                        .frame(minWidth: list.ordered ? 22 : 12, alignment: .trailing)
                    BlockStack(blocks: item.blocks, depth: depth + 1, spacing: list.tight ? 4 : 8)
                }
            }
        }
    }

    @ViewBuilder
    private func marker(index: Int, item: MarkdownListItem) -> some View {
        if let checked = item.checkbox {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .foregroundStyle(checked ? Color.accentColor : .secondary)
                .font(.body)
        } else if list.ordered {
            Text("\(list.start + index).")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } else {
            Text(["•", "◦", "▪︎"][depth % 3])
                .foregroundStyle(.secondary)
        }
    }
}

/// Document metadata, collapsed by default: readers rarely need it, but it shouldn't vanish.
struct FrontMatterView: View {
    let language: String
    let text: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            CodeBlockView(language: language, code: text)
                .padding(.top, 6)
        } label: {
            Label {
                Text(summary).lineLimit(1)
            } icon: {
                Image(systemName: "list.bullet.rectangle")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .tint(.secondary)
        .padding(.bottom, 4)
    }

    /// "Metadata · title, date, tags"
    private var summary: String {
        let separator: Character = language == "toml" ? "=" : ":"
        let keys = text.split(separator: "\n").compactMap { line -> String? in
            guard let first = line.first, first.isLetter || first.isNumber || first == "_",
                  let end = line.firstIndex(of: separator) else { return nil }
            let key = line[..<end].trimmingCharacters(in: .whitespaces)
            return key.contains(" ") ? nil : key
        }
        return keys.isEmpty ? "Metadata" : "Metadata · " + keys.prefix(6).joined(separator: ", ")
    }
}

/// One footnote at the end of the document. The first one starts the "Footnotes" section.
struct FootnoteView: View {
    @Environment(\.markdownTheme) private var theme
    let note: Footnote
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if note.number == 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle().fill(theme.ruleColor).frame(height: 1)
                    Text("Footnotes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.top, 16)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(note.number).")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 22, alignment: .trailing)
                BlockStack(blocks: note.blocks, depth: depth + 1, spacing: 8)
                if let back = InternalLink.url(for: "#" + Footnote.referenceAnchor(for: note.label)) {
                    Link(destination: back) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.footnote.weight(.semibold))
                    }
                    .accessibilityLabel("Back to reference \(note.number)")
                }
            }
        }
    }
}

/// Display math (`$$ … $$`, ```` ```math ````): the formula centered on its own, scrolling sideways
/// when it's wider than the page. Long-press copies the LaTeX.
struct MathBlockView: View {
    @Environment(\.markdownTheme) private var theme
    let latex: String
    @Environment(\.renderContext) private var context

    var body: some View {
        // Centered when it fits; scrolls sideways when it doesn't.
        ViewThatFits(in: .horizontal) {
            formulaText.frame(maxWidth: .infinity)
            ScrollView(.horizontal) { formulaText }
                .scrollIndicators(.hidden)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button { Clipboard.copy(latex) } label: { Label("Copy LaTeX", systemImage: "doc.on.doc") }
        }
        .accessibilityLabel(LaTeXText.plainText(latex))
    }

    @ViewBuilder private var formulaText: some View {
        if latex.count > Self.maxTypesetLength {
            // Very long formulas stay readable text rather than thousands of drawn pieces.
            Text(InlineRenderer.math(latex, style: InlineStyle(textStyle: .title3, theme: theme)))
                .multilineTextAlignment(.center)
                .fixedSize()
                .padding(.vertical, 10)
        } else {
            typeset
        }
    }

    static let maxTypesetLength = 5_000

    private var typeset: some View {
        MathFormulaView(node: MathParser.parse(latex))
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(isMatch ? RoundedRectangle(cornerRadius: 6).fill(theme.searchHighlight.opacity(0.5)) : nil)
            .padding(.vertical, 2)
    }

    /// The formula's readable text contains the search term.
    private var isMatch: Bool {
        !context.searchTerm.isEmpty
            && LaTeXText.plainText(latex).range(of: context.searchTerm, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

struct HTMLBlockView: View {
    let html: String
    @Environment(\.renderContext) private var context

    var body: some View {
        let text = Self.visibleText(html)
        if !text.isEmpty {
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func visibleText(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</?[A-Za-z][^>]*>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Terms in bold, each definition indented below its term.
struct DefinitionListView: View {
    @Environment(\.markdownTheme) private var theme
    let items: [DefinitionItem]
    var depth = 0
    @Environment(\.renderContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if !item.term.isEmpty {
                    Text(InlineRenderer.render(item.term, style: InlineStyle(weight: .semibold),
                                               theme: theme, searchTerm: context.searchTerm))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, index > 0 && !items[index - 1].definitions.isEmpty ? 6 : 0)
                }
                ForEach(Array(item.definitions.enumerated()), id: \.offset) { _, definition in
                    BlockStack(blocks: definition, depth: depth + 1, spacing: 8)
                        .padding(.leading, 24)
                }
            }
        }
    }
}

extension View {
    /// `foregroundStyle` only when a color is given, so an enclosing style (a quote's secondary) still applies otherwise.
    @ViewBuilder func foregroundStyle(optional color: Color?) -> some View {
        if let color { foregroundStyle(color) } else { self }
    }

    /// `tint` only when a color is given, so the app's own tint applies otherwise.
    @ViewBuilder func tint(optional color: Color?) -> some View {
        if let color { tint(color) } else { self }
    }
}

/// Adds abbreviation popovers only to blocks that have abbreviations.
private struct AbbreviationPopoverIfNeeded: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled { content.modifier(AbbreviationPopovers()) } else { content }
    }
}
