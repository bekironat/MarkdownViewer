import MarkdownCore
@testable import MarkdownRendering
import SwiftUI
import Testing

@Suite("Theme")
@MainActor
struct ThemeTests {
    @Test func defaultThemeKeepsTheBuiltInColors() {
        let theme = MarkdownTheme.default
        #expect(theme == MarkdownTheme())
        #expect(theme.codeBackground == .codeBackground)
        #expect(theme.ruleColor == .hairline)
        #expect(theme.syntaxColor(for: .keyword) == CodeTheme.color(for: .keyword))
        #expect(theme.calloutColor(.warning) == .orange)
        #expect(MarkdownTheme.serif != .default)
    }

    @Test func overridesApplyOnlyToWhatTheyName() {
        var theme = MarkdownTheme()
        theme.syntaxColors[.keyword] = .pink
        theme.calloutColors[.note] = .teal
        #expect(theme.syntaxColor(for: .keyword) == .pink)
        #expect(theme.syntaxColor(for: .string) == CodeTheme.color(for: .string))
        #expect(theme.calloutColor(.note) == .teal)
        #expect(theme.calloutColor(.tip) == .green)
    }

    @Test func inlineTextUsesThemeColors() {
        var theme = MarkdownTheme()
        theme.inlineCodeBackground = .mint
        theme.searchHighlight = .cyan
        let text = InlineRenderer.render([.text("find "), .code("me")], theme: theme, searchTerm: "find")
        let backgrounds = text.runs.compactMap { $0.backgroundColor }
        #expect(backgrounds.contains(.mint))
        #expect(backgrounds.contains(.cyan))
    }

    @Test func highlightCacheKeysOnSyntaxColors() {
        var theme = MarkdownTheme()
        let plain = HighlightCache.shared.attributed("let x = 1", language: "swift", theme: theme)
        theme.syntaxColors[.keyword] = .pink
        let pink = HighlightCache.shared.attributed("let x = 1", language: "swift", theme: theme)
        #expect(plain.runs.first?.foregroundColor == CodeTheme.color(for: .keyword))
        #expect(pink.runs.first?.foregroundColor == .pink)
    }

    @Test func themedDocumentRenders() {
        let document = MarkdownParser.parse("# Title\n\n> [!NOTE]\n> Hi `code`\n\n```swift\nlet a = 1\n```\n\n| a |\n|---|\n| 1 |\n")
        for theme in [MarkdownTheme.default, .serif] {
            let view = VStack { ForEach(Array(document.blocks.enumerated()), id: \.offset) { BlockView(block: $0.element) } }
                .markdownTheme(theme)
                .frame(width: 400)
            #expect(ImageRenderer(content: view).cgImage != nil)
        }
    }
}
