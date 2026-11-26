import MarkdownCore
import SwiftUI
import UIKit

struct TableBlockView: View {
    let table: MarkdownTable
    @Environment(\.renderContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let widths = columnWidths()
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, cell in
                        cellView(cell, column: column, width: widths[column], header: true)
                    }
                }
                .background(Color.tableHeader)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    Rectangle().fill(Color.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                            cellView(cell, column: column, width: widths[column], header: false)
                        }
                    }
                    .background(rowIndex % 2 == 1 ? Color.tableStripe : Color.clear)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(1)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func cellView(_ cell: [MarkdownInline], column: Int, width: CGFloat, header: Bool) -> some View {
        let style = InlineStyle(textStyle: .subheadline, weight: header ? .semibold : .regular)
        return Text(InlineRenderer.render(cell, style: style, searchTerm: context.searchTerm))
            .multilineTextAlignment(textAlignment(column))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: frameAlignment(column))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .trailing) {
                if column < table.header.count - 1 {
                    Rectangle().fill(Color.hairline.opacity(0.6)).frame(width: 1)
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

    /// Measures the widest single-line content per column, clamped to a readable range.
    private func columnWidths() -> [CGFloat] {
        let traits = UITraitCollection(preferredContentSizeCategory: typeSize.contentSizeCategory)
        let font = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        let bold = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        let count = table.header.count
        let maxWidth: CGFloat = count <= 2 ? 360 : (count == 3 ? 300 : 260)
        var widths = Array(repeating: CGFloat(44), count: count)
        func measure(_ cell: [MarkdownInline], font: UIFont) -> CGFloat {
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
