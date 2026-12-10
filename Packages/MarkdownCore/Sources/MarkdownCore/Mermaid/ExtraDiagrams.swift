import CoreGraphics
import Foundation

// Quadrant charts, XY charts, sankey diagrams and block diagrams have models of their own.
// Requirement, C4 and architecture diagrams are boxes and arrows, so they become flowcharts.
// Like the other parsers, each one caps how much it reads.

private let maxStatements = 2_000

private func trimmed(_ s: some StringProtocol) -> String {
    s.trimmingCharacters(in: .whitespaces)
}

private func unquote(_ s: String) -> String {
    let t = trimmed(s)
    if t.count >= 2, t.first == "\"", t.last == "\"" { return String(t.dropFirst().dropLast()) }
    return t
}

/// Splits on commas that aren't inside double quotes or brackets.
private func splitArguments(_ s: String) -> [String] {
    var out: [String] = []
    var current = ""
    var inQuote = false
    var depth = 0
    for ch in s {
        if ch == "\"" { inQuote.toggle() }
        if !inQuote {
            if ch == "(" || ch == "[" { depth += 1 }
            if ch == ")" || ch == "]" { depth = max(0, depth - 1) }
            if ch == ",", depth == 0 {
                out.append(trimmed(current))
                current = ""
                continue
            }
        }
        current.append(ch)
    }
    if !trimmed(current).isEmpty || !out.isEmpty { out.append(trimmed(current)) }
    return out
}

/// A rule under a box's title, about as wide as the widest line.
private func rule(for lines: [String]) -> String {
    String(repeating: "─", count: min(max(lines.map(\.count).max() ?? 4, 4), 24))
}

// MARK: - Quadrant chart

/// A labelled point in a quadrant chart, with both coordinates from 0 to 1.
public struct QuadrantPoint: Sendable, Equatable {
    public var label: String
    public var x: Double
    public var y: Double
}

/// A `quadrantChart`: points placed on two axes split into four labelled quadrants.
public struct QuadrantDiagram: Sendable, Equatable {
    public var title: String?
    /// Labels for the low and high ends of the x axis; either may be empty.
    public var xAxis: (low: String, high: String)
    /// Labels for the low and high ends of the y axis; either may be empty.
    public var yAxis: (low: String, high: String)
    /// Quadrant titles in Mermaid's order: top right, top left, bottom left, bottom right.
    public var quadrants: [String]
    public var points: [QuadrantPoint]

    public static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.xAxis == b.xAxis && a.yAxis == b.yAxis && a.quadrants == b.quadrants && a.points == b.points
    }
}

enum QuadrantParser {
    private static let point = try! NSRegularExpression(pattern: #"^(.+?)\s*:\s*\[\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\]"#)

    static func axis(_ text: String) -> (String, String) {
        let parts = text.components(separatedBy: "-->")
        return (MermaidParser.cleanLabel(parts[0]), parts.count > 1 ? MermaidParser.cleanLabel(parts[1]) : "")
    }

    static func parse(lines: [String]) -> QuadrantDiagram {
        var diagram = QuadrantDiagram(title: nil, xAxis: ("", ""), yAxis: ("", ""), quadrants: ["", "", "", ""], points: [])
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            let lower = line.lowercased()
            if line.isEmpty || lower.hasPrefix("classdef") { continue }
            if lower.hasPrefix("title ") { diagram.title = MermaidParser.cleanLabel(String(line.dropFirst(6))); continue }
            if lower.hasPrefix("x-axis") { diagram.xAxis = axis(String(line.dropFirst(6))); continue }
            if lower.hasPrefix("y-axis") { diagram.yAxis = axis(String(line.dropFirst(6))); continue }
            if lower.hasPrefix("quadrant-"), let n = Int(String(lower.dropFirst(9).prefix(1))), (1...4).contains(n) {
                diagram.quadrants[n - 1] = MermaidParser.cleanLabel(String(line.dropFirst(10)))
                continue
            }
            let ns = line as NSString
            guard diagram.points.count < 500,
                  let m = point.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let x = Double(ns.substring(with: m.range(at: 2))), let y = Double(ns.substring(with: m.range(at: 3))),
                  x.isFinite, y.isFinite else { continue }
            var label = ns.substring(with: m.range(at: 1))
            if let classMark = label.range(of: ":::") { label = String(label[..<classMark.lowerBound]) }
            diagram.points.append(QuadrantPoint(label: MermaidParser.cleanLabel(label),
                                                x: min(max(x, 0), 1), y: min(max(y, 0), 1)))
        }
        return diagram
    }
}

// MARK: - XY chart

/// Whether an XY chart series is drawn as bars or a line.
public enum XYSeriesKind: Sendable, Equatable { case bar, line }

/// One `bar` or `line` series of an XY chart.
public struct XYSeries: Sendable, Equatable {
    public var kind: XYSeriesKind
    public var title: String?
    public var values: [Double]
}

/// An `xychart-beta`: bar and line series over shared categories.
public struct XYChartDiagram: Sendable, Equatable {
    public var title: String?
    /// Bars run sideways and categories go down the side.
    public var horizontal: Bool
    public var xTitle: String?
    /// One label per value, in order.
    public var categories: [String]
    public var yTitle: String?
    /// The value axis range, when the source sets one.
    public var yRange: ClosedRange<Double>?
    public var series: [XYSeries]
}

enum XYChartParser {
    static let maxValues = 1_000

    /// `"Title" [a, b, "c"]`, `"Title" 1 --> 10`, or just a title.
    static func axis(_ text: String) -> (title: String?, list: [String]?, range: ClosedRange<Double>?) {
        var rest = trimmed(text)
        var title: String?
        if let open = rest.firstIndex(of: "["), rest.hasSuffix("]") {
            let head = trimmed(rest[..<open])
            title = head.isEmpty ? nil : unquote(head)
            let body = String(rest[rest.index(after: open)..<rest.index(before: rest.endIndex)])
            return (title, splitArguments(body).prefix(maxValues).map(unquote), nil)
        }
        if let arrow = rest.range(of: "-->") {
            let maxText = trimmed(rest[arrow.upperBound...])
            var left = trimmed(rest[..<arrow.lowerBound])
            var minText = left
            if let space = left.lastIndex(of: " ") {
                minText = trimmed(left[left.index(after: space)...])
                left = trimmed(left[..<space])
                title = unquote(left)
            } else {
                left = ""
            }
            if let lo = Double(minText), let hi = Double(maxText), lo.isFinite, hi.isFinite, lo < hi {
                return (title, nil, lo...hi)
            }
            rest = left
        }
        return (rest.isEmpty ? nil : unquote(rest), nil, nil)
    }

    static func parse(header: String, lines: [String]) -> XYChartDiagram {
        var chart = XYChartDiagram(title: nil, horizontal: header.lowercased().contains("horizontal"), xTitle: nil,
                                   categories: [], yTitle: nil, yRange: nil, series: [])
        var xRange: ClosedRange<Double>?
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            let lower = line.lowercased()
            if line.isEmpty { continue }
            if lower.hasPrefix("title") { chart.title = unquote(String(line.dropFirst(5))); continue }
            if lower.hasPrefix("x-axis") {
                let axis = axis(String(line.dropFirst(6)))
                chart.xTitle = axis.title
                if let list = axis.list { chart.categories = list }
                xRange = axis.range
                continue
            }
            if lower.hasPrefix("y-axis") {
                let axis = axis(String(line.dropFirst(6)))
                chart.yTitle = axis.title
                chart.yRange = axis.range
                continue
            }
            for (keyword, kind) in [("bar", XYSeriesKind.bar), ("line", .line)] where lower.hasPrefix(keyword) {
                guard chart.series.count < 20, let open = line.firstIndex(of: "["), line.hasSuffix("]") else { break }
                let head = trimmed(line[line.index(line.startIndex, offsetBy: keyword.count)..<open])
                let body = String(line[line.index(after: open)..<line.index(before: line.endIndex)])
                let values = splitArguments(body).prefix(maxValues).compactMap { Double($0) }.filter(\.isFinite)
                chart.series.append(XYSeries(kind: kind, title: head.isEmpty ? nil : unquote(head), values: values))
            }
        }
        let count = chart.series.map(\.values.count).max() ?? 0
        if chart.categories.count < count {
            // A numeric x axis: spread its range over the values, or number them.
            let existing = chart.categories.count
            chart.categories += (existing..<count).map { i in
                guard let xRange, count > 1 else { return String(i + 1) }
                let value = xRange.lowerBound + (xRange.upperBound - xRange.lowerBound) * Double(i) / Double(count - 1)
                return value.rounded() == value ? String(Int(value)) : String(format: "%.2g", value)
            }
        }
        return chart
    }
}

// MARK: - Sankey

/// A flow of `value` from one node to another.
public struct SankeyLink: Sendable, Equatable {
    public var source: String
    public var target: String
    public var value: Double
}

/// A `sankey-beta` diagram: CSV rows of source, target and value.
public struct SankeyDiagram: Sendable, Equatable {
    public var links: [SankeyLink]
}

enum SankeyParser {
    /// One CSV row, with `"quoted, fields"` and `""` escapes.
    static func fields(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var inQuote = false
        var chars = Array(line)[...]
        while let ch = chars.popFirst() {
            if ch == "\"" {
                if inQuote, chars.first == "\"" { current.append("\""); chars.removeFirst() } else { inQuote.toggle() }
            } else if ch == ",", !inQuote {
                out.append(trimmed(current))
                current = ""
            } else {
                current.append(ch)
            }
        }
        out.append(trimmed(current))
        return out
    }

    static func parse(lines: [String]) -> SankeyDiagram {
        var links: [SankeyLink] = []
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            guard !line.isEmpty else { continue }
            let row = fields(line)
            guard row.count >= 3, let value = Double(row[2]), value.isFinite, value > 0,
                  !row[0].isEmpty, !row[1].isEmpty, row[0] != row[1] else { continue }
            links.append(SankeyLink(source: row[0], target: row[1], value: value))
        }
        return SankeyDiagram(links: links)
    }
}

/// Node and band positions for drawing a sankey diagram in a given size.
public struct SankeyLayout: Sendable {
    public struct Node: Sendable {
        public var name: String
        public var frame: CGRect
        public var column: Int
    }

    public struct Link: Sendable {
        public var source: Int
        public var target: Int
        /// The top of the band where it leaves the source node.
        public var sourceY: CGFloat
        /// The top of the band where it enters the target node.
        public var targetY: CGFloat
        public var thickness: CGFloat
    }

    public var nodes: [Node]
    public var links: [Link]
    public var columns: Int

    /// Lays out `diagram` with nodes `nodeWidth` wide, filling `size`.
    public static func make(_ diagram: SankeyDiagram, size: CGSize, nodeWidth: CGFloat = 12,
                            padding: CGFloat = 10) -> SankeyLayout {
        var names: [String] = []
        var index: [String: Int] = [:]
        func id(_ name: String) -> Int {
            if let i = index[name] { return i }
            index[name] = names.count
            names.append(name)
            return names.count - 1
        }
        let edges = diagram.links.map { (id($0.source), id($0.target), $0.value) }
        let n = names.count
        guard n > 0, size.width > nodeWidth, size.height > 0 else { return SankeyLayout(nodes: [], links: [], columns: 0) }

        // Columns: the longest path from a source, relaxed at most n times so cycles stop.
        var column = Array(repeating: 0, count: n)
        for _ in 0..<n {
            var changed = false
            for (s, t, _) in edges where column[t] < column[s] + 1 && column[s] + 1 < n {
                column[t] = column[s] + 1
                changed = true
            }
            if !changed { break }
        }
        let maxColumn = column.max() ?? 0
        let hasOutgoing = Set(edges.map(\.0))
        for i in 0..<n where !hasOutgoing.contains(i) { column[i] = maxColumn }   // sinks line up on the right

        var inflow = Array(repeating: 0.0, count: n), outflow = Array(repeating: 0.0, count: n)
        for (s, t, v) in edges { outflow[s] += v; inflow[t] += v }
        let value = (0..<n).map { max(inflow[$0], outflow[$0]) }

        var members = Array(repeating: [Int](), count: maxColumn + 1)
        for i in 0..<n { members[column[i]].append(i) }
        let scale = members.filter { !$0.isEmpty }.map { group -> CGFloat in
            let total = group.map { value[$0] }.reduce(0, +)
            let room = size.height - padding * CGFloat(group.count - 1)
            return total > 0 ? max(room, 1) / CGFloat(total) : 1
        }.min() ?? 1

        let step = maxColumn > 0 ? (size.width - nodeWidth) / CGFloat(maxColumn) : 0
        var frames = Array(repeating: CGRect.zero, count: n)
        for (c, group) in members.enumerated() where !group.isEmpty {
            let heights = group.map { max(CGFloat(value[$0]) * scale, 1) }
            let used = heights.reduce(0, +) + padding * CGFloat(group.count - 1)
            var y = max(0, (size.height - used) / 2)
            for (k, node) in group.enumerated() {
                frames[node] = CGRect(x: CGFloat(c) * step, y: y, width: nodeWidth, height: heights[k])
                y += heights[k] + padding
            }
        }

        // Bands leave a node ordered by where they land, and arrive ordered by where they left.
        var links = edges.map { Link(source: $0.0, target: $0.1, sourceY: 0, targetY: 0, thickness: CGFloat($0.2) * scale) }
        var offset = frames.map(\.minY)
        for i in links.indices.sorted(by: { frames[links[$0].target].midY < frames[links[$1].target].midY }) {
            links[i].sourceY = offset[links[i].source]
            offset[links[i].source] += links[i].thickness
        }
        offset = frames.map(\.minY)
        for i in links.indices.sorted(by: { frames[links[$0].source].midY < frames[links[$1].source].midY }) {
            links[i].targetY = offset[links[i].target]
            offset[links[i].target] += links[i].thickness
        }
        let nodes = (0..<n).map { Node(name: names[$0], frame: frames[$0], column: column[$0]) }
        return SankeyLayout(nodes: nodes, links: links, columns: maxColumn + 1)
    }
}

// MARK: - Requirement diagrams

enum RequirementParser {
    private static let kinds: [String: String] = [
        "requirement": "Requirement", "functionalrequirement": "Functional Requirement",
        "interfacerequirement": "Interface Requirement", "performancerequirement": "Performance Requirement",
        "physicalrequirement": "Physical Requirement", "designconstraint": "Design Constraint", "element": "Element",
    ]
    private static let fieldNames: [String: String] = [
        "id": "Id", "text": "Text", "risk": "Risk", "verifymethod": "Verification", "type": "Type", "docref": "Doc Ref",
    ]
    private static let forward = try! NSRegularExpression(pattern: #"^(.+?)\s+-\s*(\w+)\s*->\s+(.+)$"#)
    private static let backward = try! NSRegularExpression(pattern: #"^(.+?)\s+<-\s*(\w+)\s*-\s+(.+)$"#)

    static func parse(lines: [String]) -> FlowchartDiagram {
        var direction: FlowDirection = .topToBottom
        var order: [String] = []
        var kind: [String: String] = [:]
        var fields: [String: [String]] = [:]
        var edges: [FlowEdge] = []
        var open: String?

        func ensure(_ raw: String) -> String {
            let name = unquote(raw)
            if kind[name] == nil { order.append(name); kind[name] = "Element" }
            return name
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            if let current = open {
                if line == "}" { open = nil; continue }
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = trimmed(line[..<colon]).lowercased()
                var value = unquote(String(line[line.index(after: colon)...]))
                if key == "risk" || key == "verifymethod" { value = value.capitalized }
                if (fields[current]?.count ?? 0) < 12 { fields[current, default: []].append("\(fieldNames[key] ?? key.capitalized): \(value)") }
                continue
            }
            let lower = line.lowercased()
            if lower.hasPrefix("direction ") { direction = FlowchartParser.direction(trimmed(line.dropFirst(10))); continue }
            let words = line.split(separator: " ", maxSplits: 1).map(String.init)
            if line.hasSuffix("{"), words.count == 2, let title = kinds[words[0].lowercased()] {
                let name = ensure(trimmed(words[1].dropLast()))
                kind[name] = title
                open = name
                continue
            }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = forward.firstMatch(in: line, range: range) {
                edges.append(FlowEdge(from: ensure(ns.substring(with: m.range(at: 1))), to: ensure(ns.substring(with: m.range(at: 3))),
                                      label: "«\(ns.substring(with: m.range(at: 2)))»", stroke: .solid, startHead: .none, endHead: .arrow))
            } else if let m = backward.firstMatch(in: line, range: range) {
                edges.append(FlowEdge(from: ensure(ns.substring(with: m.range(at: 3))), to: ensure(ns.substring(with: m.range(at: 1))),
                                      label: "«\(ns.substring(with: m.range(at: 2)))»", stroke: .solid, startHead: .none, endHead: .arrow))
            }
        }
        let nodes = order.prefix(500).map { name -> FlowNode in
            let head = ["«\(kind[name] ?? "Element")»", name]
            let body = fields[name] ?? []
            let text = body.isEmpty ? head : head + [rule(for: head + body)] + body
            return FlowNode(id: name, label: text.joined(separator: "\n"), shape: .rectangle)
        }
        let kept = Set(nodes.map(\.id))
        return FlowchartDiagram(direction: direction, nodes: nodes,
                                edges: edges.filter { kept.contains($0.from) && kept.contains($0.to) }.prefix(2_000).map { $0 },
                                subgraphs: [])
    }
}

// MARK: - C4 diagrams

enum C4Parser {
    private static let call = try! NSRegularExpression(pattern: #"^(\w+)\s*\((.*)\)\s*(\{)?\s*$"#)
    private static let boundaryTypes: [String: String?] = [
        "boundary": nil, "enterprise_boundary": "Enterprise", "system_boundary": "System",
        "container_boundary": "Container", "deployment_node": "Node", "node": "Node", "node_l": "Node", "node_r": "Node",
    ]

    static func parse(lines: [String]) -> FlowchartDiagram {
        var builder = FlowchartBuilder()
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            if line == "}" { builder.endSubgraph(); continue }
            let ns = line as NSString
            guard let m = call.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let name = ns.substring(with: m.range(at: 1)).lowercased()
            // Named arguments such as `$tags="v1"` only style the diagram.
            let args = splitArguments(ns.substring(with: m.range(at: 2))).filter { !$0.hasPrefix("$") }.map(unquote)
            let opensBlock = m.range(at: 3).location != NSNotFound
            func arg(_ i: Int) -> String { i < args.count ? args[i] : "" }

            if let type = boundaryTypes[name], opensBlock || name.contains("boundary") {
                guard !arg(0).isEmpty, builder.subgraphs.count < 200 else { if opensBlock { builder.beginSubgraph(id: "boundary_\(builder.subgraphs.count)", title: "") }; continue }
                let kind = arg(2).isEmpty ? type : arg(2)
                let id = builder.subgraphs.contains { $0.id == arg(0) } ? "\(arg(0))_\(builder.subgraphs.count)" : arg(0)
                builder.beginSubgraph(id: id, title: [arg(1), kind.map { "[\($0)]" } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
                if !opensBlock { builder.endSubgraph() }
                continue
            }
            if name.hasPrefix("rel") || name.hasPrefix("birel") {
                var rest = args
                if name.hasPrefix("relindex") { rest = Array(rest.dropFirst()) }
                guard rest.count >= 2, builder.edges.count < 2_000 else { continue }
                var (from, to) = (rest[0], rest[1])
                if name == "rel_back" { swap(&from, &to) }
                builder.touch(from)
                builder.touch(to)
                let label = [rest.count > 2 ? rest[2] : "", rest.count > 3 && !rest[3].isEmpty ? "[\(rest[3])]" : ""]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                builder.edges.append(FlowEdge(from: from, to: to, label: label.isEmpty ? nil : label, stroke: .dotted,
                                              startHead: name.hasPrefix("birel") ? .arrow : .none, endHead: .arrow))
                continue
            }
            for base in ["person", "system", "container", "component"] where name.hasPrefix(base) {
                guard !arg(0).isEmpty, builder.nodes.count < 500 else { break }
                let external = name.hasSuffix("_ext")
                let isDatabase = name.dropFirst(base.count).hasPrefix("db")
                let isQueue = name.dropFirst(base.count).hasPrefix("queue")
                // Containers and components put their technology third; people and systems don't have one.
                let hasTechnology = base == "container" || base == "component"
                let technology = hasTechnology ? arg(2) : ""
                let description = hasTechnology ? arg(3) : arg(2)
                let tag = "«\(external ? "external " : "")\(base)»"
                let text = [tag, arg(1).isEmpty ? arg(0) : arg(1), technology.isEmpty ? "" : "[\(technology)]", description]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                builder.touch(arg(0), label: text, shape: isDatabase ? .cylinder : isQueue ? .stadium : base == "person" ? .rounded : .rectangle)
                break
            }
        }
        builder.subgraphStack.removeAll()
        return builder.resolved(direction: .topToBottom)
    }
}

// MARK: - Architecture diagrams

enum ArchitectureParser {
    private static let declaration = try! NSRegularExpression(
        pattern: #"^(group|service)\s+([\w-]+)\s*(?:\(([^)]*)\))?\s*(?:\[([^\]]*)\])?\s*(?:in\s+([\w-]+))?\s*$"#,
        options: .caseInsensitive)
    private static let junction = try! NSRegularExpression(pattern: #"^junction\s+([\w-]+)\s*(?:in\s+([\w-]+))?\s*$"#,
                                                           options: .caseInsensitive)
    private static let edge = try! NSRegularExpression(
        pattern: #"^([\w-]+)(?:\{group\})?\s*:\s*([LRTB])\s*(<?)-(?:-|\[[^\]]*\]-)?-?(>?)\s*([LRTB])\s*:\s*([\w-]+)(?:\{group\})?\s*$"#)
    private static let icons: [String: String] = ["cloud": "☁︎", "database": "⛁", "disk": "◫", "internet": "🌐", "server": "▤"]

    static func parse(lines: [String]) -> FlowchartDiagram {
        var builder = FlowchartBuilder()
        var parents: [String: String] = [:]
        var groupTitles: [(id: String, title: String)] = []
        var horizontal = 0, vertical = 0
        var edgeSides: [String] = []   // the side each edge leaves its first service from

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            func group(_ m: NSTextCheckingResult, _ i: Int) -> String? {
                m.range(at: i).location == NSNotFound ? nil : trimmed(ns.substring(with: m.range(at: i)))
            }
            if let m = declaration.firstMatch(in: line, range: range), let id = group(m, 2) {
                let icon = group(m, 3).flatMap { icons[$0.lowercased()] }
                let title = MermaidParser.cleanLabel(group(m, 4) ?? id)
                let label = [icon, title].compactMap { $0 }.joined(separator: " ")
                if let parent = group(m, 5) { parents[id] = parent }
                if group(m, 1)?.lowercased() == "group" {
                    if groupTitles.count < 200, !groupTitles.contains(where: { $0.id == id }) { groupTitles.append((id, label)) }
                } else if builder.nodes.count < 500 {
                    builder.touch(id, label: label, shape: .rounded)
                }
            } else if let m = junction.firstMatch(in: line, range: range), let id = group(m, 1) {
                guard builder.nodes.count < 500 else { continue }
                builder.touch(id, label: "", shape: .circle)
                if let parent = group(m, 2) { parents[id] = parent }
            } else if let m = edge.firstMatch(in: line, range: range), builder.edges.count < 2_000,
                      let from = group(m, 1), let to = group(m, 6) {
                let sides = (group(m, 2) ?? "") + (group(m, 5) ?? "")
                if sides.allSatisfy({ $0 == "L" || $0 == "R" }) { horizontal += 1 } else { vertical += 1 }
                edgeSides.append(group(m, 2) ?? "")
                builder.edges.append(FlowEdge(from: from, to: to, label: nil, stroke: .solid,
                                              startHead: group(m, 3) == "<" ? .arrow : .none,
                                              endHead: group(m, 4) == ">" ? .arrow : .none))
            }
        }
        let groupIDs = Set(groupTitles.map(\.id))
        builder.subgraphs = groupTitles.map { g in
            FlowSubgraph(id: g.id, title: g.title, nodeIDs: builder.nodes.map(\.id).filter { parents[$0] == g.id },
                         parent: parents[g.id].flatMap { groupIDs.contains($0) && $0 != g.id ? $0 : nil })
        }
        // A group that names itself as an ancestor would loop forever in layout: drop such parents.
        for i in builder.subgraphs.indices {
            var seen: Set<String> = [builder.subgraphs[i].id]
            var parent = builder.subgraphs[i].parent
            while let p = parent {
                if !seen.insert(p).inserted { builder.subgraphs[i].parent = nil; break }
                parent = builder.subgraphs.first { $0.id == p }?.parent
            }
        }
        // `a:L -- R:b` puts b to the left of a, and `a:T -- B:b` puts b above a. Layered layout
        // places an edge's target after its source, so such edges are turned around.
        let isHorizontal = horizontal > vertical
        for i in builder.edges.indices where edgeSides[i] == (isHorizontal ? "L" : "T") {
            let e = builder.edges[i]
            builder.edges[i] = FlowEdge(from: e.to, to: e.from, label: e.label, stroke: e.stroke,
                                        startHead: e.endHead, endHead: e.startHead)
        }
        let known = Set(builder.nodes.map(\.id)).union(groupIDs)
        builder.edges.removeAll { !known.contains($0.from) || !known.contains($0.to) }
        return builder.resolved(direction: isHorizontal ? .leftToRight : .topToBottom)
    }
}

// MARK: - Block diagrams

/// A `block-beta` diagram: blocks placed on a grid of columns, with nested groups and arrows.
public struct BlockDiagram: Sendable {
    indirect enum Item: Sendable {
        case node(id: String, span: Int)
        case space(span: Int)
        case group(Group, span: Int)

        var span: Int {
            switch self {
            case .node(_, let s), .space(let s), .group(_, let s): s
            }
        }
    }

    struct Group: Sendable {
        var columns: Int?
        var items: [Item] = []
    }

    var root: Group
    var nodes: [String: FlowNode]
    var edges: [FlowEdge]
}

enum BlockDiagramParser {
    static let maxItems = 1_000

    private static func readSpan(_ scanner: inout FlowScanner) -> Int {
        guard scanner.at(scanner.p) == ":" else { return 1 }
        var q = scanner.p + 1
        var digits = ""
        while let ch = scanner.at(q), ch.isNumber { digits.append(ch); q += 1 }
        guard let n = Int(digits) else { return 1 }
        scanner.p = q
        return min(max(n, 1), 64)
    }

    static func parse(lines: [String]) -> BlockDiagram {
        var builder = FlowchartBuilder()
        var stack: [BlockDiagram.Group] = [BlockDiagram.Group()]
        var spans: [Int] = []
        var placed: Set<String> = []
        var count = 0

        func add(_ item: BlockDiagram.Item) {
            guard count < maxItems else { return }
            count += 1
            stack[stack.count - 1].items.append(item)
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("columns") {
                stack[stack.count - 1].columns = Int(trimmed(line.dropFirst(7))).map { min(max($0, 1), 64) }
                continue
            }
            if lower == "end" {
                guard stack.count > 1 else { continue }
                let group = stack.removeLast()
                add(.group(group, span: spans.removeLast()))
                continue
            }
            if lower == "block" || lower.hasPrefix("block:") {
                guard stack.count < 16 else { continue }
                let parts = line.split(separator: ":")
                spans.append(parts.count > 2 ? min(max(Int(parts[2]) ?? 1, 1), 64) : 1)
                stack.append(BlockDiagram.Group())
                continue
            }
            if ["classdef", "class ", "style "].contains(where: { lower.hasPrefix($0) }) { continue }

            var scanner = FlowScanner(Array(line))
            let isEdgeLine = ["-->", "---", "==>", "-.-", "--\""].contains { line.contains($0) }
            if isEdgeLine {
                let before = Set(builder.nodes.map(\.id))
                scanner.parseChain(into: &builder)
                for node in builder.nodes where !before.contains(node.id) && !placed.contains(node.id) {
                    placed.insert(node.id)
                    add(.node(id: node.id, span: 1))
                }
                continue
            }
            while scanner.p < scanner.c.count {
                scanner.skipSpaces()
                guard scanner.p < scanner.c.count else { break }
                if scanner.starts("space", at: scanner.p),
                   scanner.at(scanner.p + 5).map({ $0 == ":" || $0 == " " }) ?? true {
                    scanner.p += 5
                    add(.space(span: readSpan(&scanner)))
                    continue
                }
                guard let id = scanner.parseNode(into: &builder) else { scanner.p += 1; continue }
                // A block arrow: `id<["label"]>(right)`.
                if scanner.at(scanner.p) == "<", scanner.at(scanner.p + 1) == "[",
                   let close = scanner.findClose("]>", from: scanner.p + 2) {
                    builder.touch(id, label: MermaidParser.cleanLabel(String(scanner.c[(scanner.p + 2)..<close])), shape: .asymmetric)
                    scanner.p = close + 2
                    if scanner.at(scanner.p) == "(", let end = scanner.c[scanner.p...].firstIndex(of: ")") { scanner.p = end + 1 }
                }
                let span = readSpan(&scanner)
                if placed.insert(id).inserted { add(.node(id: id, span: span)) }
            }
        }
        while stack.count > 1 {
            let group = stack.removeLast()
            add(.group(group, span: spans.removeLast()))
        }
        let nodes = Dictionary(builder.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let edges = builder.edges.filter { placed.contains($0.from) && placed.contains($0.to) }.prefix(2_000)
        return BlockDiagram(root: stack[0], nodes: nodes, edges: Array(edges))
    }
}

extension FlowchartLayout {
    /// Lays out a block diagram on its grid: every column in a group is equally wide, blocks
    /// fill the cells they span, and arrows run straight between block edges.
    public static func make(_ diagram: BlockDiagram, measurer: TextMeasurer = TextMeasurer()) -> FlowchartLayout {
        var grid = BlockGrid(diagram: diagram, measurer: measurer)
        return grid.run()
    }
}

private struct BlockGrid {
    let diagram: BlockDiagram
    let measurer: TextMeasurer
    /// Wider when arrows, and their labels, have to fit between blocks.
    let gap: CGFloat
    let groupPadding: CGFloat = 10
    let minCell = CGSize(width: 60, height: 40)

    var nodes: [LaidOutNode] = []
    var clusters: [LaidOutCluster] = []

    init(diagram: BlockDiagram, measurer: TextMeasurer) {
        self.diagram = diagram
        self.measurer = measurer
        let widest = diagram.edges.compactMap(\.label).map { measurer.size(of: measurer.wrap($0)).width }.max() ?? 0
        gap = diagram.edges.isEmpty ? 10 : min(max(28, widest + 24), 160)
    }

    func lines(_ id: String) -> [String] { measurer.wrap(diagram.nodes[id]?.label ?? id) }

    func columns(_ group: BlockDiagram.Group) -> Int {
        group.columns ?? max(1, group.items.map(\.span).reduce(0, +))
    }

    /// Rows of (item, column, span), wrapping when a row is full.
    func rows(_ group: BlockDiagram.Group) -> [[(item: BlockDiagram.Item, column: Int, span: Int)]] {
        let cols = columns(group)
        var rows: [[(BlockDiagram.Item, Int, Int)]] = [[]]
        var column = 0
        for item in group.items {
            let span = min(item.span, cols)
            if column + span > cols, column > 0 { rows.append([]); column = 0 }
            rows[rows.count - 1].append((item, column, span))
            column += span
        }
        return rows
    }

    func natural(_ item: BlockDiagram.Item) -> CGSize {
        switch item {
        case .node(let id, _):
            let size = measurer.size(of: lines(id))
            return CGSize(width: max(size.width + 28, minCell.width), height: max(size.height + 20, minCell.height))
        case .space:
            return CGSize(width: 0, height: 0)
        case .group(let group, _):
            return natural(group, padding: groupPadding)
        }
    }

    /// The cell width and row heights a group needs, and its overall size.
    func metrics(_ group: BlockDiagram.Group) -> (cell: CGFloat, rowHeights: [CGFloat]) {
        var cell = minCell.width
        var heights: [CGFloat] = []
        for row in rows(group) {
            var height: CGFloat = 0
            for (item, _, span) in row {
                let size = natural(item)
                cell = max(cell, (size.width - gap * CGFloat(span - 1)) / CGFloat(span))
                height = max(height, size.height)
            }
            heights.append(max(height, row.isEmpty ? 0 : minCell.height))
        }
        return (cell, heights)
    }

    func natural(_ group: BlockDiagram.Group, padding: CGFloat) -> CGSize {
        let cols = CGFloat(columns(group))
        let (cell, heights) = metrics(group)
        return CGSize(width: cols * cell + (cols - 1) * gap + padding * 2,
                      height: heights.reduce(0, +) + gap * CGFloat(max(0, heights.count - 1)) + padding * 2)
    }

    /// Places a group's items inside `frame`, stretching its columns to fill the width.
    mutating func place(_ group: BlockDiagram.Group, in frame: CGRect, padding: CGFloat, depth: Int) {
        let cols = CGFloat(columns(group))
        let heights = metrics(group).rowHeights
        let cell = max(0, (frame.width - padding * 2 - (cols - 1) * gap) / cols)
        var y = frame.minY + padding
        for (r, row) in rows(group).enumerated() {
            for (item, column, span) in row {
                let rect = CGRect(x: frame.minX + padding + CGFloat(column) * (cell + gap), y: y,
                                  width: CGFloat(span) * cell + CGFloat(span - 1) * gap, height: heights[r])
                switch item {
                case .node(let id, _):
                    let text = lines(id)
                    nodes.append(LaidOutNode(id: id, shape: diagram.nodes[id]?.shape ?? .rectangle, frame: rect,
                                             label: DiagramLabel(lines: text, center: CGPoint(x: rect.midX, y: rect.midY),
                                                                 size: measurer.size(of: text))))
                case .space:
                    break
                case .group(let inner, _):
                    clusters.append(LaidOutCluster(frame: rect, title: DiagramLabel(lines: [], center: CGPoint(x: rect.midX, y: rect.minY), size: .zero),
                                                   depth: depth))
                    place(inner, in: rect, padding: groupPadding, depth: depth + 1)
                }
            }
            y += heights[r] + gap
        }
    }

    /// Where the line from the center of `rect` toward `point` leaves it.
    static func exit(_ rect: CGRect, toward point: CGPoint) -> CGPoint {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let dx = point.x - c.x, dy = point.y - c.y
        guard dx != 0 || dy != 0 else { return c }
        let tx = dx == 0 ? CGFloat.infinity : (rect.width / 2) / abs(dx)
        let ty = dy == 0 ? CGFloat.infinity : (rect.height / 2) / abs(dy)
        let t = min(tx, ty, 1)
        return CGPoint(x: c.x + dx * t, y: c.y + dy * t)
    }

    mutating func run() -> FlowchartLayout {
        let margin: CGFloat = 16
        let size = natural(diagram.root, padding: 0)
        place(diagram.root, in: CGRect(x: margin, y: margin, width: size.width, height: size.height), padding: 0, depth: 0)
        let frames = Dictionary(nodes.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        let edges: [LaidOutEdge] = diagram.edges.compactMap { edge in
            guard let a = frames[edge.from], let b = frames[edge.to], edge.from != edge.to else { return nil }
            let start = Self.exit(a, toward: CGPoint(x: b.midX, y: b.midY))
            let end = Self.exit(b, toward: CGPoint(x: a.midX, y: a.midY))
            func lerp(_ t: CGFloat) -> CGPoint { CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t) }
            let label = edge.label.map { text -> DiagramLabel in
                let lines = measurer.wrap(text)
                return DiagramLabel(lines: lines, center: lerp(0.5), size: measurer.size(of: lines))
            }
            return LaidOutEdge(start: start, segments: [BezierSegment(control1: lerp(1 / 3), control2: lerp(2 / 3), end: end)],
                               stroke: edge.stroke, startHead: edge.startHead, endHead: edge.endHead, label: label)
        }
        return FlowchartLayout(size: CGSize(width: size.width + margin * 2, height: size.height + margin * 2),
                               nodes: nodes, edges: edges, clusters: clusters)
    }
}
