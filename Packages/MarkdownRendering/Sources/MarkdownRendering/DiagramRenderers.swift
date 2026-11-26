import MarkdownCore
import SwiftUI

private let labelFont = Font.system(size: 14)
private let smallFont = Font.system(size: 13)

private func drawLabel(_ label: DiagramLabel, in context: inout GraphicsContext, font: Font = labelFont,
                       color: Color = .primary, weight: Font.Weight = .regular) {
    guard !label.lines.isEmpty else { return }
    let lineHeight = label.lines.count > 0 ? label.size.height / CGFloat(label.lines.count) : 0
    var y = label.center.y - label.size.height / 2 + lineHeight / 2
    for line in label.lines {
        context.draw(Text(line).font(font.weight(weight)).foregroundStyle(color),
                     at: CGPoint(x: label.center.x, y: y), anchor: .center)
        y += lineHeight
    }
}

private func drawLabelWithBackground(_ label: DiagramLabel, in context: inout GraphicsContext) {
    let rect = CGRect(x: label.center.x - label.size.width / 2 - 5, y: label.center.y - label.size.height / 2 - 3,
                      width: label.size.width + 10, height: label.size.height + 6)
    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(.diagramLabelBackground.opacity(0.92)))
    drawLabel(label, in: &context, font: smallFont, color: .secondary)
}

private func arrowHead(_ head: ArrowHead, tip: CGPoint, from: CGPoint, color: Color, in context: inout GraphicsContext) {
    var dx = tip.x - from.x, dy = tip.y - from.y
    let length = max(hypot(dx, dy), 0.001)
    dx /= length; dy /= length
    let size: CGFloat = 9
    switch head {
    case .none:
        return
    case .arrow:
        var p = Path()
        p.move(to: tip)
        p.addLine(to: CGPoint(x: tip.x - dx * size - dy * size * 0.5, y: tip.y - dy * size + dx * size * 0.5))
        p.addLine(to: CGPoint(x: tip.x - dx * size + dy * size * 0.5, y: tip.y - dy * size - dx * size * 0.5))
        p.closeSubpath()
        context.fill(p, with: .color(color))
    case .cross:
        let c = CGPoint(x: tip.x - dx * 5, y: tip.y - dy * 5)
        var p = Path()
        let r: CGFloat = 5
        p.move(to: CGPoint(x: c.x - r, y: c.y - r)); p.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
        p.move(to: CGPoint(x: c.x - r, y: c.y + r)); p.addLine(to: CGPoint(x: c.x + r, y: c.y - r))
        context.stroke(p, with: .color(color), lineWidth: 2)
    case .circle:
        let c = CGPoint(x: tip.x - dx * 5, y: tip.y - dy * 5)
        context.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)), with: .color(color))
    }
}

// MARK: - Flowchart

enum FlowchartRenderer {
    static func draw(_ layout: FlowchartLayout, in context: inout GraphicsContext) {
        for cluster in layout.clusters {
            let path = Path(roundedRect: cluster.frame, cornerRadius: 8)
            context.fill(path, with: .color(.diagramClusterFill))
            context.stroke(path, with: .color(.diagramClusterStroke), lineWidth: 1)
            drawLabel(cluster.title, in: &context, font: smallFont, color: .secondary, weight: .semibold)
        }

        for edge in layout.edges where edge.stroke != .invisible {
            var path = Path()
            path.move(to: edge.start)
            for s in edge.segments { path.addCurve(to: s.end, control1: s.control1, control2: s.control2) }
            let style: StrokeStyle
            switch edge.stroke {
            case .dotted: style = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4])
            case .thick: style = StrokeStyle(lineWidth: 3.2, lineCap: .round)
            default: style = StrokeStyle(lineWidth: 1.5, lineCap: .round)
            }
            context.stroke(path, with: .color(.diagramEdge), style: style)
            arrowHead(edge.endHead, tip: edge.end, from: edge.endTangentFrom, color: .diagramEdge, in: &context)
            arrowHead(edge.startHead, tip: edge.start, from: edge.startTangentTo, color: .diagramEdge, in: &context)
        }
        for edge in layout.edges where edge.stroke != .invisible {
            if let label = edge.label { drawLabelWithBackground(label, in: &context) }
        }

        for node in layout.nodes {
            drawNode(node, in: &context)
        }
    }

    static func drawNode(_ node: LaidOutNode, in context: inout GraphicsContext) {
        let r = node.frame
        let fill = GraphicsContext.Shading.color(.diagramNodeFill)
        let stroke = GraphicsContext.Shading.color(.diagramNodeStroke)
        switch node.shape {
        case .startState:
            context.fill(Path(ellipseIn: r), with: .color(.primary))
            return
        case .endState:
            context.stroke(Path(ellipseIn: r.insetBy(dx: 1, dy: 1)), with: .color(.primary), lineWidth: 1.5)
            context.fill(Path(ellipseIn: r.insetBy(dx: 5, dy: 5)), with: .color(.primary))
            return
        case .forkBar:
            context.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(.primary))
            return
        case .cylinder:
            let ry = min(8, r.height / 4)
            var body = Path()
            body.move(to: CGPoint(x: r.minX, y: r.minY + ry))
            body.addLine(to: CGPoint(x: r.minX, y: r.maxY - ry))
            body.addArc(center: .zero, radius: r.width / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true,
                        transform: CGAffineTransform(translationX: r.midX, y: r.maxY - ry).scaledBy(x: 1, y: ry / (r.width / 2)))
            body.addLine(to: CGPoint(x: r.maxX, y: r.minY + ry))
            body.addArc(center: .zero, radius: r.width / 2, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true,
                        transform: CGAffineTransform(translationX: r.midX, y: r.minY + ry).scaledBy(x: 1, y: ry / (r.width / 2)))
            body.closeSubpath()
            context.fill(body, with: fill)
            context.stroke(body, with: stroke, lineWidth: 1.2)
            let top = Path(ellipseIn: CGRect(x: r.minX, y: r.minY, width: r.width, height: ry * 2))
            context.stroke(top, with: stroke, lineWidth: 1.2)
        default:
            let path = shapePath(node.shape, in: r)
            context.fill(path, with: fill)
            context.stroke(path, with: stroke, lineWidth: 1.2)
            if node.shape == .doubleCircle {
                context.stroke(Path(ellipseIn: r.insetBy(dx: 5, dy: 5)), with: stroke, lineWidth: 1.2)
            }
            if node.shape == .subroutine {
                var lines = Path()
                lines.move(to: CGPoint(x: r.minX + 8, y: r.minY)); lines.addLine(to: CGPoint(x: r.minX + 8, y: r.maxY))
                lines.move(to: CGPoint(x: r.maxX - 8, y: r.minY)); lines.addLine(to: CGPoint(x: r.maxX - 8, y: r.maxY))
                context.stroke(lines, with: stroke, lineWidth: 1.2)
            }
        }
        drawLabel(node.label, in: &context)
    }

    static func shapePath(_ shape: NodeShape, in r: CGRect) -> Path {
        func polygon(_ points: [CGPoint]) -> Path {
            var p = Path()
            p.addLines(points)
            p.closeSubpath()
            return p
        }
        let skew: CGFloat = 14
        switch shape {
        case .rounded: return Path(roundedRect: r, cornerRadius: 8)
        case .stadium: return Path(roundedRect: r, cornerRadius: r.height / 2)
        case .circle, .doubleCircle: return Path(ellipseIn: r)
        case .diamond:
            return polygon([CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                            CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)])
        case .hexagon:
            return polygon([CGPoint(x: r.minX + skew, y: r.minY), CGPoint(x: r.maxX - skew, y: r.minY),
                            CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX - skew, y: r.maxY),
                            CGPoint(x: r.minX + skew, y: r.maxY), CGPoint(x: r.minX, y: r.midY)])
        case .parallelogram:
            return polygon([CGPoint(x: r.minX + skew, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                            CGPoint(x: r.maxX - skew, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
        case .parallelogramAlt:
            return polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX - skew, y: r.minY),
                            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX + skew, y: r.maxY)])
        case .trapezoid:
            return polygon([CGPoint(x: r.minX + skew, y: r.minY), CGPoint(x: r.maxX - skew, y: r.minY),
                            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
        case .trapezoidAlt:
            return polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                            CGPoint(x: r.maxX - skew, y: r.maxY), CGPoint(x: r.minX + skew, y: r.maxY)])
        case .asymmetric:
            return polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                            CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX + skew, y: r.midY)])
        default:
            return Path(roundedRect: r, cornerRadius: 2)
        }
    }
}

// MARK: - Sequence

enum SequenceRenderer {
    static func draw(_ layout: SequenceLayout, in context: inout GraphicsContext) {
        let edge = Color.diagramEdge

        // Lifelines.
        for p in layout.participants {
            var line = Path()
            line.move(to: CGPoint(x: p.lifelineX, y: layout.lifelineTop))
            line.addLine(to: CGPoint(x: p.lifelineX, y: layout.lifelineBottom))
            context.stroke(line, with: .color(edge.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }

        // Blocks (loop / alt / opt …).
        for block in layout.blocks {
            let path = Path(roundedRect: block.frame, cornerRadius: 4)
            context.fill(path, with: .color(.diagramClusterFill.opacity(0.5)))
            context.stroke(path, with: .color(.diagramClusterStroke), lineWidth: 1)
            let tagText = Text(block.kind).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.secondary)
            let tagWidth = context.resolve(tagText).measure(in: CGSize(width: 200, height: 40)).width + 14
            var tag = Path()
            let f = block.frame
            tag.addLines([CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.minX + tagWidth, y: f.minY),
                          CGPoint(x: f.minX + tagWidth, y: f.minY + 14), CGPoint(x: f.minX + tagWidth - 6, y: f.minY + 20),
                          CGPoint(x: f.minX, y: f.minY + 20)])
            tag.closeSubpath()
            context.fill(tag, with: .color(.diagramClusterStroke.opacity(0.35)))
            context.draw(tagText, at: CGPoint(x: f.minX + 6, y: f.minY + 10), anchor: .leading)
            drawLabel(block.label, in: &context, font: smallFont, color: .secondary, weight: .semibold)
            for divider in block.dividers {
                var d = Path()
                d.move(to: CGPoint(x: f.minX, y: divider.y))
                d.addLine(to: CGPoint(x: f.maxX, y: divider.y))
                context.stroke(d, with: .color(.diagramClusterStroke), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                drawLabel(divider.label, in: &context, font: smallFont, color: .secondary, weight: .semibold)
            }
        }

        // Participants (top and bottom).
        for p in layout.participants {
            for frame in [p.topFrame, p.bottomFrame] {
                let path = Path(roundedRect: frame, cornerRadius: 6)
                context.fill(path, with: .color(.diagramNodeFill))
                context.stroke(path, with: .color(.diagramNodeStroke), lineWidth: 1.2)
                var label = p.label
                label.center = CGPoint(x: frame.midX, y: frame.midY)
                drawLabel(label, in: &context, weight: .medium)
            }
            if p.isActor { drawActor(above: p.topFrame, in: &context) }
        }

        // Notes.
        for note in layout.notes {
            let path = Path(roundedRect: note.frame, cornerRadius: 3)
            context.fill(path, with: .color(.diagramNoteFill))
            context.stroke(path, with: .color(.diagramNoteStroke), lineWidth: 1)
            drawLabel(note.label, in: &context, font: smallFont)
        }

        // Messages.
        for m in layout.messages {
            let style = StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: m.line == .dashed ? [5, 4] : [])
            var path = Path()
            let tip: CGPoint
            let from: CGPoint
            if m.isSelf {
                let x = m.from.x
                path.move(to: m.from)
                path.addLine(to: CGPoint(x: x + 34, y: m.from.y))
                path.addLine(to: CGPoint(x: x + 34, y: m.to.y))
                path.addLine(to: CGPoint(x: x + 2, y: m.to.y))
                tip = CGPoint(x: x + 2, y: m.to.y)
                from = CGPoint(x: x + 34, y: m.to.y)
            } else {
                let direction: CGFloat = m.to.x > m.from.x ? 1 : -1
                tip = CGPoint(x: m.to.x - direction * 2, y: m.to.y)
                from = m.from
                path.move(to: m.from)
                path.addLine(to: tip)
            }
            context.stroke(path, with: .color(edge), style: style)
            drawSequenceArrow(m.arrow, tip: tip, from: from, color: edge, in: &context)
            if m.isSelf {
                var label = m.label
                label.center.x = m.from.x + 42 + label.size.width / 2
                label.center.y = (m.from.y + m.to.y) / 2
                drawLabel(label, in: &context, font: smallFont)
            } else {
                drawLabel(m.label, in: &context, font: smallFont)
            }
        }
    }

    static func drawSequenceArrow(_ arrow: SequenceArrow, tip: CGPoint, from: CGPoint, color: Color, in context: inout GraphicsContext) {
        let dx: CGFloat = tip.x >= from.x ? 1 : -1
        switch arrow {
        case .filled:
            arrowHead(.arrow, tip: tip, from: CGPoint(x: tip.x - dx * 10, y: tip.y), color: color, in: &context)
        case .open, .async:
            var p = Path()
            p.move(to: CGPoint(x: tip.x - dx * 9, y: tip.y - 5))
            p.addLine(to: tip)
            if arrow == .open { p.addLine(to: CGPoint(x: tip.x - dx * 9, y: tip.y + 5)) }
            context.stroke(p, with: .color(color), lineWidth: 1.4)
        case .cross:
            arrowHead(.cross, tip: tip, from: CGPoint(x: tip.x - dx * 10, y: tip.y), color: color, in: &context)
        }
    }

    static func drawActor(above frame: CGRect, in context: inout GraphicsContext) {
        let x = frame.midX
        let baseY = frame.minY - 4
        var p = Path()
        p.addEllipse(in: CGRect(x: x - 5, y: baseY - 30, width: 10, height: 10))
        p.move(to: CGPoint(x: x, y: baseY - 20)); p.addLine(to: CGPoint(x: x, y: baseY - 9))
        p.move(to: CGPoint(x: x - 8, y: baseY - 16)); p.addLine(to: CGPoint(x: x + 8, y: baseY - 16))
        p.move(to: CGPoint(x: x, y: baseY - 9)); p.addLine(to: CGPoint(x: x - 6, y: baseY))
        p.move(to: CGPoint(x: x, y: baseY - 9)); p.addLine(to: CGPoint(x: x + 6, y: baseY))
        context.stroke(p, with: .color(.diagramNodeStroke), lineWidth: 1.5)
    }
}
