import Foundation

/// Turns images into links to them, for ``MarkdownParser/Options/noImages``.
enum ImagesAsLinks {
    /// Each image becomes a link to its source showing its alt text (or the source, when there's
    /// no alt text). An image inside a link becomes its alt text, since links can't nest.
    static func apply(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
        apply(inlines, insideLink: false)
    }

    private static func apply(_ inlines: [MarkdownInline], insideLink: Bool) -> [MarkdownInline] {
        guard inlines.contains(where: containsImage) else { return inlines }
        return inlines.map { inline in
            switch inline {
            case .image(let source, let alt, let title, _, _):
                let label = alt.isEmpty ? source : alt
                return insideLink ? .text(alt) : .link(destination: source, title: title, content: [.text(label)])
            case .link(let destination, let title, let content):
                return .link(destination: destination, title: title, content: apply(content, insideLink: true))
            case .emphasis(let content): return .emphasis(apply(content, insideLink: insideLink))
            case .strong(let content): return .strong(apply(content, insideLink: insideLink))
            case .strikethrough(let content): return .strikethrough(apply(content, insideLink: insideLink))
            case .mark(let mark, let content): return .mark(mark, apply(content, insideLink: insideLink))
            default: return inline
            }
        }
    }

    private static func containsImage(_ inline: MarkdownInline) -> Bool {
        switch inline {
        case .image: true
        case .link(_, _, let content), .emphasis(let content), .strong(let content),
             .strikethrough(let content), .mark(_, let content):
            content.contains(where: containsImage)
        default: false
        }
    }
}
