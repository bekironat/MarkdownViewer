import Charts
import MarkdownCore
import SwiftUI

enum DiagramLayout {
    case flowchart(FlowchartLayout, name: String)
    case sequence(SequenceLayout)
    case pie(PieDiagram)
    case gantt(GanttDiagram)
    case timeline(TimelineDiagram)
    case journey(JourneyDiagram)
    case quadrant(QuadrantDiagram)
    case xyChart(XYChartDiagram)
    case sankey(SankeyDiagram)
    case unsupported(String)

    var size: CGSize? {
        switch self {
        case .flowchart(let l, _): l.size
        case .sequence(let l): l.size
        default: nil
        }
    }

    var kindName: String {
        switch self {
        case .flowchart(_, let name): name
        case .sequence: "Sequence diagram"
        case .pie: "Pie chart"
        case .gantt: "Gantt chart"
        case .timeline: "Timeline"
        case .journey: "User journey"
        case .quadrant: "Quadrant chart"
        case .xyChart: "XY chart"
        case .sankey: "Sankey diagram"
        case .unsupported(let kind): kind
        }
    }
}

@MainActor
final class DiagramCache {
    static let shared = DiagramCache()
    private var storage: [String: DiagramLayout] = [:]

    func layout(for source: String) -> DiagramLayout {
        if let cached = storage[source] { return cached }
        let layout: DiagramLayout
        switch MermaidParser.parse(source) {
        case .flowchart(let f):
            layout = .flowchart(FlowchartLayout.make(f), name: MermaidParser.kindName(of: source))
        case .sequence(let s): layout = .sequence(SequenceLayout.make(s))
        case .pie(let p): layout = .pie(p)
        case .gantt(let g): layout = .gantt(g)
        case .timeline(let t): layout = .timeline(t)
        case .journey(let j): layout = .journey(j)
        case .quadrant(let q): layout = .quadrant(q)
        case .xyChart(let x): layout = .xyChart(x)
        case .sankey(let k): layout = .sankey(k)
        case .block(let b): layout = .flowchart(FlowchartLayout.make(b), name: "Block diagram")
        case .unsupported(let kind): layout = .unsupported(kind)
        }
        if storage.count >= 200 { storage.removeAll() }   // bounded: documents can hold many diagrams
        storage[source] = layout
        return layout
    }
}

struct MermaidBlockView: View {
    @Environment(\.markdownTheme) private var theme
    let source: String
    @State private var showSource = false
    @State private var fullScreen = false

    var body: some View {
        let layout = DiagramCache.shared.layout(for: source)
        VStack(alignment: .leading, spacing: 0) {
            header(layout)
            Rectangle().fill(theme.ruleColor.opacity(0.6)).frame(height: 1)
            Group {
                if showSource {
                    ScrollView(.horizontal) {
                        Text(source)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize()
                            .padding(12)
                    }
                } else {
                    content(layout)
                }
            }
        }
        .background(theme.codeBackground.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.ruleColor.opacity(0.5)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        #if os(iOS)
        .fullScreenCover(isPresented: $fullScreen) {
            DiagramViewer(layout: layout, title: layout.kindName)
        }
        #else
        .sheet(isPresented: $fullScreen) {
            DiagramViewer(layout: layout, title: layout.kindName)
                .frame(minWidth: 700, idealWidth: 1000, minHeight: 500, idealHeight: 750)
        }
        #endif
    }

    private func header(_ layout: DiagramLayout) -> some View {
        HStack(spacing: 14) {
            Label(layout.kindName, systemImage: "point.3.connected.trianglepath.dotted")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button(showSource ? "Diagram" : "Source") { showSource.toggle() }
                .font(.caption)
            if layout.size != nil {
                Button {
                    fullScreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .font(.caption)
                .accessibilityLabel("Open diagram full screen")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.codeHeaderBackground)
    }

    @ViewBuilder
    private func content(_ layout: DiagramLayout) -> some View {
        switch layout {
        case .flowchart, .sequence:
            let size = layout.size ?? .zero
            FittedDiagram(layout: layout, size: size)
                .padding(10)
                .contentShape(Rectangle())
                .onTapGesture { fullScreen = true }
        case .pie(let pie):
            PieDiagramView(pie: pie).padding(12)
        case .gantt(let gantt):
            GanttDiagramView(gantt: gantt).padding(12)
        case .timeline(let timeline):
            TimelineDiagramView(timeline: timeline).padding(12)
        case .journey(let journey):
            JourneyDiagramView(journey: journey).padding(12)
        case .quadrant(let quadrant):
            QuadrantDiagramView(chart: quadrant).padding(12)
        case .xyChart(let chart):
            XYChartDiagramView(chart: chart).padding(12)
        case .sankey(let sankey):
            SankeyDiagramView(diagram: sankey).padding(12)
        case .unsupported(let kind):
            VStack(alignment: .leading, spacing: 8) {
                Label("“\(kind)” diagrams aren't drawn natively yet. Showing the source instead.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    Text(source)
                        .font(.system(.footnote, design: .monospaced))
                        .fixedSize()
                }
            }
            .padding(12)
        }
    }
}

/// Scales a diagram down to the available width (never up) and draws it crisply at that scale.
struct FittedDiagram: View {
    let layout: DiagramLayout
    let size: CGSize

    var body: some View {
        Color.clear
            .aspectRatio(size.width / max(size.height, 1), contentMode: .fit)
            .frame(maxWidth: size.width)
            .frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { geo in
                    let scale = min(1, geo.size.width / max(size.width, 1))
                    DiagramCanvas(layout: layout, scale: scale)
                        .frame(width: size.width * scale, height: size.height * scale)
                        .frame(maxWidth: .infinity)
                }
            }
    }
}

struct DiagramCanvas: View {
    let layout: DiagramLayout
    var scale: CGFloat = 1

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            switch layout {
            case .flowchart(let l, _): FlowchartRenderer.draw(l, in: &context)
            case .sequence(let l): SequenceRenderer.draw(l, in: &context)
            default: break
            }
        }
        .accessibilityLabel(layout.kindName)
    }
}

/// Full-screen viewer with pinch-to-zoom and panning.
struct DiagramViewer: View {
    let layout: DiagramLayout
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var didFit = false
    @State private var lastFit: CGFloat = 1

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let size = layout.size ?? .zero
                ScrollView([.horizontal, .vertical]) {
                    DiagramCanvas(layout: layout, scale: zoom)
                        .frame(width: size.width * zoom, height: size.height * zoom)
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { zoom = min(max(baseZoom * $0.magnification, 0.2), 5) }
                        .onEnded { _ in baseZoom = zoom }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.snappy) {
                        let fit = fitScale(size, in: geo.size)
                        zoom = abs(zoom - fit) < 0.01 ? max(fit * 2, 1.5) : fit
                        baseZoom = zoom
                    }
                }
                // The cover can report a zero size on first appearance (seen on iPad);
                // fit only once a real size arrives, and refit on rotation until the user zooms.
                .onChange(of: geo.size, initial: true) { _, container in
                    guard container.width > 1, container.height > 1 else { return }
                    if didFit && zoom != lastFit { return }   // user has zoomed; keep their choice
                    didFit = true
                    lastFit = fitScale(size, in: container)
                    zoom = lastFit
                    baseZoom = lastFit
                }
            }
            .background(Color.pageBackground)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: Self.zoomPlacement) {
                    Button { setZoom(zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                    Text("\(Int(zoom * 100))%").monospacedDigit().font(.footnote)
                        .lineLimit(1).fixedSize()
                        .frame(minWidth: 44)
                    Button { setZoom(zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                }
            }
        }
    }

    #if os(iOS)
    private static let zoomPlacement = ToolbarItemPlacement.bottomBar
    #else
    private static let zoomPlacement = ToolbarItemPlacement.automatic
    #endif

    private func setZoom(_ value: CGFloat) {
        withAnimation(.snappy) {
            zoom = min(max(value, 0.2), 5)
            baseZoom = zoom
        }
    }

    private func fitScale(_ content: CGSize, in container: CGSize) -> CGFloat {
        guard content.width > 0, content.height > 0, container.width > 0, container.height > 0 else { return 1 }
        return max(min(container.width / content.width, container.height / content.height, 2) * 0.95, 0.2)
    }
}

struct PieDiagramView: View {
    let pie: PieDiagram

    var body: some View {
        let total = pie.slices.map(\.value).reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            if let title = pie.title {
                Text(title).font(.headline)
            }
            Chart(Array(pie.slices.enumerated()), id: \.offset) { _, slice in
                SectorMark(angle: .value("Value", slice.value), angularInset: 1.5)
                    .cornerRadius(3)
                    .foregroundStyle(by: .value("Label", legendLabel(slice)))
                    .annotation(position: .overlay) {
                        if total > 0, slice.value / total >= 0.06 {
                            Text("\(Int((slice.value / total * 100).rounded()))%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                    }
            }
            .chartLegend(position: .trailing, alignment: .center)
            .frame(height: 220)
        }
    }

    private func legendLabel(_ slice: PieSlice) -> String {
        guard pie.showData else { return slice.label }
        let value = slice.value.rounded() == slice.value ? String(Int(slice.value)) : String(slice.value)
        return "\(slice.label) [\(value)]"
    }
}
