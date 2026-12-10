import MarkdownCore
import SwiftUI

/// How Markdown looks: fonts, colors and spacing. Set it with `.markdownTheme(_:)`; every block
/// below uses it. Start from `.default` (the reader's own look) and change what you need:
///
/// ```swift
/// var theme = MarkdownTheme.default
/// theme.bodyFontDesign = .serif
/// theme.accentColor = .teal
/// theme.syntaxColors[.keyword] = .pink
/// MarkdownDocumentView(document).markdownTheme(theme)
/// ```
///
/// Text sizes follow Dynamic Type, so themes pick designs and weights rather than point sizes.
public struct MarkdownTheme: Sendable, Equatable {
    // MARK: Text

    /// Paragraphs, lists, quotes and tables.
    public var bodyFontDesign: Font.Design = .default
    /// Headings.
    public var headingFontDesign: Font.Design = .default
    /// Inline code and code blocks.
    public var codeFontDesign: Font.Design = .monospaced
    /// Body text color; nil uses the primary label color.
    public var textColor: Color?
    /// Heading color; nil uses the primary label color (H5 and H6 are secondary).
    public var headingColor: Color?
    /// Links and buttons (Copy, Source); nil uses the app's tint.
    public var accentColor: Color?
    /// A rule under H1 and H2, as on GitHub.
    public var headingRules = true
    /// Extra space between the lines of a paragraph.
    public var lineSpacing: CGFloat = 3
    /// Space between top-level blocks in `MarkdownDocumentView` and `StreamingMarkdownView`.
    public var blockSpacing: CGFloat = 14

    // MARK: Code

    /// Code block background.
    public var codeBackground: Color = .codeBackground
    /// The bar above a code block, with its language and Copy button.
    public var codeHeaderBackground: Color = .codeHeader
    /// Behind `inline code`.
    public var inlineCodeBackground: Color = .inlineCodeBackground
    /// Overrides for syntax highlighting colors; kinds not listed keep the Xcode-like defaults.
    public var syntaxColors: [TokenKind: Color] = [:]

    // MARK: Tables, rules and quotes

    /// Table header row.
    public var tableHeaderBackground: Color = .tableHeader
    /// Background of every other table row.
    public var tableStripe: Color = .tableStripe
    /// Thematic breaks, heading rules and borders.
    public var ruleColor: Color = .hairline
    /// The bar beside a plain block quote; nil uses the secondary label color.
    public var quoteBarColor: Color?
    /// Overrides for `> [!NOTE]`-style callout colors.
    public var calloutColors: [Callout: Color] = [:]
    /// Behind search matches and `==highlighted==` text.
    public var searchHighlight: Color = .searchHighlight

    /// The default theme. Same as `MarkdownTheme.default`.
    public init() {}

    /// The reader's own look.
    public static let `default` = MarkdownTheme()

    /// A bookish look: serif text and headings, roomier lines, no heading rules.
    public static let serif: MarkdownTheme = {
        var theme = MarkdownTheme()
        theme.bodyFontDesign = .serif
        theme.headingFontDesign = .serif
        theme.headingRules = false
        theme.lineSpacing = 5
        theme.blockSpacing = 16
        return theme
    }()

    func syntaxColor(for kind: TokenKind) -> Color? {
        syntaxColors[kind] ?? CodeTheme.color(for: kind)
    }

    func calloutColor(_ callout: Callout) -> Color {
        if let color = calloutColors[callout] { return color }
        switch callout {
        case .note: return .blue
        case .tip: return .green
        case .important: return .purple
        case .warning: return .orange
        case .caution: return .red
        }
    }
}

extension EnvironmentValues {
    /// The theme for Markdown views below. Set it with `markdownTheme(_:)`.
    @Entry public var markdownTheme = MarkdownTheme.default
}

extension View {
    /// Styles the Markdown inside this view.
    public func markdownTheme(_ theme: MarkdownTheme) -> some View {
        environment(\.markdownTheme, theme)
    }
}
