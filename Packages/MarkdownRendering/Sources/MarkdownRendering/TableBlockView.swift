import MarkdownCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

struct TableBlockView: View {
    @Environment(\.markdownTheme) private var theme
    let table: MarkdownTable
    @Environment(\.renderContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var availableWidth: CGFloat = 0

    private static let cellPadding: CGFloat = 20   // 10 pt each side
    private static let minColumnWidth: CGFloat = 90

    var body: some View {
        let widths = fitted(columnWidths(), into: availableWidth)
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, cell in
                        cellView(cell, column: column, width: widths[column], header: true)
                    }
                }
                .background(theme.tableHeaderBackground)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    Rectangle().fill(theme.ruleColor).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                            cellView(cell, column: column, width: widths[column], header: false)
                        }
                    }
                    .background(rowIndex % 2 == 1 ? theme.tableStripe : Color.clear)
                }
            }
            // Take the ideal height so `maxHeight: .infinity` cells stretch to their row, not beyond it.
            .fixedSize(horizontal: false, vertical: true)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.ruleColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(1)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { availableWidth = $0 }
    }

    /// Shrinks the widest columns so the table fits `available` (e.g. when the outline column
    /// narrows the reader), never below a readable minimum; text then wraps inside cells.
    private func fitted(_ widths: [CGFloat], into available: CGFloat) -> [CGFloat] {
        guard available > 0, !widths.isEmpty else { return widths }
        let budget = available - 2 - Self.cellPadding * CGFloat(widths.count)
        var result = widths
        var excess = result.reduce(0, +) - budget
        guard excess > 0 else { return result }
        // Repeatedly trim the shrinkable columns evenly until it fits or nothing can shrink.
        while excess > 0.5 {
            let shrinkable = result.indices.filter { result[$0] > Self.minColumnWidth }
            guard !shrinkable.isEmpty else { break }
            let share = excess / CGFloat(shrinkable.count)
            for i in shrinkable {
                let cut = min(share, result[i] - Self.minColumnWidth)
                result[i] -= cut
                excess -= cut
            }
        }
        return result
    }

    private func cellView(_ cell: [MarkdownInline], column: Int, width: CGFloat, header: Bool) -> some View {
        let style = InlineStyle(textStyle: .subheadline, weight: header ? .semibold : .regular)
        return Text(InlineRenderer.render(cell, style: style, theme: theme, searchTerm: context.searchTerm))
            .multilineTextAlignment(textAlignment(column))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: frameAlignment(column))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .trailing) {
                if column < table.header.count - 1 {
                    Rectangle().fill(theme.ruleColor.opacity(0.6)).frame(width: 1)
                }
            }
    }

    private func alignment(_ column: Int) -> TableAlignment {
        column < table.alignments.count ? table.alignments[column] : .none
    }

    private func frameAlignment(_ column: Int) -> Alignment {
        switch alignment(column) {
        case .center: .center
        case .right: .trailing
        default: .leading
        }
    }

    private func textAlignment(_ column: Int) -> TextAlignment {
        switch alignment(column) {
        case .center: .center
        case .right: .trailing
        default: .leading
        }
    }

    private static func subheadlineFont(_ size: DynamicTypeSize) -> PlatformFont {
        #if canImport(UIKit)
        let traits = UITraitCollection(preferredContentSizeCategory: size.contentSizeCategory)
        return UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        #else
        // macOS text styles have fixed sizes; scale them the way the reader's text size setting does.
        let base = NSFont.preferredFont(forTextStyle: .subheadline)
        return NSFont.systemFont(ofSize: base.pointSize * size.macScale)
        #endif
    }

    /// Measures the widest single-line content per column, clamped to a readable range.
    private func columnWidths() -> [CGFloat] {
        let font = Self.subheadlineFont(typeSize)
        let bold = PlatformFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        let count = table.header.count
        let maxWidth: CGFloat = count <= 2 ? 360 : (count == 3 ? 300 : 260)
        var widths = Array(repeating: CGFloat(44), count: count)
        func measure(_ cell: [MarkdownInline], font: PlatformFont) -> CGFloat {
            let text = cell.plainText as NSString
            return ceil(text.size(withAttributes: [.font: font]).width) + 4
        }
        for (c, cell) in table.header.enumerated() { widths[c] = max(widths[c], measure(cell, font: bold)) }
        for row in table.rows {
            for (c, cell) in row.enumerated() where c < count { widths[c] = max(widths[c], measure(cell, font: font)) }
        }
        return widths.map { min($0, maxWidth) }
    }
}

extension DynamicTypeSize {
    #if canImport(UIKit)
    /// The UIKit size category for this Dynamic Type size.
    public var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
    #endif

    /// Relative text scale for a Dynamic Type size, with `.large` as 1.
    public var macScale: CGFloat {
        switch self {
        case .xSmall: 0.82
        case .small: 0.88
        case .medium: 0.94
        case .large: 1
        case .xLarge: 1.12
        case .xxLarge: 1.24
        case .xxxLarge: 1.36
        case .accessibility1: 1.6
        case .accessibility2: 1.9
        case .accessibility3: 2.2
        case .accessibility4: 2.6
        case .accessibility5: 3
        @unknown default: 1
        }
    }
}
