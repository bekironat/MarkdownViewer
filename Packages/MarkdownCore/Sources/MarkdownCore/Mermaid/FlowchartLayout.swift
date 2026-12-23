import CoreGraphics
import Foundation

/// Wrapped text placed in a laid-out diagram.
public struct DiagramLabel: Sendable, Equatable {
    public var lines: [String]
    public var center: CGPoint
    public var size: CGSize
}

/// A cubic Bézier piece of an edge path.
public struct BezierSegment: Sendable, Equatable {
    public var control1: CGPoint
    public var control2: CGPoint
    public var end: CGPoint
}

/// A flowchart node with its final frame.
public struct LaidOutNode: Sendable {
    public var id: String
    public var shape: NodeShape
    public var frame: CGRect
    public var label: DiagramLabel
}

/// A flowchart edge as a path of Bézier segments.
public struct LaidOutEdge: Sendable {
    public var start: CGPoint
    public var segments: [BezierSegment]
    public var stroke: EdgeStroke
    public var startHead: ArrowHead
    public var endHead: ArrowHead
    public var label: DiagramLabel?

    /// Point just before the end, for orienting the end arrowhead.
    public var endTangentFrom: CGPoint { segments.last.map { $0.control2 } ?? start }
    public var end: CGPoint { segments.last?.end ?? start }
    public var startTangentTo: CGPoint { segments.first?.control1 ?? start }
}

/// A subgraph's box in a laid-out flowchart.
public struct LaidOutCluster: Sendable {
    public var frame: CGRect
    public var title: DiagramLabel
    public var depth: Int
}

/// Sugiyama-style layered layout: cycle breaking, longest-path ranking (doubled so every
/// edge gets a label slot), barycentric crossing reduction, and isotonic-regression
/// coordinate assignment that straightens edges without overlapping nodes.
public struct FlowchartLayout: Sendable {
    public var size: CGSize
    public var nodes: [LaidOutNode]
    public var edges: [LaidOutEdge]
    public var clusters: [LaidOutCluster]

    static let margin: CGFloat = 16
    static let nodeSeparation: CGFloat = 36
    static let layerGap: CGFloat = 22

    /// Lays out `diagram`, measuring labels with `measurer`.
    public static func make(_ diagram: FlowchartDiagram, measurer: TextMeasurer = TextMeasurer()) -> FlowchartLayout {
        var engine = Engine(diagram: diagram, measurer: measurer)
        return engine.run()
    }
}

private struct Engine {
    let diagram: FlowchartDiagram
    let measurer: TextMeasurer
    let horizontal: Bool

    // Per virtual node (real nodes first, then dummies).
    var crossSize: [CGFloat] = []   // extent across the layer axis (x in layout space)
    var rankSize: [CGFloat] = []    // extent along the rank axis (y in layout space)
    var isDummy: [Bool] = []
    var cluster: [String?] = []
    var rank: [Int] = []
    var preds: [[Int]] = []
    var succs: [[Int]] = []

    var realSizes: [CGSize] = []
    var nodeLabels: [[String]] = []
    var nodeIndex: [String: Int] = [:]

    init(diagram: FlowchartDiagram, measurer: TextMeasurer) {
        self.diagram = diagram
        self.measurer = measurer
        horizontal = diagram.direction == .leftToRight || diagram.direction == .rightToLeft
    }

    mutating func addVirtual(cross: CGFloat, along: CGFloat, dummy: Bool, rank r: Int, cluster c: String?) -> Int {
        crossSize.append(cross)
        rankSize.append(along)
        isDummy.append(dummy)
        rank.append(r)
        cluster.append(c)
        preds.append([])
        succs.append([])
        return crossSize.count - 1
    }

    func nodeSize(_ node: FlowNode, text: CGSize) -> CGSize {
        let tw = text.width, th = max(text.height, measurer.lineHeight)
        switch node.shape {
        case .startState: return CGSize(width: 18, height: 18)
        case .endState: return CGSize(width: 22, height: 22)
        case .forkBar: return horizontal ? CGSize(width: 8, height: 70) : CGSize(width: 70, height: 8)
        case .circle:
            let d = max(tw, th) + 26
            return CGSize(width: d, height: d)
        case .doubleCircle:
            let d = max(tw, th) + 36
            return CGSize(width: d, height: d)
        case .diamond:
            return CGSize(width: tw + th * 2 + 34, height: th * 2 + 40)
        case .hexagon: return CGSize(width: tw + 44, height: th + 22)
        case .stadium: return CGSize(width: tw + 24 + th, height: th + 22)
        case .cylinder: return CGSize(width: tw + 30, height: th + 38)
        case .parallelogram, .parallelogramAlt, .trapezoid, .trapezoidAlt: return CGSize(width: tw + 52, height: th + 22)
        case .asymmetric: return CGSize(width: tw + 44, height: th + 22)
        case .rectangle, .rounded, .subroutine:
            return CGSize(width: max(tw + 32, 56), height: th + 22)
        }
    }

    mutating func run() -> FlowchartLayout {
        let nodes = diagram.nodes
        guard !nodes.isEmpty else {
            return FlowchartLayout(size: CGSize(width: 120, height: 40), nodes: [], edges: [], clusters: [])
        }
        let n = nodes.count
        var innermostCluster: [String: String] = [:]
        for g in diagram.subgraphs { for id in g.nodeIDs { innermostCluster[id] = g.id } }

        for (i, node) in nodes.enumerated() {
            nodeIndex[node.id] = i
            let lines = node.label.isEmpty ? [""] : measurer.wrap(node.label)
            nodeLabels.append(lines)
            let size = nodeSize(node, text: measurer.size(of: lines))
            realSizes.append(size)
            _ = addVirtual(cross: horizontal ? size.height : size.width,
                           along: horizontal ? size.width : size.height,
                           dummy: false, rank: 0, cluster: innermostCluster[node.id])
        }

        // Edges by index; self loops handled separately.
        struct E { var u: Int; var v: Int; var index: Int }
        var graphEdges: [E] = []
        var selfLoops: [Int] = []
        for (k, e) in diagram.edges.enumerated() {
            guard let u = nodeIndex[e.from], let v = nodeIndex[e.to] else { continue }
            if u == v { selfLoops.append(k) } else { graphEdges.append(E(u: u, v: v, index: k)) }
        }

        // 1. Break cycles with a DFS; back edges are reversed.
        var adjacency = Array(repeating: [Int](), count: n)  // indexes into graphEdges
        for (k, e) in graphEdges.enumerated() { adjacency[e.u].append(k) }
        var reversed = Array(repeating: false, count: graphEdges.count)
        var color = Array(repeating: 0, count: n)
        for root in 0..<n where color[root] == 0 {
            var stack: [(node: Int, next: Int)] = [(root, 0)]
            color[root] = 1
            while var top = stack.popLast() {
                if top.next < adjacency[top.node].count {
                    let k = adjacency[top.node][top.next]
                    top.next += 1
                    stack.append(top)
                    let v = graphEdges[k].v
                    if color[v] == 1 { reversed[k] = true }
                    else if color[v] == 0 { color[v] = 1; stack.append((v, 0)) }
                } else {
                    color[top.node] = 2
                }
            }
        }
        let dag: [(a: Int, b: Int)] = graphEdges.enumerated().map { k, e in reversed[k] ? (e.v, e.u) : (e.u, e.v) }

        // 2. Longest-path ranking, then pull sources down next to their children.
        var indegree = Array(repeating: 0, count: n)
        var out = Array(repeating: [Int](), count: n)
        var inc = Array(repeating: [Int](), count: n)
        for (a, b) in dag { indegree[b] += 1; out[a].append(b); inc[b].append(a) }
        var queue = (0..<n).filter { indegree[$0] == 0 }
        var topo: [Int] = []
        var head = 0
        var deg = indegree
        while head < queue.count {
            let u = queue[head]; head += 1
            topo.append(u)
            for v in out[u] {
                rank[v] = max(rank[v], rank[u] + 1)
                deg[v] -= 1
                if deg[v] == 0 { queue.append(v) }
            }
        }
        for u in topo.reversed() where inc[u].isEmpty && !out[u].isEmpty {
            rank[u] = max(0, (out[u].map { rank[$0] }.min() ?? 1) - 1)
        }
        for i in 0..<n { rank[i] *= 2 }

        // 3. Chains of dummy nodes; every edge spans >= 2 so it has a label slot.
        var chains: [[Int]] = []  // per graphEdge, virtual nodes in DAG direction
        var labelHost: [Int: Int] = [:]  // graphEdge index -> dummy hosting its label
        var edgeLabels: [Int: [String]] = [:]
        // Many edges that each cross many layers would need millions of dummies. Past the budget an
        // edge gets one, halfway, to carry its label.
        var dummyBudget = 20_000
        for (k, (a, b)) in dag.enumerated() {
            let original = diagram.edges[graphEdges[k].index]
            var chain = [a]
            let span = rank[b] - rank[a]
            let mid = rank[a] + span / 2
            let sharedCluster = cluster[a] == cluster[b] ? cluster[a] : nil
            var lines: [String]?
            if let text = original.label, !text.isEmpty {
                lines = measurer.wrap(text, maxWidth: 160)
                edgeLabels[k] = lines
            }
            dummyBudget -= span
            for r in dummyBudget > 0 ? rank[a] + 1..<rank[b] : mid..<mid + 1 {
                var cross: CGFloat = 0, along: CGFloat = 0
                if r == mid, let lines {
                    let s = measurer.size(of: lines)
                    cross = (horizontal ? s.height : s.width) + 10
                    along = (horizontal ? s.width : s.height) + 6
                }
                let d = addVirtual(cross: cross, along: along, dummy: true, rank: r, cluster: sharedCluster)
                if r == mid, lines != nil { labelHost[k] = d }
                chain.append(d)
            }
            chain.append(b)
            for (x, y) in zip(chain, chain.dropFirst()) {
                succs[x].append(y)
                preds[y].append(x)
            }
            chains.append(chain)
        }

        // 4. Layers and crossing reduction.
        let maxRank = rank.max() ?? 0
        var layers = Array(repeating: [Int](), count: maxRank + 1)
        var seed = Array(repeating: 0.0, count: rank.count)
        for i in 0..<n { seed[i] = Double(i) }
        for chain in chains {
            for (j, d) in chain.enumerated() where isDummy[d] {
                seed[d] = seed[chain[0]] + Double(j) * 0.001
            }
        }
        for v in rank.indices { layers[rank[v]].append(v) }
        for r in layers.indices { layers[r].sort { seed[$0] < seed[$1] } }
        layers = reduceCrossings(layers)
        layers = groupClusters(layers)

        // 5. Coordinates.
        var x = assignCrossCoordinates(layers)
        var layerY = Array(repeating: CGFloat(0), count: layers.count)
        var cursor = FlowchartLayout.margin
        for (r, layer) in layers.enumerated() {
            let extent = layer.map { rankSize[$0] }.max() ?? 0
            if r > 0 { cursor += FlowchartLayout.layerGap }
            layerY[r] = cursor + extent / 2
            cursor += extent
        }
        let totalAlong = cursor + FlowchartLayout.margin
        let minX = (0..<x.count).map { x[$0] - crossSize[$0] / 2 }.min() ?? 0
        for i in x.indices { x[i] += FlowchartLayout.margin - minX }
        let totalCross = (0..<x.count).map { x[$0] + crossSize[$0] / 2 }.max() ?? 0

        func layoutPoint(_ v: Int) -> CGPoint { CGPoint(x: x[v], y: layerY[rank[v]]) }
        func toReal(_ p: CGPoint) -> CGPoint {
            switch diagram.direction {
            case .topToBottom: return p
            case .bottomToTop: return CGPoint(x: p.x, y: totalAlong - p.y)
            case .leftToRight: return CGPoint(x: p.y, y: p.x)
            case .rightToLeft: return CGPoint(x: totalAlong - p.y, y: p.x)
            }
        }

        // Nodes in real space.
        var laidNodes: [LaidOutNode] = []
        for (i, node) in nodes.enumerated() {
            let c = toReal(layoutPoint(i))
            let s = realSizes[i]
            let frame = CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height)
            let textSize = measurer.size(of: nodeLabels[i])
            laidNodes.append(LaidOutNode(id: node.id, shape: node.shape, frame: frame,
                                         label: DiagramLabel(lines: nodeLabels[i], center: c, size: textSize)))
        }

        // Edges: vertical-tangent cubic curves through the chain (in layout space), then transformed.
        var laidEdges: [LaidOutEdge] = []
        for (k, chain) in chains.enumerated() {
            let original = diagram.edges[graphEdges[k].index]
            var points: [CGPoint] = chain.map(layoutPoint)
            let a = chain[0], b = chain[chain.count - 1]
            points[0].y += rankSize[a] / 2
            points[points.count - 1].y -= rankSize[b] / 2
            var segments: [(CGPoint, CGPoint, CGPoint, CGPoint)] = []
            for (p, q) in zip(points, points.dropFirst()) {
                let dy = (q.y - p.y) * 0.5
                segments.append((p, CGPoint(x: p.x, y: p.y + dy), CGPoint(x: q.x, y: q.y - dy), q))
            }
            if reversed[k] {
                segments = segments.reversed().map { ($0.3, $0.2, $0.1, $0.0) }
            }
            let start = toReal(segments[0].0)
            let beziers = segments.map { BezierSegment(control1: toReal($0.1), control2: toReal($0.2), end: toReal($0.3)) }
            var label: DiagramLabel?
            if let lines = edgeLabels[k], let host = labelHost[k] {
                label = DiagramLabel(lines: lines, center: toReal(layoutPoint(host)), size: measurer.size(of: lines))
            }
            laidEdges.append(LaidOutEdge(start: start, segments: beziers, stroke: original.stroke,
                                         startHead: original.startHead, endHead: original.endHead, label: label))
        }
        for k in selfLoops {
            let e = diagram.edges[k]
            guard let i = nodeIndex[e.from] else { continue }
            let f = laidNodes[i].frame
            let s = CGPoint(x: f.maxX, y: f.midY - 8)
            let t = CGPoint(x: f.maxX, y: f.midY + 8)
            let seg = BezierSegment(control1: CGPoint(x: f.maxX + 36, y: f.midY - 30),
                                    control2: CGPoint(x: f.maxX + 36, y: f.midY + 30), end: t)
            var label: DiagramLabel?
            if let text = e.label {
                let lines = measurer.wrap(text, maxWidth: 140)
                let size = measurer.size(of: lines)
                label = DiagramLabel(lines: lines, center: CGPoint(x: f.maxX + 30 + size.width / 2 + 6, y: f.midY), size: size)
            }
            laidEdges.append(LaidOutEdge(start: s, segments: [seg], stroke: e.stroke, startHead: e.startHead,
                                         endHead: e.endHead, label: label))
        }

        // Clusters, innermost first so parents can include children.
        var clusterFrames: [String: CGRect] = [:]
        var laidClusters: [LaidOutCluster] = []
        let subgraphs = diagram.subgraphs
        let parents = Dictionary(subgraphs.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        let depthOf: (FlowSubgraph) -> Int = { g in
            var d = 0
            var p = g.parent
            while let pid = p { d += 1; p = parents[pid] ?? nil }
            return d
        }
        let deepestFirst = subgraphs.map { ($0, depthOf($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
        for g in deepestFirst {
            var rect: CGRect?
            for id in g.nodeIDs { if let i = nodeIndex[id] { rect = rect.map { $0.union(laidNodes[i].frame) } ?? laidNodes[i].frame } }
            for child in diagram.subgraphs where child.parent == g.id {
                if let f = clusterFrames[child.id] { rect = rect.map { $0.union(f) } ?? f }
            }
            guard var frame = rect else { continue }
            let titleLines = measurer.wrap(g.title)
            let titleSize = measurer.size(of: titleLines)
            frame = frame.insetBy(dx: -14, dy: -12)
            frame.origin.y -= titleSize.height + 6
            frame.size.height += titleSize.height + 6
            if frame.width < titleSize.width + 20 {
                let grow = titleSize.width + 20 - frame.width
                frame.origin.x -= grow / 2
                frame.size.width += grow
            }
            clusterFrames[g.id] = frame
            let titleCenter = CGPoint(x: frame.midX, y: frame.minY + 6 + titleSize.height / 2)
            laidClusters.append(LaidOutCluster(frame: frame, title: DiagramLabel(lines: titleLines, center: titleCenter, size: titleSize),
                                               depth: depthOf(g)))
        }
        laidClusters.sort { $0.depth < $1.depth }

        var layout = FlowchartLayout(
            size: horizontal ? CGSize(width: totalAlong, height: totalCross + FlowchartLayout.margin)
                             : CGSize(width: totalCross + FlowchartLayout.margin, height: totalAlong),
            nodes: laidNodes, edges: laidEdges, clusters: laidClusters)
        layout.normalize()
        return layout
    }

    // MARK: Crossing reduction

    func crossings(_ upper: [Int], _ lower: [Int]) -> Int {
        var pos: [Int: Int] = [:]
        for (i, v) in lower.enumerated() { pos[v] = i }
        var pairs: [(Int, Int)] = []
        for (i, u) in upper.enumerated() { for v in succs[u] { if let p = pos[v] { pairs.append((i, p)) } } }
        var count = 0
        for a in 0..<pairs.count {
            for b in (a + 1)..<max(a + 1, pairs.count) where
                (pairs[a].0 < pairs[b].0 && pairs[a].1 > pairs[b].1) || (pairs[a].0 > pairs[b].0 && pairs[a].1 < pairs[b].1) {
                count += 1
            }
        }
        return count
    }

    func totalCrossings(_ layers: [[Int]]) -> Int {
        guard layers.count > 1 else { return 0 }
        return (0..<(layers.count - 1)).reduce(0) { $0 + crossings(layers[$1], layers[$1 + 1]) }
    }

    func reduceCrossings(_ initial: [[Int]]) -> [[Int]] {
        var layers = initial
        var best = layers
        var bestCount = totalCrossings(layers)
        guard bestCount > 0 else { return layers }
        var position = Array(repeating: 0.0, count: crossSize.count)
        func reindex() { for layer in layers { for (i, v) in layer.enumerated() { position[v] = Double(i) } } }
        reindex()
        for iteration in 0..<16 {
            let down = iteration % 2 == 0
            let range: [Int] = down ? Array(1..<layers.count) : Array((0..<(layers.count - 1)).reversed())
            for r in range {
                let keyed = layers[r].map { v -> (Int, Double) in
                    let neighbours = down ? preds[v] : succs[v]
                    guard !neighbours.isEmpty else { return (v, position[v]) }
                    return (v, neighbours.map { position[$0] }.reduce(0, +) / Double(neighbours.count))
                }
                layers[r] = keyed.enumerated().sorted {
                    $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 < $1.element.1
                }.map { $0.element.0 }
                for (i, v) in layers[r].enumerated() { position[v] = Double(i) }
            }
            let count = totalCrossings(layers)
            if count < bestCount {
                bestCount = count
                best = layers
                if count == 0 { break }
            }
        }
        return best
    }

    /// Keeps members of the same subgraph next to each other within a layer.
    func groupClusters(_ layers: [[Int]]) -> [[Int]] {
        guard !diagram.subgraphs.isEmpty else { return layers }
        return layers.map { layer in
            var groupPositions: [String: [Int]] = [:]
            for (i, v) in layer.enumerated() { if let c = cluster[v] { groupPositions[c, default: []].append(i) } }
            let key: [Int: Double] = Dictionary(uniqueKeysWithValues: layer.enumerated().map { i, v in
                if let c = cluster[v], let ps = groupPositions[c] {
                    return (v, Double(ps.reduce(0, +)) / Double(ps.count) + Double(i) * 1e-4)
                }
                return (v, Double(i))
            })
            return layer.sorted { key[$0]! < key[$1]! }
        }
    }

    // MARK: Coordinate assignment

    func separation(_ a: Int, _ b: Int) -> CGFloat {
        var gap: CGFloat
        switch (isDummy[a], isDummy[b]) {
        case (false, false): gap = FlowchartLayout.nodeSeparation
        case (true, true): gap = crossSize[a] > 0 || crossSize[b] > 0 ? 14 : 10
        default: gap = 18
        }
        if cluster[a] != cluster[b] { gap += 22 }
        return (crossSize[a] + crossSize[b]) / 2 + gap
    }

    func assignCrossCoordinates(_ layers: [[Int]]) -> [CGFloat] {
        var x = Array(repeating: CGFloat(0), count: crossSize.count)
        for layer in layers {
            var cursor: CGFloat = 0
            for (i, v) in layer.enumerated() {
                if i > 0 { cursor += separation(layer[i - 1], v) }
                x[v] = cursor
            }
        }
        for iteration in 0..<24 {
            let mode = iteration % 3  // 0: from above, 1: from below, 2: both
            let order: [Int] = mode == 1 ? Array((0..<layers.count).reversed()) : Array(0..<layers.count)
            for r in order {
                let layer = layers[r]
                guard !layer.isEmpty else { continue }
                var desired: [CGFloat] = []
                var weights: [CGFloat] = []
                for v in layer {
                    let neighbours: [Int]
                    switch mode {
                    case 0: neighbours = preds[v]
                    case 1: neighbours = succs[v]
                    default: neighbours = preds[v] + succs[v]
                    }
                    if neighbours.isEmpty {
                        desired.append(x[v]); weights.append(0.2)
                    } else {
                        desired.append(neighbours.map { x[$0] }.reduce(0, +) / CGFloat(neighbours.count))
                        weights.append(isDummy[v] ? 4 : 1)
                    }
                }
                var offsets: [CGFloat] = [0]
                for i in 1..<max(1, layer.count) { offsets.append(offsets[i - 1] + separation(layer[i - 1], layer[i])) }
                let solved = Self.isotonic(zip(desired, offsets).map { $0 - $1 }, weights: weights)
                for (i, v) in layer.enumerated() { x[v] = solved[i] + offsets[i] }
            }
        }
        return x
    }

    /// Pool-adjacent-violators: the non-decreasing sequence closest (weighted L2) to `values`.
    static func isotonic(_ values: [CGFloat], weights: [CGFloat]) -> [CGFloat] {
        var blocks: [(value: CGFloat, weight: CGFloat, count: Int)] = []
        for (v, w) in zip(values, weights) {
            blocks.append((v, w, 1))
            while blocks.count > 1, blocks[blocks.count - 2].value > blocks[blocks.count - 1].value {
                let b = blocks.removeLast()
                let a = blocks.removeLast()
                let w = a.weight + b.weight
                blocks.append(((a.value * a.weight + b.value * b.weight) / w, w, a.count + b.count))
            }
        }
        return blocks.flatMap { Array(repeating: $0.value, count: $0.count) }
    }
}

extension FlowchartLayout {
    /// A cluster grows upward for its title after layout, into the space where an incoming
    /// edge's label sits. When the two would overlap, the title moves to the cluster's left edge.
    mutating func moveCoveredClusterTitles() {
        let labelRects = edges.compactMap { edge in
            edge.label.map { CGRect(x: $0.center.x - $0.size.width / 2 - 5, y: $0.center.y - $0.size.height / 2 - 3,
                                    width: $0.size.width + 10, height: $0.size.height + 6) }
        }
        for i in clusters.indices {
            let t = clusters[i].title
            guard !t.lines.isEmpty else { continue }
            let rect = CGRect(x: t.center.x - t.size.width / 2, y: t.center.y - t.size.height / 2, width: t.size.width, height: t.size.height)
            let covering = labelRects.filter { $0.intersects(rect) }
            guard !covering.isEmpty else { continue }
            // Whichever side of the labels has more room.
            let frame = clusters[i].frame
            let leftRoom = (covering.map(\.minX).min() ?? frame.midX) - frame.minX
            let rightRoom = frame.maxX - (covering.map(\.maxX).max() ?? frame.midX)
            // Too narrow either way: widen the cluster on its roomier side so the title fits.
            let deficit = t.size.width + 12 - max(leftRoom, rightRoom)
            if deficit > 0 {
                if leftRoom >= rightRoom { clusters[i].frame.origin.x -= deficit }
                clusters[i].frame.size.width += deficit
            }
            let grown = clusters[i].frame
            clusters[i].title.center.x = leftRoom >= rightRoom ? grown.minX + 6 + t.size.width / 2 : grown.maxX - 6 - t.size.width / 2
        }
    }

    /// Translates everything so the drawing starts at `margin` and computes the final size.
    mutating func normalize() {
        moveCoveredClusterTitles()
        var bounds = CGRect.null
        for n in nodes { bounds = bounds.union(n.frame) }
        for c in clusters { bounds = bounds.union(c.frame) }
        for e in edges {
            bounds = bounds.union(CGRect(origin: e.start, size: .zero))
            for s in e.segments {
                for p in [s.control1, s.control2, s.end] { bounds = bounds.union(CGRect(origin: p, size: .zero)) }
            }
            if let l = e.label {
                bounds = bounds.union(CGRect(x: l.center.x - l.size.width / 2 - 6, y: l.center.y - l.size.height / 2 - 4,
                                             width: l.size.width + 12, height: l.size.height + 8))
            }
        }
        guard !bounds.isNull else { return }
        let dx = Self.margin - bounds.minX
        let dy = Self.margin - bounds.minY
        func shift(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        for i in nodes.indices {
            nodes[i].frame = nodes[i].frame.offsetBy(dx: dx, dy: dy)
            nodes[i].label.center = shift(nodes[i].label.center)
        }
        for i in clusters.indices {
            clusters[i].frame = clusters[i].frame.offsetBy(dx: dx, dy: dy)
            clusters[i].title.center = shift(clusters[i].title.center)
        }
        for i in edges.indices {
            edges[i].start = shift(edges[i].start)
            edges[i].segments = edges[i].segments.map {
                BezierSegment(control1: shift($0.control1), control2: shift($0.control2), end: shift($0.end))
            }
            if edges[i].label != nil { edges[i].label!.center = shift(edges[i].label!.center) }
        }
        size = CGSize(width: (bounds.width + 2 * Self.margin).rounded(.up),
                      height: (bounds.height + 2 * Self.margin).rounded(.up))
    }
}
