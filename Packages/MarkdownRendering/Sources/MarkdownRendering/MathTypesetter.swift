import CoreText
import MarkdownCore
import SwiftUI

/// Something drawn as part of a formula, positioned relative to its box's origin (the left end
/// of the baseline; y grows downward).
enum MathItem {
    case glyph(CTLine, CGPoint)
    case rule(CGRect)
    case stroke(Path, lineWidth: CGFloat)
}

/// A laid-out piece of a formula: its size around the baseline and what to draw.
struct MathBox {
    var width: CGFloat = 0
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var items: [MathItem] = []
    /// Spacing class; nil for explicit space, which doesn't change the spacing around it.
    var kind: MathAtomKind? = .ordinary
    /// How far an italic glyph leans past its advance; a superscript moves right by this much.
    var italicCorrection: CGFloat = 0

    var height: CGFloat { ascent + descent }

    /// Adds `other` with its origin at `x`, its baseline moved down by `shift`.
    mutating func place(_ other: MathBox, x: CGFloat, shift: CGFloat = 0) {
        for item in other.items {
            switch item {
            case .glyph(let line, let point): items.append(.glyph(line, CGPoint(x: point.x + x, y: point.y + shift)))
            case .rule(let rect): items.append(.rule(rect.offsetBy(dx: x, dy: shift)))
            case .stroke(let path, let width):
                items.append(.stroke(path.applying(CGAffineTransform(translationX: x, y: shift)), lineWidth: width))
            }
        }
        ascent = max(ascent, other.ascent - shift)
        descent = max(descent, other.descent + shift)
        width = max(width, x + other.width)
    }
}

/// Lays out a ``MathNode`` the way TeX does: styles and script sizes, spacing between atom
/// classes, fractions on the math axis, radicals, growing delimiters, accents and arrays.
/// Glyphs are measured with Core Text in the system serif face.
struct MathTypesetter {
    enum Style: Int {
        case display, text, script, scriptScript

        var scale: CGFloat { [1, 1, 0.72, 0.56][rawValue] }
        var script: Style { self == .display || self == .text ? .script : .scriptScript }
        var fraction: Style { self == .display ? .text : script }
        var isScript: Bool { rawValue >= 2 }
    }

    struct Context {
        var style: Style
        var bold = false
        var upright = false
        var italic = false
    }

    let baseSize: CGFloat
    private let fonts: MathFonts

    init(baseSize: CGFloat) {
        self.baseSize = baseSize
        fonts = MathFonts()
    }

    func layout(_ node: MathNode, display: Bool = true) -> MathBox {
        layout(node, Context(style: display ? .display : .text))
    }

    // MARK: Nodes

    private func size(_ context: Context) -> CGFloat { baseSize * context.style.scale }
    private func axis(_ context: Context) -> CGFloat { fonts.axisRatio * size(context) }
    private func rule(_ context: Context) -> CGFloat { max(size(context) * 0.055, 1) }

    private func layout(_ node: MathNode, _ context: Context) -> MathBox {
        switch node {
        case .atom(let text, let kind): return atom(text, kind, context)
        case .text(let text):
            var box = fonts.glyph(text, size: size(context), italic: context.italic, bold: context.bold)
            box.kind = .ordinary
            return box
        case .row(let nodes): return row(nodes, context)
        case .scripts(let base, let sup, let sub): return scripts(base, sup: sup, sub: sub, context)
        case .fraction(let numerator, let denominator, let hasRule):
            return fraction(numerator, denominator, hasRule: hasRule, context)
        case .root(let radicand, let index): return root(radicand, index: index, context)
        case .fenced(let open, let body, let close): return fenced(open, body, close, context)
        case .delimiter(let text, let level):
            let height = size(context) * [1.2, 1.8, 2.4, 3.0][min(max(level, 1), 4) - 1]
            var box = delimiter(text, height: height, context, forcePath: true)
            box.kind = .ordinary
            return box
        case .accent(let accent, let body): return self.accent(accent, body, context)
        case .styled(let change, let body):
            var inner = context
            switch change {
            case .display: inner.style = .display
            case .text: inner.style = .text
            case .script: inner.style = context.style.script
            case .bold: inner.bold = true
            case .upright: inner.upright = true
            case .italic: inner.italic = true
            }
            return layout(body, inner)
        case .array(let array): return self.array(array, context)
        case .space(let ems):
            var box = MathBox()
            box.width = CGFloat(ems) * size(context)
            box.kind = nil
            return box
        }
    }

    private func atom(_ text: String, _ kind: MathAtomKind, _ context: Context) -> MathBox {
        let size = size(context)
        switch kind {
        case .largeOperator:
            let isIntegral = text.unicodeScalars.first.map { (0x222B...0x2233).contains($0.value) } ?? false
            let scale: CGFloat = context.style == .display ? (isIntegral ? 2.0 : 1.55) : (isIntegral ? 1.4 : 1.15)
            var box = fonts.glyph(text, size: size * scale, italic: false, bold: context.bold)
            // Center the operator on the math axis.
            let center = (box.ascent - box.descent) / 2
            box = shifted(box, up: axis(context) - center)
            box.kind = kind
            return box
        case .variable:
            let italic = !context.upright && !context.bold || context.italic
            var box = fonts.glyph(text, size: size, italic: italic, bold: context.bold)
            box.kind = kind
            return box
        default:
            var box = fonts.glyph(text, size: size, italic: context.italic, bold: context.bold)
            box.kind = kind
            return box
        }
    }

    /// `box` with its content moved up by `amount`.
    private func shifted(_ box: MathBox, up amount: CGFloat) -> MathBox {
        var out = MathBox()
        out.place(box, x: 0, shift: -amount)
        out.ascent = box.ascent + amount
        out.descent = box.descent - amount
        out.width = box.width
        out.kind = box.kind
        out.italicCorrection = box.italicCorrection
        return out
    }

    private func row(_ nodes: [MathNode], _ context: Context) -> MathBox {
        var boxes = nodes.map { layout($0, context) }
        // A binary operator with nothing to its left (or before a relation) is unary: `−x`.
        var previous: MathAtomKind?
        for i in boxes.indices {
            guard let kind = boxes[i].kind else { continue }
            if kind == .binary {
                let next = boxes[(i + 1)...].first(where: { $0.kind != nil })?.kind
                let leftOK = previous.map { ![.binary, .relation, .open, .punctuation].contains($0) && !isOperator($0) } ?? false
                let rightOK = next.map { ![.relation, .close, .punctuation].contains($0) } ?? false
                if !leftOK || !rightOK { boxes[i].kind = .ordinary }
            }
            previous = boxes[i].kind
        }
        var out = MathBox()
        var x: CGFloat = 0
        previous = nil
        var lastItalic: CGFloat = 0
        for box in boxes {
            if let left = previous, let right = box.kind {
                x += spacing(left, right, context) * size(context) / 18
                // An italic letter leans into an upright neighbour such as `(`: give it room.
                if right != .variable { x += lastItalic * 0.6 }
            }
            lastItalic = box.kind == .variable ? box.italicCorrection : 0
            out.place(box, x: x)
            x += box.width
            if box.kind != nil { previous = box.kind }
        }
        out.width = x
        if boxes.count == 1 {
            out.kind = boxes[0].kind
            out.italicCorrection = boxes[0].italicCorrection
        } else {
            out.kind = boxes.isEmpty ? .ordinary : .ordinary
            out.italicCorrection = boxes.last?.italicCorrection ?? 0
        }
        return out
    }

    private func isOperator(_ kind: MathAtomKind) -> Bool {
        if case .largeOperator = kind { return true }
        if case .function = kind { return true }
        return false
    }

    /// TeX's inter-atom spacing, in mu (1/18 em).
    private func spacing(_ left: MathAtomKind, _ right: MathAtomKind, _ context: Context) -> CGFloat {
        enum Class { case ord, op, bin, rel, open, close, punct }
        func classify(_ kind: MathAtomKind) -> Class {
            switch kind {
            case .variable, .ordinary: .ord
            case .largeOperator, .function: .op
            case .binary: .bin
            case .relation: .rel
            case .open: .open
            case .close: .close
            case .punctuation: .punct
            }
        }
        let script = context.style.isScript
        let thin: CGFloat = 3, medium: CGFloat = script ? 0 : 4, thick: CGFloat = script ? 0 : 5
        switch (classify(left), classify(right)) {
        case (.ord, .op), (.op, .ord), (.op, .op), (.close, .op): return thin
        case (.ord, .bin), (.bin, .ord), (.bin, .op), (.bin, .open), (.close, .bin): return medium
        case (.ord, .rel), (.op, .rel), (.rel, .ord), (.rel, .op), (.rel, .open), (.close, .rel): return thick
        case (.punct, _): return script ? 0 : thin
        default: return 0
        }
    }

    // MARK: Scripts

    private func scripts(_ baseNode: MathNode, sup: MathNode?, sub: MathNode?, _ context: Context) -> MathBox {
        let base = layout(baseNode, context)
        var scriptContext = context
        scriptContext.style = context.style.script
        let supBox = sup.map { layout($0, scriptContext) }
        let subBox = sub.map { layout($0, scriptContext) }
        let size = size(context)

        let limits: Bool = switch base.kind {
        case .largeOperator(let limits)?, .function(let limits)?: limits && context.style == .display
        default: false
        }
        if limits { return withLimits(base, sup: supBox, sub: subBox, context) }

        var out = MathBox()
        out.place(base, x: 0)
        let x = base.width
        let gap = size * 0.03
        var up: CGFloat = 0, down: CGFloat = 0
        if let supBox {
            up = max(base.ascent - size * 0.28, context.style == .display ? size * 0.42 : size * 0.38, supBox.descent + size * 0.2)
        }
        if let subBox {
            down = max(base.descent, size * 0.2, subBox.ascent - size * 0.45)
            if let supBox {
                let clearance = (up - supBox.descent) - (subBox.ascent - down)
                if clearance < size * 0.15 { down += size * 0.15 - clearance }
            }
        }
        if let supBox { out.place(supBox, x: x + base.italicCorrection + gap, shift: -up) }
        if let subBox { out.place(subBox, x: x + gap, shift: down) }
        let scriptWidth = max((supBox?.width ?? 0) + base.italicCorrection, subBox?.width ?? 0)
        out.width = x + gap + scriptWidth + size * 0.04
        out.kind = base.kind
        return out
    }

    private func withLimits(_ base: MathBox, sup: MathBox?, sub: MathBox?, _ context: Context) -> MathBox {
        let size = size(context)
        let width = max(base.width, sup?.width ?? 0, sub?.width ?? 0)
        var out = MathBox()
        out.place(base, x: (width - base.width) / 2)
        let gap = size * 0.12
        if let sup { out.place(sup, x: (width - sup.width) / 2, shift: -(base.ascent + gap + sup.descent)) }
        if let sub { out.place(sub, x: (width - sub.width) / 2, shift: base.descent + gap + sub.ascent) }
        out.width = width
        out.kind = base.kind
        return out
    }

    // MARK: Fractions and roots

    private func fraction(_ numeratorNode: MathNode, _ denominatorNode: MathNode, hasRule: Bool, _ context: Context) -> MathBox {
        var inner = context
        inner.style = context.style.fraction
        let numerator = layout(numeratorNode, inner)
        let denominator = layout(denominatorNode, inner)
        let size = size(context)
        let thickness = hasRule ? rule(context) : 0
        let gap = context.style == .display ? max(thickness * 3, size * 0.12) : max(thickness * 1.5, size * 0.08)
        let padding = size * 0.12
        let width = max(numerator.width, denominator.width) + padding * 2
        let axis = axis(context)

        var out = MathBox()
        let numeratorShift = -(axis + thickness / 2 + gap + numerator.descent)
        let denominatorShift = -axis + thickness / 2 + gap + denominator.ascent
        out.place(numerator, x: (width - numerator.width) / 2, shift: numeratorShift)
        out.place(denominator, x: (width - denominator.width) / 2, shift: denominatorShift)
        if hasRule {
            out.items.append(.rule(CGRect(x: padding * 0.5, y: -axis - thickness / 2, width: width - padding, height: thickness)))
        }
        out.width = width
        out.kind = .ordinary
        return out
    }

    private func root(_ radicandNode: MathNode, index indexNode: MathNode?, _ context: Context) -> MathBox {
        let body = layout(radicandNode, context)
        let size = size(context)
        let thickness = rule(context)
        let clearance = context.style == .display ? size * 0.14 : size * 0.1
        let top = -(max(body.ascent, size * 0.62) + clearance + thickness / 2)
        let bottom = max(body.descent, size * 0.12) + size * 0.05
        let signWidth = size * 0.58

        var out = MathBox()
        var x: CGFloat = 0
        // The index sits above the sign's short tick.
        let tickY = top + (bottom - top) * 0.58
        if let indexNode {
            var indexContext = context
            indexContext.style = .scriptScript
            let index = layout(indexNode, indexContext)
            let indexX = max(0, signWidth * 0.5 - index.width)
            out.place(index, x: indexX, shift: tickY - size * 0.12 - index.descent)
            x = max(0, indexX + index.width - signWidth * 0.5)
        }
        var sign = Path()
        sign.move(to: CGPoint(x: x, y: tickY + size * 0.04))
        sign.addLine(to: CGPoint(x: x + signWidth * 0.2, y: tickY - size * 0.02))
        sign.addLine(to: CGPoint(x: x + signWidth * 0.5, y: bottom))
        sign.addLine(to: CGPoint(x: x + signWidth, y: top))
        sign.addLine(to: CGPoint(x: x + signWidth + body.width + size * 0.08, y: top))
        out.items.append(.stroke(sign, lineWidth: thickness))
        // The long downward stroke is heavier, as in a printed radical.
        var heavy = Path()
        heavy.move(to: CGPoint(x: x + signWidth * 0.2, y: tickY - size * 0.02))
        heavy.addLine(to: CGPoint(x: x + signWidth * 0.5, y: bottom))
        out.items.append(.stroke(heavy, lineWidth: thickness * 2))
        out.place(body, x: x + signWidth + size * 0.04)
        out.ascent = max(out.ascent, -top + thickness / 2)
        out.descent = max(out.descent, bottom + thickness)
        out.width = x + signWidth + body.width + size * 0.12
        out.kind = .ordinary
        return out
    }

    // MARK: Delimiters

    private func fenced(_ open: String, _ bodyNode: MathNode, _ close: String, _ context: Context) -> MathBox {
        let body = layout(bodyNode, context)
        let axis = axis(context)
        let half = max(body.ascent - axis, body.descent + axis)
        let height = max(half * 2 * 1.02, size(context) * 1.0)
        var out = MathBox()
        var x: CGFloat = 0
        if !open.isEmpty {
            let box = delimiter(open, height: height, context)
            out.place(box, x: 0)
            x += box.width
        }
        out.place(body, x: x)
        x += body.width
        if !close.isEmpty {
            let box = delimiter(close, height: height, context)
            out.place(box, x: x)
            x += box.width
        }
        out.width = x
        out.kind = .ordinary
        return out
    }

    /// A delimiter at least `height` tall, centered on the axis: the glyph when it's tall
    /// enough, otherwise drawn.
    private func delimiter(_ text: String, height: CGFloat, _ context: Context, forcePath: Bool = false) -> MathBox {
        let size = size(context)
        let glyph = fonts.glyph(text, size: size, italic: false, bold: context.bold)
        let drawable = "()[]{}|‖⟨⟩⌈⌉⌊⌋".contains(text)
        if (!forcePath && glyph.height >= height * 0.92) || !drawable {
            var box = glyph
            box.kind = MathParserKind.kind(of: text)
            return box
        }
        let axis = axis(context)
        let top = -axis - height / 2, bottom = -axis + height / 2
        let lineWidth = max(size * 0.06, 0.9)
        let isBrace = text == "{" || text == "}"
        let width = isBrace ? min(size * 0.45 + height * 0.04, size * 0.7) : min(size * 0.3 + height * 0.05, size * 0.55)
        let inset = width * 0.15
        let mid = (top + bottom) / 2
        var path = Path()
        func mirror(_ p: CGPoint) -> CGPoint { CGPoint(x: width - p.x, y: p.y) }
        let leftSide = "([{⟨⌈⌊".contains(text)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { leftSide ? CGPoint(x: x, y: y) : mirror(CGPoint(x: x, y: y)) }
        switch text {
        case "(", ")":
            path.move(to: point(width - inset, top))
            path.addQuadCurve(to: point(width - inset, bottom), control: point(-width * 0.55 + inset, mid))
        case "[", "]":
            path.move(to: point(width - inset, top))
            path.addLine(to: point(inset * 1.5, top))
            path.addLine(to: point(inset * 1.5, bottom))
            path.addLine(to: point(width - inset, bottom))
        case "⌈", "⌉":
            path.move(to: point(width - inset, top))
            path.addLine(to: point(inset * 1.5, top))
            path.addLine(to: point(inset * 1.5, bottom))
        case "⌊", "⌋":
            path.move(to: point(inset * 1.5, top))
            path.addLine(to: point(inset * 1.5, bottom))
            path.addLine(to: point(width - inset, bottom))
        case "{", "}":
            let h = bottom - top
            let x1 = width * 0.5, end = width - inset
            path.move(to: point(end, top))
            path.addQuadCurve(to: point(x1, top + h * 0.1), control: point(x1, top))
            path.addLine(to: point(x1, mid - h * 0.08))
            path.addQuadCurve(to: point(inset, mid), control: point(x1, mid))
            path.addQuadCurve(to: point(x1, mid + h * 0.08), control: point(x1, mid))
            path.addLine(to: point(x1, bottom - h * 0.1))
            path.addQuadCurve(to: point(end, bottom), control: point(x1, bottom))
        case "⟨", "⟩":
            path.move(to: point(width - inset, top))
            path.addLine(to: point(inset, mid))
            path.addLine(to: point(width - inset, bottom))
        case "‖":
            path.move(to: CGPoint(x: width * 0.35, y: top))
            path.addLine(to: CGPoint(x: width * 0.35, y: bottom))
            path.move(to: CGPoint(x: width * 0.65, y: top))
            path.addLine(to: CGPoint(x: width * 0.65, y: bottom))
        default:   // |
            path.move(to: CGPoint(x: width / 2, y: top))
            path.addLine(to: CGPoint(x: width / 2, y: bottom))
        }
        var box = MathBox()
        box.items = [.stroke(path, lineWidth: lineWidth)]
        box.width = width
        box.ascent = -top + lineWidth
        box.descent = bottom + lineWidth
        box.kind = leftSide ? .open : .close
        return box
    }

    // MARK: Accents

    private func accent(_ accent: MathAccent, _ bodyNode: MathNode, _ context: Context) -> MathBox {
        let body = layout(bodyNode, context)
        let size = size(context)
        let thickness = rule(context)
        var out = MathBox()
        out.place(body, x: 0)
        out.width = body.width
        out.kind = body.kind
        // Single italic letters lean right, so their marks do too.
        let lean = body.italicCorrection * 0.6
        let top = -(max(body.ascent, size * 0.45) + size * 0.08)
        let centerX = body.width / 2 + lean
        switch accent {
        case .bar, .overline:
            let inset = accent == .bar && body.width < size * 0.8 ? size * 0.04 : 0
            out.items.append(.rule(CGRect(x: inset + lean, y: top - thickness, width: body.width - inset * 2, height: thickness)))
            out.ascent = max(out.ascent, -top + thickness)
        case .underline:
            let y = body.descent + size * 0.08
            out.items.append(.rule(CGRect(x: 0, y: y, width: body.width, height: thickness)))
            out.descent = max(out.descent, y + thickness)
        case .hat, .wideHat:
            let width = accent == .hat ? min(body.width, size * 0.4) : body.width
            var path = Path()
            path.move(to: CGPoint(x: centerX - width / 2, y: top))
            path.addLine(to: CGPoint(x: centerX, y: top - size * 0.16))
            path.addLine(to: CGPoint(x: centerX + width / 2, y: top))
            out.items.append(.stroke(path, lineWidth: thickness))
            out.ascent = max(out.ascent, -top + size * 0.16 + thickness)
        case .tilde, .wideTilde:
            let width = accent == .tilde ? min(body.width, size * 0.42) : body.width
            var path = Path()
            let y = top - size * 0.07
            path.move(to: CGPoint(x: centerX - width / 2, y: y + size * 0.03))
            path.addCurve(to: CGPoint(x: centerX + width / 2, y: y - size * 0.03),
                          control1: CGPoint(x: centerX - width * 0.1, y: y - size * 0.12),
                          control2: CGPoint(x: centerX + width * 0.1, y: y + size * 0.12))
            out.items.append(.stroke(path, lineWidth: thickness))
            out.ascent = max(out.ascent, -top + size * 0.15)
        case .vector:
            let width = max(body.width, size * 0.45)
            let y = top - size * 0.08
            let start = centerX - width / 2, end = centerX + width / 2
            var path = Path()
            path.move(to: CGPoint(x: start, y: y))
            path.addLine(to: CGPoint(x: end, y: y))
            path.move(to: CGPoint(x: end - size * 0.12, y: y - size * 0.08))
            path.addLine(to: CGPoint(x: end, y: y))
            path.addLine(to: CGPoint(x: end - size * 0.12, y: y + size * 0.08))
            out.items.append(.stroke(path, lineWidth: thickness))
            out.ascent = max(out.ascent, -y + size * 0.1)
            out.width = max(out.width, end)
        case .dot, .doubleDot:
            let radius = size * 0.045
            let y = top - size * 0.06
            let xs: [CGFloat] = accent == .dot ? [centerX] : [centerX - size * 0.11, centerX + size * 0.11]
            for x in xs {
                out.items.append(.stroke(Path(ellipseIn: CGRect(x: x - radius / 2, y: y - radius / 2, width: radius, height: radius)),
                                         lineWidth: radius))
            }
            out.ascent = max(out.ascent, -y + radius * 1.5)
        case .overbrace, .underbrace:
            let over = accent == .overbrace
            let y = over ? top - size * 0.04 : body.descent + size * 0.12
            let depth = size * 0.18 * (over ? -1 : 1)
            var path = Path()
            let w = body.width, m = w / 2
            path.move(to: CGPoint(x: 0, y: y))
            path.addQuadCurve(to: CGPoint(x: size * 0.15, y: y + depth / 2), control: CGPoint(x: 0, y: y + depth / 2))
            path.addLine(to: CGPoint(x: m - size * 0.15, y: y + depth / 2))
            path.addQuadCurve(to: CGPoint(x: m, y: y + depth), control: CGPoint(x: m, y: y + depth / 2))
            path.addQuadCurve(to: CGPoint(x: m + size * 0.15, y: y + depth / 2), control: CGPoint(x: m, y: y + depth / 2))
            path.addLine(to: CGPoint(x: w - size * 0.15, y: y + depth / 2))
            path.addQuadCurve(to: CGPoint(x: w, y: y), control: CGPoint(x: w, y: y + depth / 2))
            out.items.append(.stroke(path, lineWidth: thickness))
            if over { out.ascent = max(out.ascent, -(y + depth) + thickness) } else { out.descent = max(out.descent, y + depth + thickness) }
        }
        return out
    }

    // MARK: Arrays

    private func array(_ array: MathArray, _ context: Context) -> MathBox {
        var cellContext = context
        if array.displayStyle && !context.style.isScript { cellContext.style = .display }
        else if context.style == .display { cellContext.style = .text }
        let size = size(context)
        // In aligned equations the cell after `&` starts as if something came before it, so
        // `&= x` keeps the space before `=`.
        let cells = array.rows.map { row in
            row.enumerated().map { c, node in
                guard array.isAligned && c % 2 == 1 else { return layout(node, cellContext) }
                let nodes: [MathNode] = if case .row(let inner) = node { inner } else { [node] }
                return layout(.row([.atom("", .ordinary)] + nodes), cellContext)
            }
        }
        let columns = cells.map(\.count).max() ?? 0
        guard columns > 0 else { return MathBox() }

        var widths = [CGFloat](repeating: 0, count: columns)
        for row in cells { for (c, cell) in row.enumerated() { widths[c] = max(widths[c], cell.width) } }
        func alignment(_ column: Int) -> MathArray.Alignment {
            if array.isAligned { return column % 2 == 0 ? .right : .left }
            return column < array.alignments.count ? array.alignments[column] : (array.alignments.last ?? .center)
        }
        func gap(after column: Int) -> CGFloat {
            if array.isAligned { return column % 2 == 0 ? 0 : size * 1.5 }
            return CGFloat(array.columnSpacing) * size
        }
        let rowGap = size * (array.displayStyle ? 0.35 : 0.25)
        let heights = cells.map { row -> (CGFloat, CGFloat) in
            (max(row.map(\.ascent).max() ?? 0, size * 0.7), max(row.map(\.descent).max() ?? 0, size * 0.25))
        }
        let total = heights.reduce(0) { $0 + $1.0 + $1.1 } + rowGap * CGFloat(max(cells.count - 1, 0))
        let axis = axis(context)

        var grid = MathBox()
        var y = -(axis + total / 2)
        for (r, row) in cells.enumerated() {
            let baseline = y + heights[r].0
            var x: CGFloat = 0
            for c in 0..<columns {
                if c < row.count {
                    let cell = row[c]
                    let offset: CGFloat = switch alignment(c) {
                    case .left: 0
                    case .right: widths[c] - cell.width
                    case .center: (widths[c] - cell.width) / 2
                    }
                    grid.place(cell, x: x + offset, shift: baseline)
                }
                x += widths[c] + (c < columns - 1 ? gap(after: c) : 0)
            }
            grid.width = max(grid.width, x)
            y = baseline + heights[r].1 + rowGap
        }
        grid.ascent = max(grid.ascent, axis + total / 2)
        grid.descent = max(grid.descent, total / 2 - axis)

        guard !array.open.isEmpty || !array.close.isEmpty else {
            grid.kind = .ordinary
            return grid
        }
        let padding = size * 0.15
        let height = total + size * 0.2
        var out = MathBox()
        var x: CGFloat = 0
        if !array.open.isEmpty {
            let box = delimiter(array.open, height: height, context, forcePath: true)
            out.place(box, x: 0)
            x = box.width + padding
        }
        out.place(grid, x: x)
        x += grid.width
        if !array.close.isEmpty {
            let box = delimiter(array.close, height: height, context, forcePath: true)
            out.place(box, x: x + padding)
            x += padding + box.width
        }
        out.width = x
        out.kind = .ordinary
        return out
    }
}

/// The atom class of a delimiter glyph.
private enum MathParserKind {
    static func kind(of text: String) -> MathAtomKind {
        if "([{⟨⌈⌊".contains(text) { return .open }
        if ")]}⟩⌉⌋".contains(text) { return .close }
        return .ordinary
    }
}

/// System serif fonts for formulas, measured with Core Text.
final class MathFonts {
    private var cache: [String: CTFont] = [:]
    /// Height of the math axis (the middle of `+` and `−`), as a fraction of the font size.
    private(set) lazy var axisRatio: CGFloat = {
        let plus = glyph("+", size: 100, italic: false, bold: false)
        return (plus.ascent - plus.descent) / 2 / 100
    }()

    func font(size: CGFloat, italic: Bool, bold: Bool) -> CTFont {
        let key = "\(size)-\(italic)-\(bold)"
        if let font = cache[key] { return font }
        let font = Self.makeFont(size: size, italic: italic, bold: bold)
        cache[key] = font
        return font
    }

    private static func makeFont(size: CGFloat, italic: Bool, bold: Bool) -> CTFont {
        #if canImport(UIKit)
        var descriptor = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular).fontDescriptor
        descriptor = descriptor.withDesign(.serif) ?? descriptor
        if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) ?? descriptor }
        return UIFont(descriptor: descriptor, size: size) as CTFont
        #else
        var descriptor = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular).fontDescriptor
        descriptor = descriptor.withDesign(.serif) ?? descriptor
        if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
        return (NSFont(descriptor: descriptor, size: size) ?? NSFont.systemFont(ofSize: size)) as CTFont
        #endif
    }

    func glyph(_ text: String, size: CGFloat, italic: Bool, bold: Bool) -> MathBox {
        guard !text.isEmpty else { return MathBox() }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size: size, italic: italic, bold: bold),
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        var box = MathBox()
        box.width = advance
        if !bounds.isNull {
            box.ascent = max(bounds.maxY, 0)
            box.descent = max(-bounds.minY, 0)
            if italic { box.italicCorrection = max(0, bounds.maxX - advance) + size * 0.03 }
        }
        box.items = [.glyph(line, .zero)]
        return box
    }
}

/// A formula drawn with ``MathTypesetter``.
struct MathFormulaView: View {
    let node: MathNode
    var display = true
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 20
    @Environment(\.markdownTheme) private var theme

    var body: some View {
        let box = MathTypesetter(baseSize: size).layout(node, display: display)
        let color = theme.textColor ?? Color.primary
        Canvas { context, _ in
            let resolved = color.resolve(in: context.environment)
            let shading = GraphicsContext.Shading.color(Color(resolved))
            context.translateBy(x: 0, y: box.ascent)
            for item in box.items {
                switch item {
                case .rule(let rect): context.fill(Path(rect), with: shading)
                case .stroke(let path, let width):
                    context.stroke(path, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                case .glyph(let line, let point):
                    context.withCGContext { cg in
                        cg.saveGState()
                        cg.setFillColor(resolved.cgColor)
                        cg.textMatrix = .identity
                        cg.translateBy(x: point.x, y: point.y)
                        cg.scaleBy(x: 1, y: -1)
                        cg.textPosition = .zero
                        CTLineDraw(line, cg)
                        cg.restoreGState()
                    }
                }
            }
        }
        .frame(width: max(box.width, 1), height: max(box.height, 1))
    }
}
