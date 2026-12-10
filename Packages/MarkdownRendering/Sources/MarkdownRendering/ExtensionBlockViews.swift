import MarkdownCore
import SwiftUI

/// MkDocs / Docusaurus admonitions: a tinted box with an icon and title, optionally collapsible.
struct AdmonitionView: View {
    let note: Admonition
    let depth: Int
    @Environment(\.markdownTheme) private var theme
    @Environment(\.renderContext) private var context
    @State private var expanded: Bool

    init(note: Admonition, depth: Int) {
        self.note = note
        self.depth = depth
        _expanded = State(initialValue: !note.collapsible || note.isOpen)
    }

    private var tint: Color { note.style.map(theme.calloutColor) ?? .gray }

    private var symbol: String {
        if let style = note.style { return style.symbolName }
        switch note.kind {
        case "quote", "cite": return "quote.opening"
        case "example": return "list.bullet.rectangle"
        default: return "text.bubble"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(tint.opacity(0.9)).frame(width: 4)
            VStack(alignment: .leading, spacing: 8) {
                if !note.title.isEmpty || note.collapsible {
                    if note.collapsible {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { expanded.toggle() }
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                title
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(expanded ? 90 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(expanded ? "Collapses the note" : "Expands the note")
                    } else {
                        title
                    }
                }
                if expanded {
                    BlockStack(blocks: note.blocks, depth: depth + 1, spacing: 8)
                }
            }
            .padding(.vertical, 6)
        }
        .padding(.trailing, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.08)))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: some View {
        Label {
            Text(InlineRenderer.render(note.title, style: InlineStyle(textStyle: .subheadline, weight: .semibold),
                                       theme: theme, searchTerm: context.searchTerm))
        } icon: {
            Image(systemName: symbol)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(tint)
    }
}

/// MkDocs `=== "Tab"` sections: a row of tab titles above the selected tab's content.
struct TabsView: View {
    let tabs: [MarkdownTab]
    let depth: Int
    @Environment(\.markdownTheme) private var theme
    @Environment(\.renderContext) private var context
    @State private var selected: Int

    init(tabs: [MarkdownTab], selected: Int, depth: Int) {
        self.tabs = tabs
        self.depth = depth
        _selected = State(initialValue: min(max(selected, 0), max(tabs.count - 1, 0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                            Button { selected = index } label: {
                                Text(InlineRenderer.render(tab.title, style: InlineStyle(textStyle: .subheadline,
                                                                                         weight: index == selected ? .semibold : .regular),
                                                           theme: theme))
                                    .foregroundStyle(index == selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(index == selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear)).frame(height: 2)
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(index == selected ? [.isSelected] : [])
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Rectangle().fill(theme.ruleColor).frame(height: 1)
            }
            if tabs.indices.contains(selected) {
                BlockStack(blocks: tabs[selected].blocks, depth: depth + 1, spacing: 10)
            }
        }
        .onChange(of: context.searchTerm) { _, term in
            // Show the tab that holds a search match when the current one has none.
            guard !term.isEmpty, tabs.indices.contains(selected), !Self.matches(tabs[selected], term),
                  let hit = tabs.firstIndex(where: { Self.matches($0, term) }) else { return }
            selected = hit
        }
    }

    private static func matches(_ tab: MarkdownTab, _ term: String) -> Bool {
        tab.blocks.contains { $0.plainText.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

extension Callout {
    var symbolName: String {
        switch self {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "exclamationmark.octagon"
        }
    }
}

/// Tapping an abbreviation shows what it stands for.
enum AbbreviationLink {
    static let scheme = "mdviewer-abbr"

    static func url(word: String, title: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "show"
        components.queryItems = [URLQueryItem(name: "word", value: word), URLQueryItem(name: "title", value: title)]
        return components.url
    }

    static func parse(_ url: URL) -> ShownAbbreviation? {
        guard url.scheme == scheme, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let word = items.first { $0.name == "word" }?.value ?? ""
        let title = items.first { $0.name == "title" }?.value ?? ""
        return ShownAbbreviation(word: word, title: title)
    }
}

struct ShownAbbreviation: Identifiable, Equatable {
    var id: String { word }
    let word: String
    let title: String
}

/// Catches abbreviation taps in a block and shows the expansion in a popover; other links go on
/// to the enclosing `openURL` handler.
struct AbbreviationPopovers: ViewModifier {
    @Environment(\.openURL) private var parentOpenURL
    @State private var shown: ShownAbbreviation?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if let abbreviation = AbbreviationLink.parse(url) {
                    shown = abbreviation
                } else {
                    parentOpenURL(url)
                }
                return .handled
            })
            .popover(item: $shown) { abbreviation in
                VStack(alignment: .leading, spacing: 4) {
                    Text(abbreviation.word).font(.headline)
                    Text(abbreviation.title.isEmpty ? "Abbreviation" : abbreviation.title)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(minWidth: 180, alignment: .leading)
                .presentationCompactAdaptation(.popover)
            }
    }
}
