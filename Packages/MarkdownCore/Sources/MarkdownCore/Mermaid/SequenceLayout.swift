import CoreGraphics
import Foundation

/// Positions for every part of a sequence diagram: participants, lifelines, messages, notes and blocks.
public struct SequenceLayout: Sendable {
    public struct Participant: Sendable {
        public var label: DiagramLabel
        public var isActor: Bool
        public var topFrame: CGRect
        public var bottomFrame: CGRect
        public var lifelineX: CGFloat
    }

    public struct Message: Sendable {
        public var from: CGPoint
        public var to: CGPoint
        public var isSelf: Bool
        public var line: SequenceLineStyle
        public var arrow: SequenceArrow
        public var label: DiagramLabel
        public var number: Int?
    }

    public struct Note: Sendable {
        public var frame: CGRect
        public var label: DiagramLabel
    }

    public struct Block: Sendable {
        public var frame: CGRect
        public var kind: String
        public var label: DiagramLabel
        public var dividers: [(y: CGFloat, label: DiagramLabel)]
    }

    public var size: CGSize
    public var participants: [Participant]
    public var messages: [Message]
    public var notes: [Note]
    public var blocks: [Block]
    public var lifelineTop: CGFloat
    public var lifelineBottom: CGFloat

    /// Lays out `diagram`, measuring labels with `measurer`.
    public static func make(_ diagram: SequenceDiagram, measurer: TextMeasurer = TextMeasurer()) -> SequenceLayout {
        let margin: CGFloat = 16
        let parts = diagram.participants
        guard !parts.isEmpty else {
            return SequenceLayout(size: CGSize(width: 120, height: 40), participants: [], messages: [], notes: [],
                                  blocks: [], lifelineTop: 0, lifelineBottom: 0)
        }
        var column: [String: Int] = [:]
        for (i, p) in parts.enumerated() { column[p.id] = i }

        let labelLines = parts.map { measurer.wrap($0.label, maxWidth: 150) }
        let labelSizes = labelLines.map { measurer.size(of: $0) }
        let boxWidths = labelSizes.map { max($0.width + 28, 90) }
        let boxHeight = (labelSizes.map(\.height).max() ?? measurer.lineHeight) + 22
        let actorExtra: CGFloat = parts.contains(where: \.isActor) ? 34 : 0

        // Minimum gap between adjacent lifelines.
        var gaps: [CGFloat] = (0..<max(0, parts.count - 1)).map { (i: Int) -> CGFloat in
            let pair: CGFloat = boxWidths[i] + boxWidths[i + 1]
            return pair / 2 + 36
        }
        var selfSpace = Array(repeating: CGFloat(0), count: parts.count)
        func require(_ a: Int, _ b: Int, _ width: CGFloat) {
            let lo = min(a, b), hi = max(a, b)
            guard hi > lo else { return }
            let current = gaps[lo..<hi].reduce(0, +)
            if current < width {
                let extra = (width - current) / CGFloat(hi - lo)
                for k in lo..<hi { gaps[k] += extra }
            }
        }
        var number = 0
        for event in diagram.events {
            switch event {
            case .message(let f, let t, let text, _, _):
                guard let a = column[f], let b = column[t] else { continue }
                let numbered = diagram.autonumber ? "00 " : ""
                let w = measurer.size(of: measurer.wrap(numbered + text, maxWidth: 260)).width
                if a == b { selfSpace[a] = max(selfSpace[a], w + 50) } else { require(a, b, w + 30) }
            case .note(let placement, let ids, let text):
                let w = measurer.size(of: measurer.wrap(text, maxWidth: 200)).width + 24
                let cols = ids.compactMap { column[$0] }
                guard let first = cols.first else { continue }
                if placement == .over, let last = cols.last, last != first { require(first, last, w - 40) }
                if placement == .rightOf { selfSpace[first] = max(selfSpace[first], w + 16) }
                if placement == .leftOf, first > 0 { require(first - 1, first, w + boxWidths[first - 1] / 2 + 16) }
            default: break
            }
        }
        for i in 0..<parts.count where i < gaps.count { gaps[i] = max(gaps[i], selfSpace[i] + boxWidths[i + 1] / 2 + 10) }

        var xs: [CGFloat] = [margin + boxWidths[0] / 2]
        for g in gaps { xs.append(xs[xs.count - 1] + g) }
        let leftNoteSpace: CGFloat = diagram.events.contains {
            if case .note(.leftOf, let ids, _) = $0, ids.first.flatMap({ column[$0] }) == 0 { return true }
            return false
        } ? 120 : 0
        xs = xs.map { $0 + leftNoteSpace }

        let top = margin + actorExtra
        var y = top + boxHeight + 22
        var messages: [Message] = []
        var notes: [Note] = []
        var blocks: [Block] = []
        struct OpenBlock { var kind: String; var label: DiagramLabel; var startY: CGFloat; var minX: CGFloat; var maxX: CGFloat; var dividers: [(CGFloat, DiagramLabel)] }
        var stack: [OpenBlock] = []
        func touch(_ lo: CGFloat, _ hi: CGFloat) {
            for i in stack.indices { stack[i].minX = min(stack[i].minX, lo); stack[i].maxX = max(stack[i].maxX, hi) }
        }

        for event in diagram.events {
            switch event {
            case .message(let f, let t, let text, let line, let arrow):
                guard let a = column[f], let b = column[t] else { continue }
                number += 1
                let shown = diagram.autonumber ? "\(number). " + text : text
                let lines = measurer.wrap(shown, maxWidth: 260)
                let size = measurer.size(of: lines)
                y += size.height + 4
                if a == b {
                    let x = xs[a]
                    let label = DiagramLabel(lines: lines, center: CGPoint(x: x + 14 + size.width / 2, y: y - size.height / 2 - 2), size: size)
                    messages.append(Message(from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y + 26), isSelf: true,
                                            line: line, arrow: arrow, label: label, number: diagram.autonumber ? number : nil))
                    touch(x - 10, x + max(size.width + 20, 50))
                    y += 26 + 18
                } else {
                    let label = DiagramLabel(lines: lines, center: CGPoint(x: (xs[a] + xs[b]) / 2, y: y - size.height / 2 - 2), size: size)
                    messages.append(Message(from: CGPoint(x: xs[a], y: y), to: CGPoint(x: xs[b], y: y), isSelf: false,
                                            line: line, arrow: arrow, label: label, number: diagram.autonumber ? number : nil))
                    touch(min(xs[a], xs[b]), max(xs[a], xs[b]))
                    y += 18
                }
            case .note(let placement, let ids, let text):
                let cols = ids.compactMap { column[$0] }
                guard let first = cols.first else { continue }
                let lines = measurer.wrap(text, maxWidth: 200)
                let size = measurer.size(of: lines)
                let w = size.width + 20, h = size.height + 14
                var frame: CGRect
                switch placement {
                case .leftOf: frame = CGRect(x: xs[first] - 12 - w, y: y, width: w, height: h)
                case .rightOf: frame = CGRect(x: xs[first] + 12, y: y, width: w, height: h)
                case .over:
                    let last = cols.last ?? first
                    let lo = min(xs[first], xs[last]) - (first == last ? 0 : 24)
                    let hi = max(xs[first], xs[last]) + (first == last ? 0 : 24)
                    let width = max(w, hi - lo)
                    frame = CGRect(x: (lo + hi) / 2 - width / 2, y: y, width: width, height: h)
                }
                notes.append(Note(frame: frame, label: DiagramLabel(lines: lines, center: CGPoint(x: frame.midX, y: frame.midY), size: size)))
                touch(frame.minX, frame.maxX)
                y += h + 14
            case .blockStart(let kind, let text):
                let lines = measurer.wrap(text.isEmpty ? "" : "[\(text)]", maxWidth: 260)
                let size = measurer.size(of: lines)
                stack.append(OpenBlock(kind: kind, label: DiagramLabel(lines: lines, center: .zero, size: size),
                                       startY: y, minX: .infinity, maxX: -.infinity, dividers: []))
                y += max(size.height, measurer.lineHeight) + 16
            case .blockDivider(_, let text):
                guard !stack.isEmpty else { continue }
                y += 6
                let lines = measurer.wrap(text.isEmpty ? "" : "[\(text)]", maxWidth: 260)
                let size = measurer.size(of: lines)
                stack[stack.count - 1].dividers.append((y, DiagramLabel(lines: lines, center: .zero, size: size)))
                y += max(size.height, measurer.lineHeight) + 10
            case .blockEnd:
                guard let open = stack.popLast() else { continue }
                y += 8
                let inset = CGFloat(stack.count) * 8
                var minX = open.minX.isFinite ? open.minX : xs[0]
                var maxX = open.maxX.isFinite ? open.maxX : xs[xs.count - 1]
                minX -= 22 - inset
                maxX += 22 - inset
                let tagWidth = measurer.width(of: open.kind) + 18
                maxX = max(maxX, minX + tagWidth + open.label.size.width + 30)
                let frame = CGRect(x: minX, y: open.startY, width: maxX - minX, height: y - open.startY)
                var label = open.label
                label.center = CGPoint(x: frame.minX + tagWidth + 8 + label.size.width / 2, y: frame.minY + 4 + max(label.size.height, measurer.lineHeight) / 2)
                let dividers = open.dividers.map { d -> (y: CGFloat, label: DiagramLabel) in
                    var l = d.1
                    l.center = CGPoint(x: frame.midX, y: d.0 + 4 + l.size.height / 2)
                    return (d.0, l)
                }
                blocks.append(Block(frame: frame, kind: open.kind, label: label, dividers: dividers))
                touch(frame.minX, frame.maxX)
                y += 10
            }
        }

        let bottomTop = y + 10
        var participants: [Participant] = []
        for (i, p) in parts.enumerated() {
            let w = boxWidths[i]
            let topFrame = CGRect(x: xs[i] - w / 2, y: top, width: w, height: boxHeight)
            let bottomFrame = CGRect(x: xs[i] - w / 2, y: bottomTop, width: w, height: boxHeight)
            participants.append(Participant(label: DiagramLabel(lines: labelLines[i], center: CGPoint(x: xs[i], y: topFrame.midY), size: labelSizes[i]),
                                            isActor: p.isActor, topFrame: topFrame, bottomFrame: bottomFrame, lifelineX: xs[i]))
        }
        var maxX = (participants.map(\.topFrame.maxX).max() ?? 0)
        for m in messages { maxX = max(maxX, m.label.center.x + m.label.size.width / 2, m.isSelf ? m.from.x + 40 : 0) }
        for n in notes { maxX = max(maxX, n.frame.maxX) }
        for b in blocks { maxX = max(maxX, b.frame.maxX) }
        var minX = participants.map(\.topFrame.minX).min() ?? 0
        for n in notes { minX = min(minX, n.frame.minX) }
        for b in blocks { minX = min(minX, b.frame.minX) }

        var layout = SequenceLayout(size: CGSize(width: maxX + margin, height: bottomTop + boxHeight + margin),
                                    participants: participants, messages: messages, notes: notes, blocks: blocks,
                                    lifelineTop: top + boxHeight, lifelineBottom: bottomTop)
        let shift = margin - minX
        if abs(shift) > 0.5 { layout.shiftX(shift) }
        return layout
    }

    mutating func shiftX(_ dx: CGFloat) {
        func s(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y) }
        for i in participants.indices {
            participants[i].topFrame = participants[i].topFrame.offsetBy(dx: dx, dy: 0)
            participants[i].bottomFrame = participants[i].bottomFrame.offsetBy(dx: dx, dy: 0)
            participants[i].lifelineX += dx
            participants[i].label.center = s(participants[i].label.center)
        }
        for i in messages.indices {
            messages[i].from = s(messages[i].from)
            messages[i].to = s(messages[i].to)
            messages[i].label.center = s(messages[i].label.center)
        }
        for i in notes.indices {
            notes[i].frame = notes[i].frame.offsetBy(dx: dx, dy: 0)
            notes[i].label.center = s(notes[i].label.center)
        }
        for i in blocks.indices {
            blocks[i].frame = blocks[i].frame.offsetBy(dx: dx, dy: 0)
            blocks[i].label.center = s(blocks[i].label.center)
            blocks[i].dividers = blocks[i].dividers.map { ($0.y, DiagramLabel(lines: $0.label.lines, center: s($0.label.center), size: $0.label.size)) }
        }
        size.width += dx
    }
}
