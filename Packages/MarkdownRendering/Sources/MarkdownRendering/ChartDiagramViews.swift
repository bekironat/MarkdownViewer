import Charts
import MarkdownCore
import SwiftUI

/// A `quadrantChart`: four tinted quadrants with their titles, axis labels and the points.
struct QuadrantDiagramView: View {
    @Environment(\.markdownTheme) private var theme
    let chart: QuadrantDiagram

    private static let tints: [Color] = [.blue, .purple, .orange, .teal]   // top right, top left, bottom left, bottom right

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = chart.title { Text(title).font(.headline) }
            Canvas { context, size in draw(in: &context, size: size) }
                .aspectRatio(1.3, contentMode: .fit)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(accessibilitySummary)
        }
    }

    private var accessibilitySummary: String {
        let points = chart.points.map { "\($0.label) at \(Int($0.x * 100))%, \(Int($0.y * 100))%" }
        return (["Quadrant chart"] + chart.quadrants.filter { !$0.isEmpty } + points).joined(separator: ". ")
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let hasYLabels = !chart.yAxis.low.isEmpty || !chart.yAxis.high.isEmpty
        let hasXLabels = !chart.xAxis.low.isEmpty || !chart.xAxis.high.isEmpty
        let plot = CGRect(x: hasYLabels ? 26 : 4, y: 4, width: size.width - (hasYLabels ? 30 : 8),
                          height: size.height - (hasXLabels ? 30 : 8))
        let halfW = plot.width / 2, halfH = plot.height / 2
        let quadrants = [
            CGRect(x: plot.midX, y: plot.minY, width: halfW, height: halfH),
            CGRect(x: plot.minX, y: plot.minY, width: halfW, height: halfH),
            CGRect(x: plot.minX, y: plot.midY, width: halfW, height: halfH),
            CGRect(x: plot.midX, y: plot.midY, width: halfW, height: halfH),
        ]
        for (i, rect) in quadrants.enumerated() {
            context.fill(Path(rect), with: .color(Self.tints[i].opacity(0.13)))
            let title = chart.quadrants[i]
            if !title.isEmpty {
                context.draw(Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Self.tints[i]),
                             at: CGPoint(x: rect.midX, y: rect.minY + 16), anchor: .center)
            }
        }
        var lines = Path()
        lines.move(to: CGPoint(x: plot.midX, y: plot.minY)); lines.addLine(to: CGPoint(x: plot.midX, y: plot.maxY))
        lines.move(to: CGPoint(x: plot.minX, y: plot.midY)); lines.addLine(to: CGPoint(x: plot.maxX, y: plot.midY))
        context.stroke(lines, with: .color(theme.ruleColor), lineWidth: 1)
        context.stroke(Path(plot), with: .color(theme.ruleColor), lineWidth: 1)

        // Axis labels: one centered under (or beside) each half, or one centered on the axis.
        func axisText(_ s: String) -> Text { Text(s).font(.caption).foregroundStyle(.secondary) }
        let xY = plot.maxY + 15
        if chart.xAxis.high.isEmpty {
            context.draw(axisText(chart.xAxis.low), at: CGPoint(x: plot.midX, y: xY), anchor: .center)
        } else {
            context.draw(axisText(chart.xAxis.low), at: CGPoint(x: plot.minX + halfW / 2, y: xY), anchor: .center)
            context.draw(axisText(chart.xAxis.high), at: CGPoint(x: plot.midX + halfW / 2, y: xY), anchor: .center)
        }
        var rotated = context
        rotated.translateBy(x: 11, y: 0)
        rotated.rotate(by: .degrees(-90))
        // After rotating, x runs up the page (negative y) and y runs right.
        if chart.yAxis.high.isEmpty {
            rotated.draw(axisText(chart.yAxis.low), at: CGPoint(x: -plot.midY, y: 0), anchor: .center)
        } else {
            rotated.draw(axisText(chart.yAxis.low), at: CGPoint(x: -(plot.midY + halfH / 2), y: 0), anchor: .center)
            rotated.draw(axisText(chart.yAxis.high), at: CGPoint(x: -(plot.minY + halfH / 2), y: 0), anchor: .center)
        }

        for point in chart.points {
            let p = CGPoint(x: plot.minX + point.x * plot.width, y: plot.maxY - point.y * plot.height)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(theme.accentColor ?? .accentColor))
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.white), lineWidth: 1.5)
            let below = p.y < plot.maxY - 22
            context.draw(Text(point.label).font(.caption2), at: CGPoint(x: p.x, y: below ? p.y + 14 : p.y - 14), anchor: .center)
        }
    }
}

/// An `xychart-beta` drawn with Swift Charts: bars side by side and lines with points.
struct XYChartDiagramView: View {
    let chart: XYChartDiagram

    private struct Mark: Identifiable {
        let id: Int
        let series: String
        let kind: XYSeriesKind
        let category: String
        let value: Double
    }

    private var marks: [Mark] {
        var out: [Mark] = []
        var bars = 0, lines = 0
        for series in chart.series {
            let name: String
            if series.kind == .bar { bars += 1; name = series.title ?? "Bar \(bars)" } else { lines += 1; name = series.title ?? "Line \(lines)" }
            for (i, value) in series.values.enumerated() where i < chart.categories.count {
                out.append(Mark(id: out.count, series: name, kind: series.kind, category: chart.categories[i], value: value))
            }
        }
        return out
    }

    var body: some View {
        let marks = marks
        let seriesCount = Set(marks.map(\.series)).count
        let barSeries = Set(marks.filter { $0.kind == .bar }.map(\.series)).count
        VStack(alignment: .leading, spacing: 10) {
            if let title = chart.title { Text(title).font(.headline) }
            Chart(marks) { mark in
                if mark.kind == .bar {
                    // Bars start at the bottom of the value axis, which isn't always zero.
                    let base = chart.yRange?.lowerBound ?? min(0, mark.value)
                    if chart.horizontal {
                        BarMark(xStart: .value("Base", base), xEnd: .value("Value", mark.value), y: .value("Category", mark.category))
                            .foregroundStyle(by: .value("Series", mark.series))
                            .position(by: .value("Series", barSeries > 1 ? mark.series : ""))
                    } else {
                        BarMark(x: .value("Category", mark.category), yStart: .value("Base", base), yEnd: .value("Value", mark.value))
                            .foregroundStyle(by: .value("Series", mark.series))
                            .position(by: .value("Series", barSeries > 1 ? mark.series : ""))
                    }
                } else if chart.horizontal {
                    LineMark(x: .value("Value", mark.value), y: .value("Category", mark.category))
                        .foregroundStyle(by: .value("Series", mark.series))
                    PointMark(x: .value("Value", mark.value), y: .value("Category", mark.category))
                        .foregroundStyle(by: .value("Series", mark.series))
                } else {
                    LineMark(x: .value("Category", mark.category), y: .value("Value", mark.value))
                        .foregroundStyle(by: .value("Series", mark.series))
                    PointMark(x: .value("Category", mark.category), y: .value("Value", mark.value))
                        .foregroundStyle(by: .value("Series", mark.series))
                }
            }
            .modifier(ValueDomain(range: chart.yRange, horizontal: chart.horizontal))
            .chartXAxisLabel(chart.horizontal ? (chart.yTitle ?? "") : (chart.xTitle ?? ""))
            .chartYAxisLabel(chart.horizontal ? (chart.xTitle ?? "") : (chart.yTitle ?? ""))
            .chartLegend(seriesCount > 1 ? .visible : .hidden)
            .frame(height: chart.horizontal ? max(200, CGFloat(chart.categories.count) * 28) : 260)
        }
    }

    /// Applies the source's value range, when it sets one, to whichever axis holds values.
    private struct ValueDomain: ViewModifier {
        let range: ClosedRange<Double>?
        let horizontal: Bool

        func body(content: Content) -> some View {
            if let range, horizontal {
                content.chartXScale(domain: range)
            } else if let range {
                content.chartYScale(domain: range)
            } else {
                content
            }
        }
    }
}

/// A `sankey-beta` diagram: nodes in columns joined by bands as thick as the flow.
struct SankeyDiagramView: View {
    let diagram: SankeyDiagram

    var body: some View {
        let names = Set(diagram.links.flatMap { [$0.source, $0.target] })
        Canvas { context, size in
            // Room for the last column's labels, which sit to the left of their nodes like the others' sit right.
            let layout = SankeyLayout.make(diagram, size: CGSize(width: size.width, height: size.height - 4))
            for link in layout.links {
                let a = layout.nodes[link.source].frame, b = layout.nodes[link.target].frame
                let x0 = a.maxX, x1 = b.minX, mid = (x0 + x1) / 2
                var band = Path()
                band.move(to: CGPoint(x: x0, y: link.sourceY))
                band.addCurve(to: CGPoint(x: x1, y: link.targetY), control1: CGPoint(x: mid, y: link.sourceY),
                              control2: CGPoint(x: mid, y: link.targetY))
                band.addLine(to: CGPoint(x: x1, y: link.targetY + link.thickness))
                band.addCurve(to: CGPoint(x: x0, y: link.sourceY + link.thickness),
                              control1: CGPoint(x: mid, y: link.targetY + link.thickness),
                              control2: CGPoint(x: mid, y: link.sourceY + link.thickness))
                band.closeSubpath()
                context.fill(band, with: .color(TimelineDiagramView.color(link.source).opacity(0.3)))
            }
            for (i, node) in layout.nodes.enumerated() {
                context.fill(Path(roundedRect: node.frame, cornerRadius: 2), with: .color(TimelineDiagramView.color(i)))
                let last = node.column == layout.columns - 1 && layout.columns > 1
                let text = Text(node.name).font(.caption).foregroundStyle(.primary)
                context.draw(text, at: CGPoint(x: last ? node.frame.minX - 6 : node.frame.maxX + 6, y: node.frame.midY),
                             anchor: last ? .trailing : .leading)
            }
        }
        .frame(height: min(max(CGFloat(names.count) * 26, 220), 520))
        .accessibilityElement()
        .accessibilityLabel(diagram.links.prefix(30).map { "\($0.source) to \($0.target): \($0.value.formatted())" }
            .joined(separator: ". "))
    }
}
