import MarkdownCore
import SwiftUI

public struct BlockView: View {
    let block: MarkdownBlock
    var depth = 0
    @Environment(\.renderContext) private var context

    public init(block: MarkdownBlock, depth: Int = 0) {
        self.block = block
        self.depth = depth
    }

    public var body: some View {
        switch block {
        case .heading(let level, let content, _):
            HeadingView(level: level, content: content)
        case .paragraph(let inlines):
            if let images = Self.standaloneImages(inlines) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                        ImageBlockView(source: image.source, alt: image.alt)
                    }
                }
            } else {
                Text(InlineRenderer.render(inlines, searchTerm: context.searchTerm))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .codeBlock(let language, let code):
            if language == "mermaid" {
                MermaidBlockView(source: code)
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
                .fill(Color.hairline)
                .frame(height: 1)
                .padding(.vertical, 8)
        case .html(let html):
            HTMLBlockView(html: html)
        case .frontMatter(let language, let text):
            FrontMatterView(language: language, text: text)
        case .footnote(let note):
            FootnoteView(note: note, depth: depth)
        }
    }

    /// A paragraph made only of images (and whitespace) renders them as block images.
    static func standaloneImages(_ inlines: [MarkdownInline]) -> [(source: String, alt: String)]? {
        var images: [(String, String)] = []
        for inline in inlines {
            switch inline {
            case .image(let source, let alt, _): images.append((source, alt))
            case .link(_, _, let content) where content.count == 1:
                if case .image(let source, let alt, _) = content[0] { images.append((source, alt)) } else { return nil }
            case .softBreak, .lineBreak: continue
            case .text(let t) where t.trimmingCharacters(in: .whitespaces).isEmpty: continue
            default: return nil
            }
        }
        return images.isEmpty ? nil : images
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
    let level: Int
    let content: [MarkdownInline]
    @Environment(\.renderContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(InlineRenderer.render(content, style: InlineStyle(textStyle: textStyle, weight: weight), searchTerm: context.searchTerm))
                .foregroundStyle(level >= 5 ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if level <= 2 {
                Rectangle().fill(Color.hairline).frame(height: 1)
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
}

struct QuoteView: View {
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
        switch callout {
        case .note: .blue
        case .tip: .green
        case .important: .purple
        case .warning: .orange
        case .caution: .red
        case nil: .secondary
        }
    }

    private func icon(_ callout: Callout) -> String {
        switch callout {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "exclamationmark.octagon"
        }
    }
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
    let note: Footnote
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if note.number == 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle().fill(Color.hairline).frame(height: 1)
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
