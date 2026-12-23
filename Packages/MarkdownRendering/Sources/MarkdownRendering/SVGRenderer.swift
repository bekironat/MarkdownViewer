import CoreGraphics
import CoreText
import Foundation

/// Draws SVG images (logos, badges, diagrams in READMEs) without a web view.
///
/// Supports shapes, paths (every command, arcs included), groups and transforms, `<use>`,
/// linear and radial gradients, clip paths, simple `<style>` rules (tag, `.class` and `#id`
/// selectors) and text. Filters, masks, patterns and embedded images are skipped. Nothing outside
/// the file is ever loaded, entity declarations are refused, and element count, nesting, `<use>`
/// depth and drawing time are capped, so a hostile file can't exhaust memory or time.
enum SVGRenderer {
    static let maxBytes = 2 * 1024 * 1024
    static let maxElements = 20_000
    static let maxDepth = 64
    static let maxDrawOperations = 50_000
    /// Drawing stops here and the image keeps what was drawn. The counts above don't limit how long
    /// each operation takes, and a few kilobytes can ask for thousands of full-size layers.
    static let maxDrawTime: Duration = .seconds(4)

    /// Whether `data` looks like an SVG document.
    static func isSVG(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(2048), as: UTF8.self).lowercased()
        return head.contains("<svg")
    }

    /// The image rasterized at up to `maxPixelSize` on its longest side, and its size in points.
    static func rasterize(_ data: Data, maxPixelSize: Int) -> (CGImage, CGSize)? {
        guard data.count <= maxBytes, let document = SVGDocument(data: data) else { return nil }
        let size = document.size
        guard size.width >= 1, size.height >= 1, size.width <= 20_000, size.height <= 20_000 else { return nil }
        // At least 3× for sharp small badges, no more than the pixel limit allows.
        let scale = min(3, CGFloat(maxPixelSize) / max(size.width, size.height))
        let pixelWidth = max(1, Int((size.width * scale).rounded(.up)))
        let pixelHeight = max(1, Int((size.height * scale).rounded(.up)))
        guard let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        document.draw(in: context)
        guard let image = context.makeImage() else { return nil }
        return (image, size)
    }
}

// MARK: - Document tree

final class SVGElement {
    let name: String
    var attributes: [String: String]
    var children: [SVGElement] = []
    var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    subscript(_ key: String) -> String? { attributes[key] }
    var href: String? { attributes["href"] ?? attributes["xlink:href"] }
}

private final class SVGTreeBuilder: NSObject, XMLParserDelegate {
    var root: SVGElement?
    var stack: [SVGElement] = []
    var count = 0
    var failed = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        count += 1
        guard count <= SVGRenderer.maxElements, stack.count < SVGRenderer.maxDepth else {
            failed = true
            parser.abortParsing()
            return
        }
        let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let element = SVGElement(name: name, attributes: attributeDict)
        if let parent = stack.last { parent.children.append(element) } else { root = element }
        stack.append(element)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let current = stack.last, current.name == "text" || current.name == "tspan" || current.name == "style" else { return }
        current.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let current = stack.last, current.name == "style" else { return }
        current.text += String(decoding: CDATABlock, as: UTF8.self)
    }
}

// MARK: - Style

enum SVGPaint {
    case none
    case color(CGColor)
    case reference(String)
    case current
}

struct SVGStyle {
    var fill: SVGPaint = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    var stroke: SVGPaint = .none
    var strokeWidth: CGFloat = 1
    var fillOpacity: CGFloat = 1
    var strokeOpacity: CGFloat = 1
    var evenOdd = false
    var lineCap: CGLineCap = .butt
    var lineJoin: CGLineJoin = .miter
    var miterLimit: CGFloat = 4
    var dashes: [CGFloat] = []
    var color = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    var fontSize: CGFloat = 16
    var fontFamily = "sans-serif"
    var bold = false
    var italic = false
    var textAnchor = "start"
    var hidden = false
}

// MARK: - Document

final class SVGDocument {
    let root: SVGElement
    let size: CGSize
    private let viewBox: CGRect?
    private let preserveAspectRatio: String
    private var ids: [String: SVGElement] = [:]
    private var rules: [(selector: String, properties: [String: String])] = []
    private var operations = 0
    private var deadline: ContinuousClock.Instant?

    /// Counts one more element drawn or clipped to; false once the file has used up its share, or
    /// the image is no longer wanted.
    private func mayContinue(depth: Int) -> Bool {
        guard depth < SVGRenderer.maxDepth, operations < SVGRenderer.maxDrawOperations, !Task.isCancelled,
              deadline.map({ ContinuousClock.now < $0 }) ?? true else { return false }
        operations += 1
        return true
    }

    init?(data: Data) {
        // Entity declarations are the classic route to XML expansion attacks; SVG never needs them.
        if data.range(of: Data("<!ENTITY".utf8)) != nil || data.range(of: Data("<!entity".utf8)) != nil { return nil }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        let builder = SVGTreeBuilder()
        parser.delegate = builder
        parser.parse()
        guard !builder.failed, let root = builder.root, root.name == "svg" else { return nil }
        self.root = root

        var box: CGRect?
        if let values = root["viewBox"].map(SVGParse.numbers), values.count == 4, values[2] > 0, values[3] > 0 {
            box = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
        }
        viewBox = box
        preserveAspectRatio = root["preserveAspectRatio"] ?? "xMidYMid meet"
        func absolute(_ key: String) -> CGFloat? {
            guard let raw = root[key], !raw.hasSuffix("%") else { return nil }
            return SVGParse.length(raw, relativeTo: 0)
        }
        let width = absolute("width")
        let height = absolute("height")
        switch (width, height, box) {
        case let (w?, h?, _): size = CGSize(width: w, height: h)
        case let (w?, nil, b?): size = CGSize(width: w, height: w * b.height / b.width)
        case let (nil, h?, b?): size = CGSize(width: h * b.width / b.height, height: h)
        case let (nil, nil, b?): size = b.size
        default: size = CGSize(width: width ?? 300, height: height ?? 150)
        }
        index(root)
    }

    private func index(_ element: SVGElement) {
        if let id = element["id"], ids[id] == nil { ids[id] = element }
        if element.name == "style" { rules += SVGParse.styleSheet(element.text) }
        element.children.forEach(index)
    }

    func draw(in context: CGContext) {
        deadline = .now + SVGRenderer.maxDrawTime
        if let viewBox {
            let sx = size.width / viewBox.width, sy = size.height / viewBox.height
            if preserveAspectRatio.hasPrefix("none") {
                context.scaleBy(x: sx, y: sy)
            } else {
                let s = preserveAspectRatio.contains("slice") ? max(sx, sy) : min(sx, sy)
                let align = preserveAspectRatio.split(separator: " ").first.map(String.init) ?? "xMidYMid"
                let dx: CGFloat = align.contains("xMin") ? 0 : align.contains("xMax") ? size.width - viewBox.width * s : (size.width - viewBox.width * s) / 2
                let dy: CGFloat = align.contains("YMin") ? 0 : align.contains("YMax") ? size.height - viewBox.height * s : (size.height - viewBox.height * s) / 2
                context.translateBy(x: dx, y: dy)
                context.scaleBy(x: s, y: s)
            }
            context.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        }
        drawChildren(of: root, in: context, style: style(for: root, inheriting: SVGStyle()), depth: 0)
    }

    private var viewport: CGSize { viewBox?.size ?? size }

    // MARK: Style resolution

    private func properties(of element: SVGElement) -> [String: String] {
        var properties = element.attributes
        for rule in rules where SVGParse.matches(rule.selector, element) {
            properties.merge(rule.properties) { _, new in new }
        }
        if let inline = element["style"] {
            properties.merge(SVGParse.declarations(inline)) { _, new in new }
        }
        return properties
    }

    private func style(for element: SVGElement, inheriting parent: SVGStyle) -> SVGStyle {
        var style = parent
        let p = properties(of: element)
        if let color = p["color"].flatMap(SVGParse.color) { style.color = color }
        if let fill = p["fill"] { style.fill = SVGParse.paint(fill) ?? style.fill }
        if let stroke = p["stroke"] { style.stroke = SVGParse.paint(stroke) ?? style.stroke }
        if let width = p["stroke-width"].flatMap({ SVGParse.length($0, relativeTo: diagonal) }) { style.strokeWidth = width }
        if let value = p["fill-opacity"].flatMap(SVGParse.fraction) { style.fillOpacity = value }
        if let value = p["stroke-opacity"].flatMap(SVGParse.fraction) { style.strokeOpacity = value }
        if let rule = p["fill-rule"] { style.evenOdd = rule == "evenodd" }
        if let cap = p["stroke-linecap"] { style.lineCap = cap == "round" ? .round : cap == "square" ? .square : .butt }
        if let join = p["stroke-linejoin"] { style.lineJoin = join == "round" ? .round : join == "bevel" ? .bevel : .miter }
        if let limit = p["stroke-miterlimit"].flatMap(Double.init) { style.miterLimit = CGFloat(limit) }
        if let dash = p["stroke-dasharray"] { style.dashes = dash == "none" ? [] : SVGParse.numbers(dash).filter { $0 >= 0 } }
        if let size = p["font-size"].flatMap({ SVGParse.length($0, relativeTo: parent.fontSize) }) { style.fontSize = size }
        if let family = p["font-family"] { style.fontFamily = family }
        if let weight = p["font-weight"] { style.bold = weight == "bold" || weight == "bolder" || (Int(weight) ?? 400) >= 600 }
        if let fontStyle = p["font-style"] { style.italic = fontStyle == "italic" || fontStyle == "oblique" }
        if let anchor = p["text-anchor"] { style.textAnchor = anchor }
        if let font = p["font"] {
            // Shorthand like "bold 11px Verdana": take the size and family.
            for part in font.split(separator: " ") where part.hasSuffix("px") || part.hasSuffix("pt") {
                if let size = SVGParse.length(String(part), relativeTo: parent.fontSize) { style.fontSize = size }
            }
            if font.contains("bold") { style.bold = true }
        }
        style.hidden = p["display"] == "none" || p["visibility"] == "hidden"
        return style
    }

    private var diagonal: CGFloat { sqrt(viewport.width * viewport.width + viewport.height * viewport.height) / sqrt(2) }

    // MARK: Drawing

    private func drawChildren(of element: SVGElement, in context: CGContext, style: SVGStyle, depth: Int) {
        for child in element.children { draw(child, in: context, inheriting: style, depth: depth + 1) }
    }

    private func draw(_ element: SVGElement, in context: CGContext, inheriting parent: SVGStyle, depth: Int) {
        guard mayContinue(depth: depth) else { return }
        switch element.name {
        case "defs", "clipPath", "linearGradient", "radialGradient", "style", "title", "desc", "metadata", "mask",
             "pattern", "filter", "symbol", "marker", "image", "foreignObject", "script":
            return
        default: break
        }
        let style = style(for: element, inheriting: parent)
        guard !style.hidden else { return }
        let p = properties(of: element)

        context.saveGState()
        defer { context.restoreGState() }
        if let transform = element["transform"] { context.concatenate(SVGParse.transform(transform)) }
        if let clip = p["clip-path"].flatMap(SVGParse.reference), let clipElement = ids[clip] {
            let path = clipPath(clipElement)
            if path.isEmpty { return }
            context.addPath(path)
            context.clip(using: clipElement.children.first.map { properties(of: $0)["clip-rule"] == "evenodd" } == true ? .evenOdd : .winding)
        }
        let opacity = p["opacity"].flatMap(SVGParse.fraction) ?? 1
        if opacity <= 0 { return }
        let layered = opacity < 1
        if layered {
            context.setAlpha(opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer { if layered { context.endTransparencyLayer() } }

        switch element.name {
        case "svg", "g", "a", "switch":
            if element.name == "svg", depth > 0 {
                // A nested <svg> is a positioned viewport.
                let x = element["x"].flatMap { SVGParse.length($0, relativeTo: viewport.width) } ?? 0
                let y = element["y"].flatMap { SVGParse.length($0, relativeTo: viewport.height) } ?? 0
                context.translateBy(x: x, y: y)
            }
            if element.name == "switch", let first = element.children.first {
                draw(first, in: context, inheriting: style, depth: depth + 1)
            } else {
                drawChildren(of: element, in: context, style: style, depth: depth)
            }
        case "use":
            guard let target = element.href.flatMap({ $0.hasPrefix("#") ? String($0.dropFirst()) : nil }).flatMap({ ids[$0] }),
                  target !== element else { return }
            let x = element["x"].flatMap { SVGParse.length($0, relativeTo: viewport.width) } ?? 0
            let y = element["y"].flatMap { SVGParse.length($0, relativeTo: viewport.height) } ?? 0
            context.translateBy(x: x, y: y)
            if target.name == "symbol" {
                drawChildren(of: target, in: context, style: self.style(for: target, inheriting: style), depth: depth + 1)
            } else {
                draw(target, in: context, inheriting: style, depth: depth + 4)
            }
        case "text":
            drawText(element, in: context, style: style)
        default:
            guard let path = shape(element) else { return }
            paint(path, style: style, in: context)
        }
    }

    /// The outline of a basic shape or path, in its own coordinates.
    private func shape(_ element: SVGElement) -> CGPath? {
        func length(_ key: String, _ relative: CGFloat) -> CGFloat {
            element[key].flatMap { SVGParse.length($0, relativeTo: relative) } ?? 0
        }
        let w = viewport.width, h = viewport.height
        switch element.name {
        case "rect":
            let rect = CGRect(x: length("x", w), y: length("y", h), width: length("width", w), height: length("height", h))
            guard rect.width > 0, rect.height > 0 else { return nil }
            var rx = element["rx"].flatMap { SVGParse.length($0, relativeTo: w) }
            var ry = element["ry"].flatMap { SVGParse.length($0, relativeTo: h) }
            if rx == nil { rx = ry }
            if ry == nil { ry = rx }
            let cornerWidth = min(max(rx ?? 0, 0), rect.width / 2), cornerHeight = min(max(ry ?? 0, 0), rect.height / 2)
            return cornerWidth > 0 && cornerHeight > 0
                ? CGPath(roundedRect: rect, cornerWidth: cornerWidth, cornerHeight: cornerHeight, transform: nil)
                : CGPath(rect: rect, transform: nil)
        case "circle":
            let r = length("r", diagonal)
            guard r > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: length("cx", w) - r, y: length("cy", h) - r, width: r * 2, height: r * 2), transform: nil)
        case "ellipse":
            let rx = length("rx", w), ry = length("ry", h)
            guard rx > 0, ry > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: length("cx", w) - rx, y: length("cy", h) - ry, width: rx * 2, height: ry * 2), transform: nil)
        case "line":
            let path = CGMutablePath()
            path.move(to: CGPoint(x: length("x1", w), y: length("y1", h)))
            path.addLine(to: CGPoint(x: length("x2", w), y: length("y2", h)))
            return path
        case "polyline", "polygon":
            let values = SVGParse.numbers(element["points"] ?? "")
            guard values.count >= 4 else { return nil }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: values[0], y: values[1]))
            for i in stride(from: 2, to: values.count - 1, by: 2) { path.addLine(to: CGPoint(x: values[i], y: values[i + 1])) }
            if element.name == "polygon" { path.closeSubpath() }
            return path
        case "path":
            return element["d"].flatMap(SVGPathParser.path)
        default:
            return nil
        }
    }

    /// The union of a `<clipPath>`'s shapes, with their transforms.
    private func clipPath(_ element: SVGElement) -> CGPath {
        let path = CGMutablePath()
        let transform = element["transform"].map(SVGParse.transform) ?? .identity
        func add(_ child: SVGElement, _ parentTransform: CGAffineTransform, depth: Int) {
            guard mayContinue(depth: depth) else { return }   // a `<use>` can lead back to itself
            var t = parentTransform
            if let own = child["transform"] { t = SVGParse.transform(own).concatenating(t) }
            if child.name == "use", let target = child.href.flatMap({ ids[String($0.dropFirst())] }), target !== child, target.name != "use" {
                add(target, t, depth: depth + 4)
            } else if child.name == "g" {
                child.children.forEach { add($0, t, depth: depth + 1) }
            } else if let shape = shape(child) {
                path.addPath(shape, transform: t)
            }
        }
        element.children.forEach { add($0, transform, depth: 0) }
        return path
    }

    private func paint(_ path: CGPath, style: SVGStyle, in context: CGContext) {
        if case let paint = style.fill, !isNone(paint) {
            fill(path, with: paint, opacity: style.fillOpacity, evenOdd: style.evenOdd, style: style, in: context)
        }
        if !isNone(style.stroke), style.strokeWidth > 0 {
            context.setLineWidth(style.strokeWidth)
            context.setLineCap(style.lineCap)
            context.setLineJoin(style.lineJoin)
            context.setMiterLimit(style.miterLimit)
            if !style.dashes.isEmpty, style.dashes.contains(where: { $0 > 0 }) { context.setLineDash(phase: 0, lengths: style.dashes) }
            let outline = path.copy(strokingWithWidth: style.strokeWidth, lineCap: style.lineCap, lineJoin: style.lineJoin,
                                    miterLimit: style.miterLimit)
            if style.dashes.isEmpty, case .reference = style.stroke {
                fill(outline, with: style.stroke, opacity: style.strokeOpacity, evenOdd: false, style: style, in: context)
            } else if let color = color(style.stroke, style: style) {
                context.setStrokeColor(color.copy(alpha: color.alpha * style.strokeOpacity) ?? color)
                context.addPath(path)
                context.strokePath()
            }
            context.setLineDash(phase: 0, lengths: [])
        }
    }

    private func isNone(_ paint: SVGPaint) -> Bool { if case .none = paint { true } else { false } }

    private func color(_ paint: SVGPaint, style: SVGStyle) -> CGColor? {
        switch paint {
        case .color(let color): color
        case .current: style.color
        case .reference(let id):
            // A gradient used as a solid color (by a dashed stroke): its first stop.
            ids[id].flatMap { gradientStops($0).first?.1 }
        case .none: nil
        }
    }

    private func fill(_ path: CGPath, with paint: SVGPaint, opacity: CGFloat, evenOdd: Bool, style: SVGStyle, in context: CGContext) {
        if case .reference(let id) = paint, let gradient = ids[id], gradient.name.hasSuffix("Gradient") {
            context.saveGState()
            context.addPath(path)
            context.clip(using: evenOdd ? .evenOdd : .winding)
            context.setAlpha(opacity)
            drawGradient(gradient, bounds: path.boundingBoxOfPath, in: context)
            context.restoreGState()
            return
        }
        guard let color = color(paint, style: style) else { return }
        context.setFillColor(color.copy(alpha: color.alpha * opacity) ?? color)
        context.addPath(path)
        context.fillPath(using: evenOdd ? .evenOdd : .winding)
    }

    // MARK: Gradients

    /// Stops, following `href` to a gradient that defines them.
    private func gradientStops(_ element: SVGElement, depth: Int = 0) -> [(CGFloat, CGColor)] {
        let stops = element.children.filter { $0.name == "stop" }
        if stops.isEmpty, depth < 8, let target = element.href.flatMap({ ids[String($0.dropFirst())] }) {
            return gradientStops(target, depth: depth + 1)
        }
        var last: CGFloat = 0
        return stops.map { stop in
            let p = properties(of: stop)
            var offset = p["offset"].flatMap(SVGParse.fraction) ?? 0
            offset = max(offset, last)
            last = offset
            let color = p["stop-color"].flatMap(SVGParse.color) ?? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
            let alpha = p["stop-opacity"].flatMap(SVGParse.fraction) ?? 1
            return (offset, color.copy(alpha: color.alpha * alpha) ?? color)
        }
    }

    /// An attribute of a gradient, following `href` when it isn't set here.
    private func gradientAttribute(_ element: SVGElement, _ key: String, depth: Int = 0) -> String? {
        if let value = element[key] { return value }
        guard depth < 8, let target = element.href.flatMap({ ids[String($0.dropFirst())] }) else { return nil }
        return gradientAttribute(target, key, depth: depth + 1)
    }

    private func drawGradient(_ element: SVGElement, bounds: CGRect, in context: CGContext) {
        let stops = gradientStops(element)
        guard let first = stops.first else { return }
        guard stops.count > 1 else {
            context.setFillColor(first.1)
            context.fill(bounds.insetBy(dx: -1, dy: -1))
            return
        }
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray,
                                        locations: stops.map(\.0)) else { return }
        let userSpace = gradientAttribute(element, "gradientUnits") == "userSpaceOnUse"
        if !userSpace {
            guard bounds.width > 0, bounds.height > 0 else { return }
            context.translateBy(x: bounds.minX, y: bounds.minY)
            context.scaleBy(x: bounds.width, y: bounds.height)
        }
        if let transform = gradientAttribute(element, "gradientTransform") { context.concatenate(SVGParse.transform(transform)) }
        func value(_ key: String, _ fallback: CGFloat, _ relative: CGFloat) -> CGFloat {
            guard let raw = gradientAttribute(element, key) else { return fallback }
            if raw.hasSuffix("%") { return (Double(raw.dropLast()).map { CGFloat($0) / 100 } ?? fallback) * (userSpace ? relative : 1) }
            return SVGParse.length(raw, relativeTo: relative) ?? fallback
        }
        let w = userSpace ? viewport.width : 1, h = userSpace ? viewport.height : 1
        let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        if element.name == "radialGradient" {
            let cx = value("cx", 0.5 * w, w), cy = value("cy", 0.5 * h, h), r = value("r", 0.5 * w, w)
            let fx = value("fx", cx, w), fy = value("fy", cy, h)
            context.drawRadialGradient(gradient, startCenter: CGPoint(x: fx, y: fy), startRadius: 0,
                                       endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: options)
        } else {
            let start = CGPoint(x: value("x1", 0, w), y: value("y1", 0, h))
            let end = CGPoint(x: value("x2", w, w), y: value("y2", 0, h))
            context.drawLinearGradient(gradient, start: start, end: end, options: options)
        }
    }

    // MARK: Text

    private func drawText(_ element: SVGElement, in context: CGContext, style: SVGStyle) {
        var x = element["x"].flatMap { SVGParse.numbers($0).first } ?? 0
        var y = element["y"].flatMap { SVGParse.numbers($0).first } ?? 0
        x += element["dx"].flatMap { SVGParse.numbers($0).first } ?? 0
        y += element["dy"].flatMap { SVGParse.numbers($0).first } ?? 0
        var runs: [(String, SVGStyle, CGFloat?, CGFloat?)] = []
        let own = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { runs.append((own, style, nil, nil)) }
        for span in element.children where span.name == "tspan" {
            let spanStyle = self.style(for: span, inheriting: style)
            let text = span.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !spanStyle.hidden else { continue }
            runs.append((text, spanStyle, span["x"].flatMap { SVGParse.numbers($0).first }, span["y"].flatMap { SVGParse.numbers($0).first }))
        }
        let textLength = element["textLength"].flatMap { SVGParse.length($0, relativeTo: viewport.width) }
        for (text, runStyle, runX, runY) in runs {
            if let runX { x = runX }
            if let runY { y = runY }
            guard let color = color(runStyle.fill, style: runStyle) else { continue }
            let font = Self.font(family: runStyle.fontFamily, size: runStyle.fontSize, bold: runStyle.bold, italic: runStyle.italic)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.copy(alpha: color.alpha * runStyle.fillOpacity) ?? color,
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            var stretch: CGFloat = 1
            if runs.count == 1, let textLength, textLength > 0, width > 0 {
                stretch = textLength / width
                width = textLength
            }
            let start: CGFloat = switch runStyle.textAnchor {
            case "middle": x - width / 2
            case "end": x - width
            default: x
            }
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: start, y: y)
            context.scaleBy(x: stretch, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
            x = start + width
        }
    }

    private static func font(family: String, size: CGFloat, bold: Bool, italic: Bool) -> CTFont {
        let generic: [String: String] = ["sans-serif": "Helvetica", "serif": "Times New Roman", "monospace": "Menlo",
                                         "system-ui": "Helvetica", "cursive": "Snell Roundhand", "fantasy": "Papyrus"]
        var font: CTFont?
        for raw in family.split(separator: ",") {
            let name = raw.trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
            let resolved = generic[name.lowercased()] ?? name
            let candidate = CTFontCreateWithName(resolved as CFString, size, nil)
            if (CTFontCopyFamilyName(candidate) as String).caseInsensitiveCompare(resolved) == .orderedSame
                || (CTFontCopyPostScriptName(candidate) as String).caseInsensitiveCompare(resolved) == .orderedSame {
                font = candidate
                break
            }
        }
        var result = font ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let styled = CTFontCreateCopyWithSymbolicTraits(result, size, nil, traits, traits) { result = styled }
        return result
    }
}

// MARK: - Parsing helpers

enum SVGParse {
    static func numbers(_ text: String) -> [CGFloat] {
        var scanner = SVGNumberScanner(Array(text.utf8))
        var out: [CGFloat] = []
        while let value = scanner.next() { out.append(value) }
        return out
    }

    /// A length in user units; percentages are of `relative`.
    static func length(_ text: String, relativeTo relative: CGFloat) -> CGFloat? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let units: [(String, CGFloat)] = [("px", 1), ("pt", 4.0 / 3), ("pc", 16), ("mm", 3.7795), ("cm", 37.795), ("in", 96), ("em", 16), ("ex", 8)]
        if trimmed.hasSuffix("%") { return Double(trimmed.dropLast()).map { CGFloat($0) / 100 * relative } }
        for (unit, factor) in units where trimmed.hasSuffix(unit) {
            return Double(trimmed.dropLast(unit.count)).map { CGFloat($0) * factor }
        }
        return Double(trimmed).map { CGFloat($0) }
    }

    /// `0.5` or `50%`, clamped to 0…1.
    static func fraction(_ text: String) -> CGFloat? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let value = trimmed.hasSuffix("%") ? Double(trimmed.dropLast()).map { $0 / 100 } : Double(trimmed)
        return value.map { CGFloat(min(max($0, 0), 1)) }
    }

    static func reference(_ text: String) -> String? {
        guard let start = text.range(of: "url(#"), let end = text[start.upperBound...].firstIndex(of: ")") else { return nil }
        return String(text[start.upperBound..<end]).trimmingCharacters(in: CharacterSet(charactersIn: "'\" "))
    }

    static func paint(_ text: String) -> SVGPaint? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "none" || trimmed == "transparent" { return SVGPaint.none }
        if trimmed == "currentColor" { return .current }
        if let id = reference(trimmed) { return .reference(id) }
        return color(trimmed).map(SVGPaint.color)
    }

    static func color(_ text: String) -> CGColor? {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
        }
        if s.hasPrefix("#") {
            let hex = Array(s.dropFirst())
            guard hex.allSatisfy(\.isHexDigit) else { return nil }
            func value(_ chars: ArraySlice<Character>) -> CGFloat { CGFloat(Int(String(chars), radix: 16) ?? 0) }
            switch hex.count {
            case 3: return rgb(value(hex[0...0]) * 17, value(hex[1...1]) * 17, value(hex[2...2]) * 17)
            case 4: return rgb(value(hex[0...0]) * 17, value(hex[1...1]) * 17, value(hex[2...2]) * 17, value(hex[3...3]) * 17 / 255)
            case 6: return rgb(value(hex[0...1]), value(hex[2...3]), value(hex[4...5]))
            case 8: return rgb(value(hex[0...1]), value(hex[2...3]), value(hex[4...5]), value(hex[6...7]) / 255)
            default: return nil
            }
        }
        if s.hasPrefix("rgb"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")") {
            let parts = s[s.index(after: open)..<close].split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            let values = parts.map { part -> CGFloat in
                part.hasSuffix("%") ? CGFloat(Double(part.dropLast()) ?? 0) * 2.55 : CGFloat(Double(part) ?? 0)
            }
            guard values.count >= 3 else { return nil }
            var alpha: CGFloat = 1
            if parts.count >= 4 { alpha = parts[3].hasSuffix("%") ? values[3] / 255 : values[3] }
            return rgb(values[0], values[1], values[2], min(max(alpha, 0), 1))
        }
        if let hex = namedColors[s] { return color("#" + hex) }
        return nil
    }

    static let namedColors: [String: String] = [
        "black": "000000", "white": "ffffff", "red": "ff0000", "green": "008000", "blue": "0000ff", "yellow": "ffff00",
        "orange": "ffa500", "purple": "800080", "gray": "808080", "grey": "808080", "silver": "c0c0c0", "maroon": "800000",
        "olive": "808000", "lime": "00ff00", "aqua": "00ffff", "cyan": "00ffff", "teal": "008080", "navy": "000080",
        "fuchsia": "ff00ff", "magenta": "ff00ff", "pink": "ffc0cb", "brown": "a52a2a", "gold": "ffd700", "indigo": "4b0082",
        "violet": "ee82ee", "coral": "ff7f50", "salmon": "fa8072", "tomato": "ff6347", "crimson": "dc143c",
        "darkgray": "a9a9a9", "darkgrey": "a9a9a9", "lightgray": "d3d3d3", "lightgrey": "d3d3d3", "dimgray": "696969",
        "whitesmoke": "f5f5f5", "gainsboro": "dcdcdc", "darkblue": "00008b", "darkgreen": "006400", "darkred": "8b0000",
        "lightblue": "add8e6", "lightgreen": "90ee90", "skyblue": "87ceeb", "steelblue": "4682b4", "royalblue": "4169e1",
        "dodgerblue": "1e90ff", "deepskyblue": "00bfff", "forestgreen": "228b22", "seagreen": "2e8b57", "limegreen": "32cd32",
        "orangered": "ff4500", "darkorange": "ff8c00", "khaki": "f0e68c", "beige": "f5f5dc", "ivory": "fffff0",
        "lavender": "e6e6fa", "plum": "dda0dd", "orchid": "da70d6", "tan": "d2b48c", "chocolate": "d2691e",
        "sienna": "a0522d", "slategray": "708090", "slategrey": "708090", "darkslategray": "2f4f4f", "midnightblue": "191970",
        "turquoise": "40e0d0", "aquamarine": "7fffd4", "mintcream": "f5fffa", "honeydew": "f0fff0", "aliceblue": "f0f8ff",
        "ghostwhite": "f8f8ff", "snow": "fffafa", "seashell": "fff5ee", "linen": "faf0e6", "firebrick": "b22222",
        "goldenrod": "daa520", "darkviolet": "9400d3", "mediumpurple": "9370db", "rebeccapurple": "663399",
    ]

    /// `a: b; c: d`
    static func declarations(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for declaration in text.split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let key = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = declaration[declaration.index(after: colon)...]
                .replacingOccurrences(of: "!important", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { out[key] = value }
        }
        return out
    }

    /// Simple rules: `rect, .badge, #logo { fill: red }`. At-rules and comments are skipped.
    static func styleSheet(_ css: String) -> [(selector: String, properties: [String: String])] {
        var text = ""
        var rest = css[...]
        while let start = rest.range(of: "/*"), let end = rest[start.upperBound...].range(of: "*/") {
            text += rest[..<start.lowerBound]
            rest = rest[end.upperBound...]
        }
        text += rest
        var out: [(String, [String: String])] = []
        for block in text.split(separator: "}") {
            guard let open = block.firstIndex(of: "{") else { continue }
            let selectors = block[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !selectors.hasPrefix("@") else { continue }
            let properties = declarations(String(block[block.index(after: open)...]))
            for selector in selectors.split(separator: ",") {
                out.append((selector.trimmingCharacters(in: .whitespacesAndNewlines), properties))
            }
        }
        return out
    }

    /// Whether a simple selector (`tag`, `.class`, `#id`, `tag.class`) matches.
    static func matches(_ selector: String, _ element: SVGElement) -> Bool {
        guard !selector.contains(" "), !selector.contains(">"), !selector.contains(":"), !selector.contains("[") else { return false }
        if selector == "*" { return true }
        if selector.hasPrefix("#") { return element["id"] == String(selector.dropFirst()) }
        let parts = selector.split(separator: ".", omittingEmptySubsequences: false)
        if let tag = parts.first, !tag.isEmpty, tag != element.name { return false }
        let classes = Set((element["class"] ?? "").split(separator: " ").map(String.init))
        return parts.dropFirst().allSatisfy { classes.contains(String($0)) }
    }

    static func transform(_ text: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "("), let close = rest[open...].firstIndex(of: ")") {
            let name = rest[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t"))
            let v = numbers(String(rest[rest.index(after: open)..<close]))
            var t = CGAffineTransform.identity
            switch name {
            case "matrix" where v.count == 6: t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            case "translate" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
            case "scale" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
            case "rotate" where !v.isEmpty:
                let angle = v[0] * .pi / 180
                if v.count >= 3 {
                    t = CGAffineTransform(translationX: v[1], y: v[2]).rotated(by: angle).translatedBy(x: -v[1], y: -v[2])
                } else {
                    t = CGAffineTransform(rotationAngle: angle)
                }
            case "skewX" where !v.isEmpty: t = CGAffineTransform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY" where !v.isEmpty: t = CGAffineTransform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: break
            }
            // Transforms in the list apply right to left to the content.
            result = t.concatenating(result)
            rest = rest[rest.index(after: close)...]
        }
        return result
    }
}

/// Reads SVG numbers, which may run together: `1.5.5` is 1.5 and .5, `1-2` is 1 and −2.
struct SVGNumberScanner {
    let bytes: [UInt8]
    var index = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func skipSeparators() {
        while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D, 0x2C].contains(bytes[index]) { index += 1 }
    }

    mutating func next() -> CGFloat? {
        skipSeparators()
        let start = index
        if index < bytes.count, bytes[index] == 0x2B || bytes[index] == 0x2D { index += 1 }
        var digits = false, dot = false
        while index < bytes.count {
            let c = bytes[index]
            if c >= 0x30 && c <= 0x39 { digits = true; index += 1 }
            else if c == 0x2E && !dot { dot = true; index += 1 }
            else { break }
        }
        guard digits else { index = start; return nil }
        if index < bytes.count, bytes[index] == 0x65 || bytes[index] == 0x45 {
            var k = index + 1
            if k < bytes.count, bytes[k] == 0x2B || bytes[k] == 0x2D { k += 1 }
            if k < bytes.count, bytes[k] >= 0x30 && bytes[k] <= 0x39 {
                index = k
                while index < bytes.count, bytes[index] >= 0x30 && bytes[index] <= 0x39 { index += 1 }
            }
        }
        return Double(String(decoding: bytes[start..<index], as: UTF8.self)).map { CGFloat($0) }
    }

    /// A single `0` or `1` flag, which arcs may write without separators (`a1 1 0 00 1 1`).
    mutating func flag() -> Bool? {
        skipSeparators()
        guard index < bytes.count, bytes[index] == 0x30 || bytes[index] == 0x31 else { return nil }
        defer { index += 1 }
        return bytes[index] == 0x31
    }

    mutating func command() -> UInt8? {
        skipSeparators()
        guard index < bytes.count else { return nil }
        let c = bytes[index]
        if (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) { index += 1; return c }
        return nil
    }

    var atEnd: Bool { mutating get { skipSeparators(); return index >= bytes.count } }
}

/// Path data (`d`), with every command including arcs. Stops at the first error, keeping what
/// came before, as browsers do.
enum SVGPathParser {
    static let maxCommands = 200_000

    static func path(_ data: String) -> CGPath? {
        var scanner = SVGNumberScanner(Array(data.utf8))
        let path = CGMutablePath()
        var current = CGPoint.zero, start = CGPoint.zero
        var lastControl: CGPoint?
        var lastCommand: UInt8 = 0
        var command: UInt8 = 0
        var count = 0
        while !scanner.atEnd, count < maxCommands {
            count += 1
            if let c = scanner.command() { command = c } else if command == 0 { break }
            // After a moveto, extra pairs are linetos.
            let relative = command >= 0x61
            func point() -> CGPoint? {
                guard let x = scanner.next(), let y = scanner.next() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            switch command | 0x20 {
            case 0x6D: // m
                guard let p = point() else { return path }
                path.move(to: p)
                current = p
                start = p
                command = relative ? 0x6C : 0x4C
                lastControl = nil
            case 0x6C: // l
                guard let p = point() else { return path }
                if path.isEmpty { path.move(to: current) }
                path.addLine(to: p)
                current = p
                lastControl = nil
            case 0x68: // h
                guard let x = scanner.next() else { return path }
                if path.isEmpty { path.move(to: current) }
                current.x = relative ? current.x + x : x
                path.addLine(to: current)
                lastControl = nil
            case 0x76: // v
                guard let y = scanner.next() else { return path }
                if path.isEmpty { path.move(to: current) }
                current.y = relative ? current.y + y : y
                path.addLine(to: current)
                lastControl = nil
            case 0x63: // c
                guard let c1 = point(), let c2 = point(), let p = point() else { return path }
                if path.isEmpty { path.move(to: current) }
                path.addCurve(to: p, control1: c1, control2: c2)
                lastControl = c2
                current = p
            case 0x73: // s
                let reflected = [0x63, 0x73].contains(lastCommand | 0x20) ? lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } : nil
                guard let c2 = point(), let p = point() else { return path }
                if path.isEmpty { path.move(to: current) }
                path.addCurve(to: p, control1: reflected ?? current, control2: c2)
                lastControl = c2
                current = p
            case 0x71: // q
                guard let c = point(), let p = point() else { return path }
                if path.isEmpty { path.move(to: current) }
                path.addQuadCurve(to: p, control: c)
                lastControl = c
                current = p
            case 0x74: // t
                let reflected = [0x71, 0x74].contains(lastCommand | 0x20) ? lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } : nil
                guard let p = point() else { return path }
                let c = reflected ?? current
                if path.isEmpty { path.move(to: current) }
                path.addQuadCurve(to: p, control: c)
                lastControl = c
                current = p
            case 0x61: // a
                guard let rx = scanner.next(), let ry = scanner.next(), let rotation = scanner.next(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = point() else { return path }
                if path.isEmpty { path.move(to: current) }
                addArc(to: path, from: current, to: p, rx: abs(rx), ry: abs(ry), rotation: rotation, large: large, sweep: sweep)
                current = p
                lastControl = nil
            case 0x7A: // z
                path.closeSubpath()
                current = start
                lastControl = nil
            default:
                return path
            }
            lastCommand = command
        }
        return path
    }

    /// An SVG elliptical arc as Bézier curves (SVG spec, appendix F.6).
    static func addArc(to path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx inRx: CGFloat, ry inRy: CGFloat,
                       rotation: CGFloat, large: Bool, sweep: Bool) {
        guard p0 != p1 else { return }
        var rx = inRx, ry = inRy
        guard rx > 0, ry > 0 else { path.addLine(to: p1); return }
        let phi = rotation * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy, y1 = -sinPhi * dx + cosPhi * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = denominator == 0 ? 0 : sqrt(max(0, numerator / denominator))
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry, cy1 = -factor * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (p0.x + p1.x) / 2
        let cy = sinPhi * cx1 + cosPhi * cy1 + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
            return a
        }
        let theta1 = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep && delta > 0 { delta -= 2 * .pi } else if sweep && delta < 0 { delta += 2 * .pi }
        let segments = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let step = delta / CGFloat(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        func pointAt(_ t: CGFloat) -> (CGPoint, CGPoint) {
            let cosT = cos(t), sinT = sin(t)
            let p = CGPoint(x: cx + rx * cosT * cosPhi - ry * sinT * sinPhi, y: cy + rx * cosT * sinPhi + ry * sinT * cosPhi)
            let d = CGPoint(x: -rx * sinT * cosPhi - ry * cosT * sinPhi, y: -rx * sinT * sinPhi + ry * cosT * cosPhi)
            return (p, d)
        }
        var t = theta1
        for _ in 0..<segments {
            let (a, da) = pointAt(t)
            let (b, db) = pointAt(t + step)
            path.addCurve(to: b, control1: CGPoint(x: a.x + k * da.x, y: a.y + k * da.y),
                          control2: CGPoint(x: b.x - k * db.x, y: b.y - k * db.y))
            t += step
        }
    }
}
