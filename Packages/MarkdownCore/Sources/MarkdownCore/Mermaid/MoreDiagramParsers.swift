import Foundation

// Class, ER, mind map and git diagrams are drawn as flowcharts of labelled boxes; Gantt charts,
// timelines and user journeys have models of their own. Every parser caps how much it reads, so
// a hostile diagram can't make layout explode.

private let maxStatements = 2_000

private func trimmed(_ s: some StringProtocol) -> String {
    s.trimmingCharacters(in: .whitespaces)
}

private func unquote(_ s: String) -> String {
    let t = trimmed(s)
    if t.count >= 2, t.first == "\"", t.last == "\"" { return String(t.dropFirst().dropLast()) }
    return t
}

/// A rule under a box's title, about as wide as the widest line.
private func rule(for lines: [String]) -> String {
    String(repeating: "─", count: min(max(lines.map(\.count).max() ?? 4, 4), 24))
}

// MARK: - Class diagrams

enum ClassDiagramParser {
    private struct ClassInfo {
        var label: String
        var annotation: String?
        var members: [String] = []
    }

    // `A "1" <|-- "many" B : label`
    private static let relation = try! NSRegularExpression(pattern:
        #"^([^\s"]+)\s*(?:"([^"]*)"\s*)?(<\|--|<\|\.\.|\*--|o--|<--|<\.\.|--\|>|\.\.\|>|--\*|--o|-->|\.\.>|--|\.\.)\s*(?:"([^"]*)"\s*)?([^\s":]+)\s*(?::\s*(.*))?$"#)

    static func parse(lines: [String]) -> FlowchartDiagram {
        var direction: FlowDirection = .topToBottom
        var order: [String] = []
        var classes: [String: ClassInfo] = [:]
        var edges: [FlowEdge] = []
        var openClass: String?

        func ensure(_ raw: String) -> String {
            var name = trimmed(raw)
            var label: String?
            if let open = name.firstIndex(of: "["), name.hasSuffix("]") {
                label = unquote(String(name[name.index(after: open)..<name.index(before: name.endIndex)]))
                name = String(name[..<open])
            }
            if let styled = name.range(of: ":::") { name = String(name[..<styled.lowerBound]) }
            let id = name.replacingOccurrences(of: "`", with: "")
            let display = id.replacingOccurrences(of: "~", with: "<", options: [], range: id.range(of: "~"))
                .replacingOccurrences(of: "~", with: ">")
            if classes[id] == nil {
                classes[id] = ClassInfo(label: label ?? display)
                order.append(id)
            } else if let label {
                classes[id]?.label = label
            }
            return id
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if let current = openClass {
                if line == "}" { openClass = nil; continue }
                if line.hasPrefix("<<"), line.hasSuffix(">>") {
                    classes[current]?.annotation = String(line.dropFirst(2).dropLast(2))
                } else {
                    classes[current]?.members.append(line)
                }
                continue
            }
            let lower = line.lowercased()
            if lower.hasPrefix("direction ") {
                direction = FlowchartParser.direction(trimmed(line.dropFirst("direction ".count)))
                continue
            }
            if lower.hasPrefix("note") || lower.hasPrefix("style ") || lower.hasPrefix("classdef ")
                || lower.hasPrefix("cssclass ") || lower.hasPrefix("click ") || lower.hasPrefix("link ")
                || lower.hasPrefix("callback ") || lower.hasPrefix("namespace ") || line == "}" {
                continue
            }
            if lower.hasPrefix("class ") {
                var rest = trimmed(line.dropFirst("class ".count))
                let opensBody = rest.hasSuffix("{")
                if opensBody { rest = trimmed(rest.dropLast()) }
                let id = ensure(rest)
                if opensBody { openClass = id }
                continue
            }
            if line.hasPrefix("<<"), let close = line.range(of: ">>") {
                let id = ensure(String(line[close.upperBound...]))
                classes[id]?.annotation = String(line[line.index(line.startIndex, offsetBy: 2)..<close.lowerBound])
                continue
            }
            let ns = line as NSString
            if let m = relation.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                func group(_ i: Int) -> String? {
                    m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
                }
                let from = ensure(group(1)!)
                let to = ensure(group(5)!)
                let arrow = group(3)!
                func head(_ marker: Character?, arrowLike: Bool) -> ArrowHead {
                    if marker == "*" || marker == "o" { return .circle }
                    return arrowLike ? .arrow : .none
                }
                let startHead = head(arrow.first, arrowLike: arrow.hasPrefix("<"))
                let endHead = head(arrow.last, arrowLike: arrow.hasSuffix(">"))
                var parts = [group(2), group(6).map(MermaidParser.cleanLabel), group(4)].compactMap { $0 }
                parts.removeAll(where: \.isEmpty)
                edges.append(FlowEdge(from: from, to: to, label: parts.isEmpty ? nil : parts.joined(separator: " · "),
                                      stroke: arrow.contains("..") ? .dotted : .solid,
                                      startHead: startHead, endHead: endHead))
                continue
            }
            // `Name : +member` or `Name : <<interface>>`
            if let colon = line.firstIndex(of: ":"), !line[..<colon].contains(" ") || line[..<colon].hasSuffix(" ") {
                let id = ensure(String(line[..<colon]))
                let member = trimmed(line[line.index(after: colon)...])
                if member.hasPrefix("<<"), member.hasSuffix(">>") {
                    classes[id]?.annotation = String(member.dropFirst(2).dropLast(2))
                } else if !member.isEmpty {
                    classes[id]?.members.append(member)
                }
                continue
            }
            if !line.contains(" ") { _ = ensure(line) }
        }

        let nodes = order.prefix(500).map { id -> FlowNode in
            let info = classes[id]!
            var lines: [String] = []
            if let annotation = info.annotation { lines.append("«\(annotation)»") }
            lines.append(info.label)
            let members = info.members.prefix(40).map { $0.replacingOccurrences(of: "~", with: "") }
            if !members.isEmpty { lines += [rule(for: Array(members) + [info.label])] + members }
            return FlowNode(id: id, label: lines.joined(separator: "\n"), shape: .rectangle)
        }
        let kept = Set(nodes.map(\.id))
        return FlowchartDiagram(direction: direction, nodes: Array(nodes),
                                edges: edges.filter { kept.contains($0.from) && kept.contains($0.to) },
                                subgraphs: [])
    }
}

// MARK: - Entity relationship diagrams

enum ERDiagramParser {
    // `CUSTOMER ||--o{ ORDER : places`
    private static let relation = try! NSRegularExpression(pattern:
        #"^("[^"]+"|[\w\-]+)\s*([|}][|o]|[|o][|o])(--|\.\.)([|o][|{]|[|o][|o])\s*("[^"]+"|[\w\-]+)\s*:\s*(.+)$"#)

    static func cardinality(_ marker: String) -> String {
        switch Set(marker) {
        case ["|"]: "1"
        case ["|", "o"]: "0..1"
        case ["}", "o"], ["{", "o"]: "0..*"
        case ["}", "|"], ["{", "|"]: "1..*"
        default: ""
        }
    }

    static func parse(lines: [String]) -> FlowchartDiagram {
        var direction: FlowDirection = .topToBottom
        var order: [String] = []
        var labels: [String: String] = [:]
        var attributes: [String: [String]] = [:]
        var edges: [FlowEdge] = []
        var openEntity: String?

        func ensure(_ raw: String) -> String {
            var name = unquote(raw)
            var alias: String?
            if let open = name.firstIndex(of: "["), name.hasSuffix("]") {
                alias = unquote(String(name[name.index(after: open)..<name.index(before: name.endIndex)]))
                name = trimmed(name[..<open])
            }
            if labels[name] == nil { order.append(name); labels[name] = name }
            if let alias { labels[name] = alias }
            return name
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if let entity = openEntity {
                if line == "}" { openEntity = nil; continue }
                // `type name PK, FK "comment"`: keep type, name and keys.
                let words = line.split(separator: " ", omittingEmptySubsequences: true)
                let comment = line.firstIndex(of: "\"").map { String(line[$0...]) }
                var text = words.prefix(2).joined(separator: " ")
                let keys = words.dropFirst(2).prefix(while: { !$0.hasPrefix("\"") }).joined(separator: " ")
                if !keys.isEmpty { text += "  " + keys }
                if let comment { text += "  " + unquote(comment) }
                attributes[entity, default: []].append(text)
                continue
            }
            if line.lowercased().hasPrefix("direction ") {
                direction = FlowchartParser.direction(trimmed(line.dropFirst("direction ".count)))
                continue
            }
            if line.hasSuffix("{") {
                openEntity = ensure(String(line.dropLast()))
                continue
            }
            let ns = line as NSString
            if let m = relation.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let from = ensure(ns.substring(with: m.range(at: 1)))
                let to = ensure(ns.substring(with: m.range(at: 5)))
                let label = MermaidParser.cleanLabel(ns.substring(with: m.range(at: 6)))
                let cards = "\(cardinality(ns.substring(with: m.range(at: 2)))) : \(cardinality(ns.substring(with: m.range(at: 4))))"
                edges.append(FlowEdge(from: from, to: to, label: label.isEmpty ? cards : "\(label)\n\(cards)",
                                      stroke: ns.substring(with: m.range(at: 3)) == ".." ? .dotted : .solid,
                                      startHead: .none, endHead: .none))
                continue
            }
            if !line.contains(" ") || line.hasPrefix("\"") { _ = ensure(line) }
        }

        let nodes = order.prefix(500).map { id -> FlowNode in
            let title = labels[id] ?? id
            let attrs = Array((attributes[id] ?? []).prefix(40))
            let text = attrs.isEmpty ? title : ([title, rule(for: attrs + [title])] + attrs).joined(separator: "\n")
            return FlowNode(id: id, label: text, shape: .rectangle)
        }
        let kept = Set(nodes.map(\.id))
        return FlowchartDiagram(direction: direction, nodes: Array(nodes),
                                edges: edges.filter { kept.contains($0.from) && kept.contains($0.to) },
                                subgraphs: [])
    }
}

// MARK: - Mind maps

enum MindmapParser {
    /// `id((text))`, `id[text]`, `id(text)`, `id))text((`, `id)text(`, `id{{text}}` or plain text.
    static func node(_ raw: String) -> (label: String, shape: NodeShape) {
        let forms: [(String, String, NodeShape)] = [
            ("((", "))", .circle), ("))", "((", .hexagon), ("{{", "}}", .hexagon),
            ("[", "]", .rectangle), ("(", ")", .rounded), (")", "(", .stadium),
        ]
        for (open, close, shape) in forms {
            if let o = raw.range(of: open), raw.hasSuffix(close), o.upperBound <= raw.index(raw.endIndex, offsetBy: -close.count) {
                let inner = raw[o.upperBound..<raw.index(raw.endIndex, offsetBy: -close.count)]
                return (MermaidParser.cleanLabel(String(inner)), shape)
            }
        }
        return (MermaidParser.cleanLabel(raw), .rounded)
    }

    static func parse(lines: [String]) -> FlowchartDiagram {
        var nodes: [FlowNode] = []
        var edges: [FlowEdge] = []
        var stack: [(indent: Int, id: String)] = []
        for raw in lines.prefix(maxStatements) {
            let text = trimmed(raw)
            if text.isEmpty || text.hasPrefix("%%") || text.hasPrefix("::icon") || text.hasPrefix(":::") { continue }
            let indent = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let (label, shape) = node(text)
            let id = "m\(nodes.count)"
            nodes.append(FlowNode(id: id, label: label, shape: nodes.isEmpty ? .circle : shape))
            while let last = stack.last, last.indent >= indent { stack.removeLast() }
            if let parent = stack.last ?? (nodes.count > 1 ? (0, "m0") : nil) {
                edges.append(FlowEdge(from: parent.id, to: id, label: nil, stroke: .solid, startHead: .none, endHead: .none))
            }
            stack.append((indent, id))
            if nodes.count >= 500 { break }
        }
        return FlowchartDiagram(direction: .leftToRight, nodes: nodes, edges: edges, subgraphs: [])
    }
}

// MARK: - Git graphs

enum GitGraphParser {
    /// `key: "value"` pairs after a command.
    static func options(_ text: Substring) -> [String: String] {
        var out: [String: String] = [:]
        let pattern = try! NSRegularExpression(pattern: #"(\w+)\s*:\s*("[^"]*"|\S+)"#)
        let s = String(text)
        let ns = s as NSString
        for m in pattern.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out[ns.substring(with: m.range(at: 1)).lowercased()] = unquote(ns.substring(with: m.range(at: 2)))
        }
        return out
    }

    static func parse(header: String, lines: [String]) -> FlowchartDiagram {
        var direction: FlowDirection = .leftToRight
        let h = header.uppercased()
        if h.contains("TB") { direction = .topToBottom } else if h.contains("BT") { direction = .bottomToTop }
        var nodes: [FlowNode] = []
        var edges: [FlowEdge] = []
        var heads: [String: String] = [:]     // branch → its latest commit
        var branchOrder = ["main"]
        var members: [String: [String]] = ["main": []]
        var commitByID: [String: String] = [:]
        var current = "main"

        func addCommit(_ opts: [String: String], parents: [(String, EdgeStroke)], shape: NodeShape = .circle) {
            let node = "g\(nodes.count)"
            var label = opts["id"] ?? ""
            if let tag = opts["tag"] { label = label.isEmpty ? tag : "\(label)\n\(tag)" }
            let type = opts["type"]?.uppercased()
            nodes.append(FlowNode(id: node, label: label, shape: type == "HIGHLIGHT" ? .rectangle
                                                              : type == "REVERSE" ? .doubleCircle : shape))
            for (parent, stroke) in parents {
                edges.append(FlowEdge(from: parent, to: node, label: nil, stroke: stroke, startHead: .none, endHead: .arrow))
            }
            if let id = opts["id"] { commitByID[id] = node }
            heads[current] = node
            members[current, default: []].append(node)
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            guard let word = line.split(separator: " ").first?.lowercased() else { continue }
            let rest = line.dropFirst(word.count)
            switch word {
            case "commit":
                addCommit(options(rest), parents: heads[current].map { [($0, .solid)] } ?? [])
            case "branch":
                let name = trimmed(rest.split(separator: " ").first ?? "")
                guard !name.isEmpty, members[name] == nil else { continue }
                members[name] = []
                branchOrder.append(name)
                if let head = heads[current] { heads[name] = head }
                current = name
            case "checkout", "switch":
                let name = trimmed(rest)
                if members[name] != nil { current = name }
            case "merge":
                let parts = rest.split(separator: " ", maxSplits: 1)
                guard let source = parts.first.map(String.init), let sourceHead = heads[source] else { continue }
                var opts = parts.count > 1 ? options(parts[1]) : [:]
                if opts["id"] == nil, opts["tag"] == nil { opts["id"] = "" }
                var parents: [(String, EdgeStroke)] = []
                if let head = heads[current] { parents.append((head, .solid)) }
                parents.append((sourceHead, .solid))
                addCommit(opts, parents: parents, shape: .doubleCircle)
            case "cherry-pick":
                let opts = options(rest)
                let picked = opts["id"].flatMap { commitByID[$0] }
                var parents: [(String, EdgeStroke)] = heads[current].map { [($0, .solid)] } ?? []
                if let picked { parents.append((picked, .dotted)) }
                addCommit(["id": opts["id"].map { "↺ \($0)" } ?? "↺"], parents: parents)
            default:
                continue
            }
            if nodes.count >= 500 { break }
        }
        // Side branches get a labelled box; the first branch is the trunk the others leave and rejoin.
        let subgraphs = branchOrder.dropFirst().compactMap { name -> FlowSubgraph? in
            guard let ids = members[name], !ids.isEmpty else { return nil }
            return FlowSubgraph(id: "branch_\(name)", title: name, nodeIDs: ids, parent: nil)
        }
        return FlowchartDiagram(direction: direction, nodes: nodes, edges: edges, subgraphs: subgraphs)
    }
}

// MARK: - Gantt charts

enum GanttParser {
    /// Mermaid (Day.js) date tokens → `DateFormatter` ones.
    static func formatter(for format: String) -> DateFormatter {
        var f = format
        for (from, to) in [("YYYY", "yyyy"), ("YY", "yy"), ("DD", "dd"), ("Do", "d"), ("A", "a")] {
            f = f.replacingOccurrences(of: from, with: to)
        }
        if !f.contains("dd") { f = f.replacingOccurrences(of: "D", with: "d") }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = f
        return formatter
    }

    static func duration(_ text: String) -> TimeInterval? {
        let t = trimmed(text)
        guard let unitStart = t.firstIndex(where: { $0.isLetter }), let value = Double(t[..<unitStart]) else { return nil }
        let unit: TimeInterval
        switch t[unitStart...] {
        case "ms": unit = 0.001
        case "s": unit = 1
        case "m", "min": unit = 60
        case "h": unit = 3600
        case "d": unit = 86_400
        case "w": unit = 7 * 86_400
        case "M": unit = 30 * 86_400
        case "y": unit = 365 * 86_400
        default: return nil
        }
        return min(max(value * unit, 0), 100 * 365 * 86_400)
    }

    static func parse(lines: [String]) -> GanttDiagram {
        var title: String?
        var dateFormat = "YYYY-MM-DD"
        var formatter = formatter(for: dateFormat)
        var sections: [GanttSection] = []
        var ends: [String: Date] = [:]
        var starts: [String: Date] = [:]
        var previousEnd: Date?
        var count = 0
        let calendar = Calendar(identifier: .gregorian)

        func date(_ text: String) -> Date? {
            let t = trimmed(text)
            if dateFormat == "X", let seconds = Double(t) { return Date(timeIntervalSince1970: seconds) }
            if dateFormat == "x", let ms = Double(t) { return Date(timeIntervalSince1970: ms / 1000) }
            return formatter.date(from: t)
        }

        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("title ") { title = trimmed(line.dropFirst(6)); continue }
            if lower.hasPrefix("dateformat ") {
                dateFormat = trimmed(line.dropFirst("dateformat ".count))
                formatter = Self.formatter(for: dateFormat)
                continue
            }
            if lower.hasPrefix("section ") {
                sections.append(GanttSection(name: trimmed(line.dropFirst(8)), tasks: []))
                continue
            }
            if ["axisformat", "tickinterval", "excludes", "includes", "todaymarker", "weekday", "inclusiveenddates",
                "topaxis", "displaymode", "acctitle", "accdescr", "click"].contains(where: { lower.hasPrefix($0) }) {
                continue
            }
            guard let colon = line.firstIndex(of: ":"), count < 500 else { continue }
            let name = trimmed(line[..<colon])
            var items = line[line.index(after: colon)...].split(separator: ",").map { trimmed($0) }
            var task = GanttTask(name: name, start: .distantPast, end: .distantPast)
            while let first = items.first, ["done", "active", "crit", "milestone"].contains(first) {
                switch first {
                case "done": task.isDone = true
                case "active": task.isActive = true
                case "crit": task.isCritical = true
                default: task.isMilestone = true
                }
                items.removeFirst()
            }
            var id: String?
            if items.count >= 3 { id = items.removeFirst() }
            let startText: String? = items.count >= 2 ? items.removeFirst() : nil
            let endText = items.first ?? ""

            var start = previousEnd ?? calendar.startOfDay(for: Date())
            if let startText {
                if startText.hasPrefix("after ") {
                    let refs = startText.dropFirst(6).split(separator: " ").compactMap { ends[String($0)] }
                    if let latest = refs.max() { start = latest }
                } else if let d = date(startText) {
                    start = d
                }
            }
            var end = start
            if endText.hasPrefix("until "), let target = starts[trimmed(endText.dropFirst(6))] {
                end = target
            } else if let d = duration(endText) {
                end = start.addingTimeInterval(d)
            } else if let d = date(endText) {
                end = d
            }
            if end < start { end = start }
            task.start = start
            task.end = end
            if let id { ends[id] = end; starts[id] = start }
            previousEnd = end
            if sections.isEmpty { sections.append(GanttSection(name: "", tasks: [])) }
            sections[sections.count - 1].tasks.append(task)
            count += 1
        }
        let showsTime = dateFormat.contains("H") || dateFormat.contains("h") || dateFormat.contains("m") && dateFormat.contains(":")
        return GanttDiagram(title: title, sections: sections.filter { !$0.tasks.isEmpty }, showsTime: showsTime)
    }
}

// MARK: - Timelines

enum TimelineParser {
    static func parse(lines: [String]) -> TimelineDiagram {
        var title: String?
        var sections: [TimelineSection] = []
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("title ") { title = trimmed(line.dropFirst(6)); continue }
            if lower.hasPrefix("section ") {
                sections.append(TimelineSection(name: trimmed(line.dropFirst(8)), periods: []))
                continue
            }
            let parts = line.split(separator: ":", omittingEmptySubsequences: false).map { MermaidParser.cleanLabel(String($0)) }
            if sections.isEmpty { sections.append(TimelineSection(name: nil, periods: [])) }
            if line.hasPrefix(":") {
                // More events for the period above.
                guard !sections[sections.count - 1].periods.isEmpty else { continue }
                let last = sections[sections.count - 1].periods.count - 1
                sections[sections.count - 1].periods[last].events += parts.dropFirst().filter { !$0.isEmpty }
            } else if sections.map(\.periods.count).reduce(0, +) < 500 {
                sections[sections.count - 1].periods.append(
                    TimelinePeriod(label: parts[0], events: parts.dropFirst().filter { !$0.isEmpty }))
            }
        }
        return TimelineDiagram(title: title, sections: sections.filter { !$0.periods.isEmpty })
    }
}

// MARK: - User journeys

enum JourneyParser {
    static func parse(lines: [String]) -> JourneyDiagram {
        var title: String?
        var sections: [JourneySection] = []
        var count = 0
        for raw in lines.prefix(maxStatements) {
            let line = trimmed(raw)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("title ") { title = trimmed(line.dropFirst(6)); continue }
            if lower.hasPrefix("section ") {
                sections.append(JourneySection(name: trimmed(line.dropFirst(8)), tasks: []))
                continue
            }
            let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map { trimmed($0) }
            guard parts.count >= 2, let score = Int(parts[1]), count < 500 else { continue }
            let actors = parts.count > 2 ? parts[2].split(separator: ",").map { trimmed($0) }.filter { !$0.isEmpty } : []
            if sections.isEmpty { sections.append(JourneySection(name: "", tasks: [])) }
            sections[sections.count - 1].tasks.append(
                JourneyTask(name: MermaidParser.cleanLabel(parts[0]), score: min(max(score, 1), 5), actors: actors))
            count += 1
        }
        return JourneyDiagram(title: title, sections: sections.filter { !$0.tasks.isEmpty })
    }
}
