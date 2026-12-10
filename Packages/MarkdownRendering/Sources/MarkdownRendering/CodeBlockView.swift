import MarkdownCore
import SwiftUI

/// Caches highlighted code so scrolling back over a block doesn't re-tokenize it.
@MainActor
final class HighlightCache {
    static let shared = HighlightCache()

    private struct Key: Hashable { let language: String?; let code: String; let colors: [TokenKind: Color] }
    private var storage: [Key: AttributedString] = [:]
    /// Characters of code held; the cache empties past `maxCharacters` so huge blocks can't pile up.
    private var characters = 0
    private let maxCharacters = 4_000_000

    func attributed(_ code: String, language: String?, theme: MarkdownTheme = .default) -> AttributedString {
        let key = Key(language: language, code: code, colors: theme.syntaxColors)
        if let cached = storage[key] { return cached }
        var result = AttributedString()
        for segment in SyntaxHighlighter.highlight(code, language: language) {
            var piece = AttributedString(segment.text)
            if let color = theme.syntaxColor(for: segment.kind) { piece.foregroundColor = color }
            result.append(piece)
        }
        if storage.count >= 2000 || characters + code.utf16.count > maxCharacters {
            storage.removeAll()
            characters = 0
        }
        storage[key] = result
        characters += code.utf16.count
        return result
    }
}

struct CodeBlockView: View {
    @Environment(\.markdownTheme) private var theme
    let language: String?
    let code: String
    @Environment(\.renderContext) private var context
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(theme.ruleColor.opacity(0.6)).frame(height: 1)
            if context.wrapCode {
                codeBody.padding(12)
            } else {
                ScrollView(.horizontal) {
                    codeBody
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(12)
                }
                .scrollIndicators(.automatic)
            }
        }
        .background(theme.codeBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.ruleColor.opacity(0.5)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var header: some View {
        HStack {
            Text(SyntaxHighlighter.displayName(for: language) ?? "Code")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                Clipboard.copy(code)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption)
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Copy code")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.codeHeaderBackground)
    }

    private var codeBody: some View {
        HStack(alignment: .top, spacing: 12) {
            if context.showLineNumbers {
                Text(lineNumbers)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.trailing)
                    .accessibilityHidden(true)
            }
            Text(highlighted)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(.footnote, design: theme.codeFontDesign))
        .lineSpacing(2)
    }

    private var highlighted: AttributedString {
        var text = HighlightCache.shared.attributed(code, language: language, theme: theme)
        if !context.searchTerm.isEmpty { InlineRenderer.highlight(context.searchTerm, in: &text, color: theme.searchHighlight) }
        return text
    }

    private var lineNumbers: String {
        let count = code.reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
        return (1...count).map(String.init).joined(separator: "\n")
    }
}
