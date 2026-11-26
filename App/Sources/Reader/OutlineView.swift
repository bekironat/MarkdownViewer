import MarkdownCore
import SwiftUI

/// Table of contents shown in the reader's inspector (side column on iPad, sheet on iPhone).
/// Deliberately has no NavigationStack of its own: a nested stack inside `.inspector`
/// interferes with the reader's navigation path.
struct OutlineView: View {
    let items: [OutlineItem]
    let position: ScrollPositionTracker
    let onSelect: (OutlineItem) -> Void
    var onClose: (() -> Void)?

    @Environment(AppSettings.self) private var settings
    @State private var query = ""

    var body: some View {
        // Computed once per render: the list can hold hundreds of headings.
        let minLevel = items.map(\.level).min() ?? 1
        let visible = visibleItems(minLevel: minLevel)
        let top = position.topBlock ?? 0
        let highlighted = visible.last(where: { $0.blockIndex <= top })?.id
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                List(visible) { item in
                    let depth = item.level - minLevel
                    Button { onSelect(item) } label: {
                        Text(item.title)
                            .font(font(forDepth: depth))
                            .foregroundStyle(item.id == highlighted ? Color.accentColor : (depth > 1 ? .secondary : .primary))
                            .lineLimit(3)
                            .padding(.leading, CGFloat(max(0, depth)) * 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(item.id == highlighted ? Color.accentColor.opacity(0.12) : Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if visible.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
                .onAppear {
                    if let highlighted { proxy.scrollTo(highlighted, anchor: .center) }
                }
                // Keep the current section in view as the reader scrolls (the iPad column stays open).
                .onChange(of: highlighted) { _, new in
                    guard let new, query.isEmpty else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Contents").font(.headline)
                Spacer()
                depthMenu
                if let onClose {
                    Button("Done", action: onClose).fontWeight(.semibold)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter headings", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear filter")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private var depthMenu: some View {
        @Bindable var settings = settings
        return Menu {
            Picker("Depth", selection: $settings.outlineDepth) {
                Text("Level 1–2").tag(2)
                Text("Level 1–3").tag(3)
                Text("Level 1–4").tag(4)
                Text("All Levels").tag(6)
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .imageScale(.large)
        }
        .accessibilityLabel("Heading depth")
    }

    private func visibleItems(minLevel: Int) -> [OutlineItem] {
        if !query.isEmpty {
            let folded = SearchText.fold(query)
            return items.filter { SearchText.fold($0.title).contains(folded) }
        }
        return items.filter { $0.level - minLevel + 1 <= settings.outlineDepth }
    }

    private func font(forDepth depth: Int) -> Font {
        switch depth {
        case 0: .body.weight(.semibold)
        case 1: .callout.weight(.medium)
        default: .subheadline
        }
    }
}
