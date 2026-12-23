import Foundation

/// Parses Mermaid diagram source (the inside of a ```mermaid fence).
public enum MermaidParser {
    /// Parses `source`. Unknown diagram types and oversized diagrams come back as
    /// MermaidDiagram/unsupported(kind:), so the caller can show the source instead.
    public static func parse(_ source: String) -> MermaidDiagram {
        guard source.utf8.count <= maxSourceBytes else { return .unsupported(kind: "very large") }
        let diagram = parseAnySize(source)
        if case .flowchart(let chart) = diagram,
           chart.nodes.count > maxNodes || chart.edges.count > maxEdges || chart.subgraphs.count > maxSubgraphs {
            return .unsupported(kind: "very large")
        }
        return diagram
    }

    /// Diagrams are laid out while the reader waits, so ones past these sizes aren't drawn.
    /// Mermaid itself stops at 50,000 characters and 500 edges.
    static let maxSourceBytes = 50_000
    static let maxNodes = 1_000
    static let maxEdges = 2_000
    static let maxSubgraphs = 200

    private static func parseAnySize(_ source: String) -> MermaidDiagram {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        lines = stripFrontMatterAndDirectives(lines)
        guard let headerIndex = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return .unsupported(kind: "empty")
        }
        let header = lines[headerIndex].trimmingCharacters(in: .whitespaces)
        let body = Array(lines[(headerIndex + 1)...])
        let keyword = header.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        switch keyword {
        case "graph", "flowchart", "flowchart-elk":
            return .flowchart(FlowchartParser.parse(header: header, lines: body))
        case "statediagram", "statediagram-v2":
            return .flowchart(StateDiagramParser.parse(lines: body))
        case "sequencediagram":
            return .sequence(SequenceParser.parse(lines: body))
        case "pie":
            return .pie(PieParser.parse(header: header, lines: body))
        case "classdiagram", "classdiagram-v2":
            return .flowchart(ClassDiagramParser.parse(lines: body))
        case "erdiagram":
            return .flowchart(ERDiagramParser.parse(lines: body))
        case "mindmap":
            return .flowchart(MindmapParser.parse(lines: body))
        case "gitgraph", "gitgraph:":
            return .flowchart(GitGraphParser.parse(header: header, lines: body))
        case "gantt":
            return .gantt(GanttParser.parse(lines: body))
        case "timeline":
            return .timeline(TimelineParser.parse(lines: body))
        case "journey":
            return .journey(JourneyParser.parse(lines: body))
        case "quadrantchart":
            return .quadrant(QuadrantParser.parse(lines: body))
        case "xychart-beta", "xychart":
            return .xyChart(XYChartParser.parse(header: header, lines: body))
        case "sankey-beta", "sankey":
            return .sankey(SankeyParser.parse(lines: body))
        case "block-beta", "block":
            return .block(BlockDiagramParser.parse(lines: body))
        case "requirementdiagram":
            return .flowchart(RequirementParser.parse(lines: body))
        case "c4context", "c4container", "c4component", "c4dynamic", "c4deployment":
            return .flowchart(C4Parser.parse(lines: body))
        case "architecture-beta", "architecture":
            return .flowchart(ArchitectureParser.parse(lines: body))
        default:
            return .unsupported(kind: keyword.isEmpty ? header : keyword)
        }
    }

    /// What to call a diagram, from its first keyword: "Class diagram", "Flowchart", ….
    public static func kindName(of source: String) -> String {
        let lines = stripFrontMatterAndDirectives(source.components(separatedBy: "\n"))
        let header = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let keyword = header.trimmingCharacters(in: .whitespaces).split(separator: " ").first?.lowercased() ?? ""
        switch keyword {
        case "statediagram", "statediagram-v2": return "State diagram"
        case "classdiagram", "classdiagram-v2": return "Class diagram"
        case "erdiagram": return "Entity relationship diagram"
        case "mindmap": return "Mind map"
        case "gitgraph", "gitgraph:": return "Git graph"
        case "gantt": return "Gantt chart"
        case "timeline": return "Timeline"
        case "journey": return "User journey"
        case "sequencediagram": return "Sequence diagram"
        case "pie": return "Pie chart"
        case "quadrantchart": return "Quadrant chart"
        case "xychart-beta", "xychart": return "XY chart"
        case "sankey-beta", "sankey": return "Sankey diagram"
        case "block-beta", "block": return "Block diagram"
        case "requirementdiagram": return "Requirement diagram"
        case "c4context", "c4container", "c4component", "c4dynamic", "c4deployment": return "C4 diagram"
        case "architecture-beta", "architecture": return "Architecture diagram"
        default: return "Flowchart"
        }
    }

    static func stripFrontMatterAndDirectives(_ lines: [String]) -> [String] {
        var out = lines
        if out.first?.trimmingCharacters(in: .whitespaces) == "---",
           let end = out.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            out.removeSubrange(0...end)
        }
        return out.filter {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("%%")
        }
    }

    /// Cleans a label: quotes, `<br>`, markdown-string backticks, simple HTML and entity codes.
    static func cleanLabel(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, s.first == "\"", s.last == "\"" { s = String(s.dropFirst().dropLast()) }
        if s.count >= 2, s.first == "`", s.last == "`" { s = String(s.dropFirst().dropLast()) }
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "\\n", with: "\n")
        s = s.replacingOccurrences(of: "</?[A-Za-z][^>]*>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "#quot;", with: "\"")
        s = s.replacingOccurrences(of: "#amp;", with: "&")
        s = s.replacingOccurrences(of: "#lt;", with: "<")
        s = s.replacingOccurrences(of: "#gt;", with: ">")
        s = s.replacingOccurrences(of: "#59;", with: ";")
        s = Entities.decode(s)
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Splits on `;` statement separators that aren't inside quotes or brackets.
    static func splitStatements(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var depth = 0
        var inQuote = false
        for ch in line {
            if ch == "\"" { inQuote.toggle() }
            if !inQuote {
                if "[({".contains(ch) { depth += 1 }
                if "])}".contains(ch) { depth = max(0, depth - 1) }
                if ch == ";", depth == 0 {
                    out.append(current)
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        out.append(current)
        return out
    }
}

// MARK: - Flowchart

struct FlowchartBuilder {
    var nodes: [FlowNode] = []
    var index: [String: Int] = [:]
    var edges: [FlowEdge] = []
    var subgraphs: [FlowSubgraph] = []
    var subgraphStack: [Int] = []
    var assigned: Set<String> = []

    mutating func touch(_ id: String, label: String? = nil, shape: NodeShape? = nil) {
        if let i = index[id] {
            if let label { nodes[i].label = label }
            if let shape { nodes[i].shape = shape }
        } else {
            index[id] = nodes.count
            nodes.append(FlowNode(id: id, label: label ?? id, shape: shape ?? .rectangle))
        }
        if let current = subgraphStack.last, !assigned.contains(id), subgraphs.allSatisfy({ $0.id != id }) {
            subgraphs[current].nodeIDs.append(id)
            assigned.insert(id)
        }
    }

    mutating func beginSubgraph(id: String, title: String) {
        let parent = subgraphStack.last.map { subgraphs[$0].id }
        subgraphs.append(FlowSubgraph(id: id, title: title, nodeIDs: [], parent: parent))
        subgraphStack.append(subgraphs.count - 1)
    }

    mutating func endSubgraph() {
        _ = subgraphStack.popLast()
    }

    /// Edges that point at a subgraph id are redirected to its first node so layout stays a node graph.
    func resolved(direction: FlowDirection) -> FlowchartDiagram {
        var e = edges
        var n = nodes
        // A repeated subgraph id keeps its first definition rather than crashing.
        let groupIDs = Dictionary(subgraphs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func representative(_ id: String) -> String {
            guard let g = groupIDs[id] else { return id }
            if let first = g.nodeIDs.first { return first }
            if let child = subgraphs.first(where: { $0.parent == id }) { return representative(child.id) }
            return id
        }
        for i in e.indices {
            e[i].from = representative(e[i].from)
            e[i].to = representative(e[i].to)
        }
        n.removeAll { groupIDs[$0.id] != nil && representative($0.id) != $0.id }
        return FlowchartDiagram(direction: direction, nodes: n, edges: e, subgraphs: subgraphs)
    }
}

enum FlowchartParser {
    static func parse(header: String, lines: [String]) -> FlowchartDiagram {
        let parts = header.split(separator: " ")
        var direction = parts.count > 1 ? Self.direction(String(parts[1])) : .topToBottom
        var builder = FlowchartBuilder()
        var statements: [String] = []
        // The header line itself may contain statements after the direction: `graph LR; A-->B`
        if let semi = header.firstIndex(of: ";") {
            statements += MermaidParser.splitStatements(String(header[header.index(after: semi)...]))
            if parts.count > 1 { direction = Self.direction(String(parts[1].prefix(while: { $0 != ";" }))) }
        }
        for line in lines { statements += MermaidParser.splitStatements(line) }

        for raw in statements {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let lower = line.lowercased()
            if lower == "end" { builder.endSubgraph(); continue }
            if lower.hasPrefix("subgraph") {
                let rest = line.dropFirst("subgraph".count).trimmingCharacters(in: .whitespaces)
                var id = rest
                var title = rest
                if let open = rest.firstIndex(of: "["), rest.hasSuffix("]") {
                    id = rest[..<open].trimmingCharacters(in: .whitespaces)
                    title = MermaidParser.cleanLabel(String(rest[rest.index(after: open)..<rest.index(before: rest.endIndex)]))
                } else {
                    title = MermaidParser.cleanLabel(rest)
                    id = rest.contains(" ") || rest.contains("\"") ? "subgraph_\(builder.subgraphs.count)" : rest
                }
                builder.beginSubgraph(id: id.isEmpty ? "subgraph_\(builder.subgraphs.count)" : id, title: title)
                continue
            }
            if ["classdef ", "class ", "style ", "linkstyle ", "click ", "direction ", "acctitle", "accdescr"]
                .contains(where: { lower.hasPrefix($0) }) {
                continue
            }
            var scanner = FlowScanner(Array(line))
            scanner.parseChain(into: &builder)
        }
        return builder.resolved(direction: direction)
    }

    static func direction(_ s: String) -> FlowDirection {
        switch s.uppercased() {
        case "LR": return .leftToRight
        case "RL": return .rightToLeft
        case "BT": return .bottomToTop
        default: return .topToBottom
        }
    }
}

struct FlowScanner {
    let c: [Character]
    var p = 0

    init(_ chars: [Character]) { c = chars }

    func at(_ i: Int) -> Character? { i < c.count ? c[i] : nil }
    mutating func skipSpaces() { while p < c.count, c[p] == " " || c[p] == "\t" { p += 1 } }
    func starts(_ s: String, at i: Int) -> Bool {
        var j = i
        for ch in s { guard j < c.count, c[j] == ch else { return false }; j += 1 }
        return true
    }

    mutating func parseChain(into builder: inout FlowchartBuilder) {
        var left = parseGroup(into: &builder)
        guard !left.isEmpty else { return }
        while true {
            skipSpaces()
            guard p < c.count, let edge = parseEdge() else { return }
            skipSpaces()
            let right = parseGroup(into: &builder)
            guard !right.isEmpty else { return }
            // `a & b & … --> c & d & …` multiplies, so a short line can ask for millions of edges.
            for a in left where builder.edges.count <= MermaidParser.maxEdges {
                for b in right {
                    builder.edges.append(FlowEdge(from: a, to: b, label: edge.label, stroke: edge.stroke,
                                                  startHead: edge.start, endHead: edge.end))
                }
            }
            left = right
        }
    }

    mutating func parseGroup(into builder: inout FlowchartBuilder) -> [String] {
        var ids: [String] = []
        while true {
            skipSpaces()
            guard let id = parseNode(into: &builder) else { break }
            ids.append(id)
            skipSpaces()
            if at(p) == "&" { p += 1; continue }
            break
        }
        return ids
    }

    static func isIDChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == "$" || ch == "'"
    }

    mutating func parseNode(into builder: inout FlowchartBuilder) -> String? {
        let start = p
        while p < c.count {
            let ch = c[p]
            if Self.isIDChar(ch) { p += 1; continue }
            // Allow single dashes inside ids (node-1) but not edge operators.
            if ch == "-", let n = at(p + 1), n.isLetter || n.isNumber, p > start { p += 1; continue }
            break
        }
        guard p > start else { return nil }
        var id = String(c[start..<p])
        id = id.trimmingCharacters(in: .whitespaces)
        var label: String?
        var shape: NodeShape?
        let shapes: [(String, String, NodeShape)] = [
            ("(((", ")))", .doubleCircle), ("((", "))", .circle), ("([", "])", .stadium), ("[[", "]]", .subroutine),
            ("[(", ")]", .cylinder), ("{{", "}}", .hexagon), ("[/", "/]", .parallelogram), ("[\\", "\\]", .parallelogramAlt),
            ("[/", "\\]", .trapezoid), ("[\\", "/]", .trapezoidAlt), ("[", "]", .rectangle), ("(", ")", .rounded),
            ("{", "}", .diamond), (">", "]", .asymmetric),
        ]
        for (open, close, s) in shapes where starts(open, at: p) {
            if let end = findClose(close, from: p + open.count) {
                label = MermaidParser.cleanLabel(String(c[(p + open.count)..<end]))
                shape = s
                p = end + close.count
                break
            }
        }
        // New-style `A@{ shape: circle, label: "x" }`: take the label, ignore the rest.
        if at(p) == "@", at(p + 1) == "{", let end = c[p...].firstIndex(of: "}") {
            let body = String(c[(p + 2)..<end])
            if let r = body.range(of: "label:") {
                label = MermaidParser.cleanLabel(String(body[r.upperBound...].split(separator: ",").first ?? ""))
            }
            p = end + 1
        }
        if starts(":::", at: p) {
            p += 3
            while p < c.count, Self.isIDChar(c[p]) || c[p] == "-" { p += 1 }
        }
        builder.touch(id, label: label, shape: shape)
        return id
    }

    func findClose(_ close: String, from start: Int) -> Int? {
        var i = start
        var inQuote = false
        while i < c.count {
            if c[i] == "\"" { inQuote.toggle() }
            if !inQuote, starts(close, at: i) {
                // Prefer the longest match for things like `[/text/]` vs `[/text\]`.
                return i
            }
            i += 1
        }
        return nil
    }

    struct EdgeSpec {
        var stroke: EdgeStroke
        var start: ArrowHead
        var end: ArrowHead
        var label: String?
    }

    mutating func parseEdge() -> EdgeSpec? {
        let save = p
        var startHead: ArrowHead = .none
        if at(p) == "<" { startHead = .arrow; p += 1 }
        else if let ch = at(p), ch == "x" || ch == "o", at(p + 1) == "-" || at(p + 1) == "=" {
            startHead = ch == "x" ? .cross : .circle; p += 1
        }
        guard let first = at(p) else { p = save; return nil }
        var stroke: EdgeStroke
        var label: String?

        if first == "~" {
            while at(p) == "~" { p += 1 }
            stroke = .invisible
        } else if first == "-" || first == "=" {
            stroke = first == "=" ? .thick : .solid
            var run = 0
            while at(p) == first { run += 1; p += 1 }
            if first == "-", at(p) == "." {
                stroke = .dotted
                while at(p) == "." { p += 1 }
                if at(p) == " " || (at(p).map { !"-.>xo".contains($0) } ?? false) {
                    // `-. text .->`
                    if let end = findDottedLabelEnd(from: p) {
                        label = MermaidParser.cleanLabel(String(c[p..<end]))
                        p = end + 1  // skip the '.'
                    }
                }
                while at(p) == "-" { p += 1 }
            } else if run == 2, let n = at(p), !"->xo=.".contains(n) || (n == "x" || n == "o") && at(p + 1) != " " && at(p + 1) != nil && at(p + 1) != "|" {
                // Labelled: `-- text -->` / `== text ==>`
                let marker = String(repeating: first, count: 2)
                if let end = findLabelEnd(marker, from: p) {
                    label = MermaidParser.cleanLabel(String(c[p..<end]))
                    p = end
                    while at(p) == first { p += 1 }
                }
            } else if run < 2, at(p) != ">" {
                p = save
                return nil
            }
        } else {
            p = save
            return nil
        }

        var endHead: ArrowHead = .none
        if at(p) == ">" { endHead = .arrow; p += 1 }
        else if let ch = at(p), ch == "x" || ch == "o", at(p + 1) == nil || at(p + 1) == " " || at(p + 1) == "|" {
            endHead = ch == "x" ? .cross : .circle; p += 1
        }
        skipSpaces()
        if at(p) == "|", let end = c[(p + 1)...].firstIndex(of: "|") {
            label = MermaidParser.cleanLabel(String(c[(p + 1)..<end]))
            p = end + 1
        }
        return EdgeSpec(stroke: stroke, start: startHead, end: endHead, label: label)
    }

    func findLabelEnd(_ marker: String, from start: Int) -> Int? {
        var i = start
        while i < c.count {
            if starts(marker, at: i), i > start { return i }
            i += 1
        }
        return nil
    }

    func findDottedLabelEnd(from start: Int) -> Int? {
        var i = start
        while i < c.count {
            if c[i] == ".", at(i + 1) == "-" { return i }
            i += 1
        }
        return nil
    }
}

// MARK: - State diagram (rendered as a flowchart)

enum StateDiagramParser {
    static func parse(lines: [String]) -> FlowchartDiagram {
        var builder = FlowchartBuilder()
        var direction: FlowDirection = .topToBottom
        var startCount = 0
        var endCount = 0
        var scopeStarts: [String: String] = [:]
        var scopeEnds: [String: String] = [:]
        var inNote = false

        func scopeKey() -> String { builder.subgraphStack.last.map { builder.subgraphs[$0].id } ?? "" }

        func resolve(_ token: String, asSource: Bool) -> String {
            let t = token.trimmingCharacters(in: .whitespaces)
            if t == "[*]" {
                let key = scopeKey()
                if asSource {
                    if let id = scopeStarts[key] { return id }
                    startCount += 1
                    let id = "__start\(startCount)"
                    scopeStarts[key] = id
                    builder.touch(id, label: "", shape: .startState)
                    return id
                } else {
                    if let id = scopeEnds[key] { return id }
                    endCount += 1
                    let id = "__end\(endCount)"
                    scopeEnds[key] = id
                    builder.touch(id, label: "", shape: .endState)
                    return id
                }
            }
            builder.touch(t, shape: builder.index[t] == nil ? .rounded : nil)
            return t
        }

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if inNote { if lower.hasPrefix("end note") { inNote = false }; continue }
            if line.isEmpty || line == "--" { continue }
            if lower.hasPrefix("note ") {
                if !line.contains(":") { inNote = true }
                continue
            }
            if lower.hasPrefix("direction ") {
                direction = FlowchartParser.direction(String(line.dropFirst(10)))
                continue
            }
            if lower.hasPrefix("classdef") || lower.hasPrefix("class ") || lower.hasPrefix("style ") { continue }
            if line == "}" { builder.endSubgraph(); continue }
            if lower.hasPrefix("state ") {
                var rest = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                let opensScope = rest.hasSuffix("{")
                if opensScope { rest = rest.dropLast().trimmingCharacters(in: .whitespaces) }
                var id = rest
                var label: String?
                if rest.hasPrefix("\""), let asRange = rest.range(of: " as ") {
                    label = MermaidParser.cleanLabel(String(rest[..<asRange.lowerBound]))
                    id = rest[asRange.upperBound...].trimmingCharacters(in: .whitespaces)
                } else if let asRange = rest.range(of: " as ") {
                    label = MermaidParser.cleanLabel(String(rest[asRange.upperBound...]))
                    id = rest[..<asRange.lowerBound].trimmingCharacters(in: .whitespaces)
                }
                var shape: NodeShape = .rounded
                if id.hasSuffix("<<choice>>") { shape = .diamond; id = id.replacingOccurrences(of: "<<choice>>", with: "").trimmingCharacters(in: .whitespaces); label = "" }
                if id.hasSuffix("<<fork>>") || id.hasSuffix("<<join>>") {
                    shape = .forkBar
                    id = id.replacingOccurrences(of: "<<fork>>", with: "").replacingOccurrences(of: "<<join>>", with: "").trimmingCharacters(in: .whitespaces)
                    label = ""
                }
                if opensScope {
                    builder.beginSubgraph(id: id, title: label ?? id)
                } else {
                    builder.touch(id, label: label, shape: shape)
                }
                continue
            }
            if let arrow = line.range(of: "-->") {
                let lhs = String(line[..<arrow.lowerBound])
                var rhs = String(line[arrow.upperBound...])
                var label: String?
                if let colon = rhs.firstIndex(of: ":") {
                    label = MermaidParser.cleanLabel(String(rhs[rhs.index(after: colon)...]))
                    rhs = String(rhs[..<colon])
                }
                let from = resolve(lhs, asSource: true)
                let to = resolve(rhs, asSource: false)
                builder.edges.append(FlowEdge(from: from, to: to, label: label?.isEmpty == true ? nil : label,
                                              stroke: .solid, startHead: .none, endHead: .arrow))
                continue
            }
            if let colon = line.firstIndex(of: ":") {
                let id = line[..<colon].trimmingCharacters(in: .whitespaces)
                let desc = MermaidParser.cleanLabel(String(line[line.index(after: colon)...]))
                builder.touch(id, shape: builder.index[id] == nil ? .rounded : nil)
                if let i = builder.index[id] {
                    let current = builder.nodes[i].label
                    builder.nodes[i].label = current == id ? "\(id)\n\(desc)" : "\(current)\n\(desc)"
                }
                continue
            }
            if !line.contains(" ") { builder.touch(line, shape: builder.index[line] == nil ? .rounded : nil) }
        }
        return builder.resolved(direction: direction)
    }
}

// MARK: - Sequence diagram

enum SequenceParser {
    private static let messageRegex = try! NSRegularExpression(
        pattern: #"^\s*([^\s:<>+\-][^:<>]*?)\s*(<<-->>|<<->>|-->>|->>|--x|-x|--\)|-\)|-->|->)\s*[+-]?\s*([^:]+?)\s*:\s*(.*)$"#
    )

    static func parse(lines: [String]) -> SequenceDiagram {
        var participants: [SequenceParticipant] = []
        var known: Set<String> = []
        var events: [SequenceEvent] = []
        var autonumber = false
        var blockKinds: [String] = []

        func ensure(_ id: String) {
            guard !known.contains(id) else { return }
            known.insert(id)
            participants.append(SequenceParticipant(id: id, label: id, isActor: false))
        }

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let lower = line.lowercased()
            let firstWord = lower.split(separator: " ").first.map(String.init) ?? ""

            switch firstWord {
            case "participant", "actor":
                let rest = line.dropFirst(firstWord.count).trimmingCharacters(in: .whitespaces)
                var id = rest
                var label = rest
                if let asRange = rest.range(of: " as ") {
                    id = rest[..<asRange.lowerBound].trimmingCharacters(in: .whitespaces)
                    label = MermaidParser.cleanLabel(String(rest[asRange.upperBound...]))
                }
                if let i = participants.firstIndex(where: { $0.id == id }) {
                    participants[i].label = label
                    participants[i].isActor = firstWord == "actor"
                } else {
                    known.insert(id)
                    participants.append(SequenceParticipant(id: id, label: MermaidParser.cleanLabel(label), isActor: firstWord == "actor"))
                }
                continue
            case "autonumber":
                autonumber = true
                continue
            case "activate", "deactivate", "title", "box", "create", "destroy", "link", "links", "accTitle", "accdescr":
                continue
            case "loop", "alt", "opt", "par", "critical", "break", "rect":
                let label = MermaidParser.cleanLabel(String(line.dropFirst(firstWord.count)))
                blockKinds.append(firstWord)
                events.append(.blockStart(kind: firstWord, label: firstWord == "rect" ? "" : label))
                continue
            case "else", "and", "option":
                events.append(.blockDivider(kind: firstWord, label: MermaidParser.cleanLabel(String(line.dropFirst(firstWord.count)))))
                continue
            case "end":
                if !blockKinds.isEmpty { blockKinds.removeLast(); events.append(.blockEnd) }
                continue
            case "note":
                guard let colon = line.firstIndex(of: ":") else { continue }
                let spec = line[..<colon].lowercased()
                let text = MermaidParser.cleanLabel(String(line[line.index(after: colon)...]))
                let placement: NotePlacement
                var target: Substring
                if let r = spec.range(of: "left of") { placement = .leftOf; target = spec[r.upperBound...] }
                else if let r = spec.range(of: "right of") { placement = .rightOf; target = spec[r.upperBound...] }
                else if let r = spec.range(of: "over") { placement = .over; target = spec[r.upperBound...] }
                else { continue }
                // Recover original-case ids from the source line.
                let original = String(line[..<colon])
                let offset = spec.distance(from: spec.startIndex, to: target.startIndex)
                target = Substring(String(original.dropFirst(offset)))
                let ids = target.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                ids.forEach(ensure)
                events.append(.note(placement: placement, participants: ids, text: text))
                continue
            default:
                break
            }

            let ns = line as NSString
            if let m = messageRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let from = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let op = ns.substring(with: m.range(at: 2))
                let to = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
                let text = MermaidParser.cleanLabel(ns.substring(with: m.range(at: 4)))
                ensure(from)
                ensure(to)
                let dashed = op.hasPrefix("--") || op.hasPrefix("<<--")
                let arrow: SequenceArrow
                if op.hasSuffix("x") { arrow = .cross }
                else if op.hasSuffix(")") { arrow = .async }
                else if op.hasSuffix(">>") { arrow = .filled }
                else { arrow = .open }
                events.append(.message(from: from, to: to, text: text, line: dashed ? .dashed : .solid, arrow: arrow))
            }
        }
        while !blockKinds.isEmpty { blockKinds.removeLast(); events.append(.blockEnd) }
        return SequenceDiagram(participants: participants, events: events, autonumber: autonumber)
    }
}

// MARK: - Pie

enum PieParser {
    static func parse(header: String, lines: [String]) -> PieDiagram {
        var title: String?
        let showData = header.lowercased().contains("showdata")
        if let r = header.range(of: "title ", options: .caseInsensitive) {
            title = String(header[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        var slices: [PieSlice] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("title ") {
                title = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let colon = line.lastIndex(of: ":"),
                  let value = Double(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) else { continue }
            let label = MermaidParser.cleanLabel(String(line[..<colon]))
            slices.append(PieSlice(label: label, value: value))
        }
        return PieDiagram(title: title, showData: showData, slices: slices)
    }
}
