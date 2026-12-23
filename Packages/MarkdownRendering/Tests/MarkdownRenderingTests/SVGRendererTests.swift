import CoreGraphics
import Foundation
import Testing
@testable import MarkdownRendering

@Suite("SVG renderer")
@MainActor
struct SVGRendererTests {
    /// The color at a point given in the SVG's own units.
    func pixel(_ svg: String, at point: CGPoint) throws -> (r: Int, g: Int, b: Int, a: Int) {
        let (image, size) = try #require(SVGRenderer.rasterize(Data(svg.utf8), maxPixelSize: 512))
        let pixels = SnapshotTests.pixels(image)
        let scale = CGFloat(image.width) / size.width
        let x = Int(point.x * scale), y = Int(point.y * scale)
        let i = (y * image.width + x) * 4
        return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]), Int(pixels[i + 3]))
    }

    @Test func detectsSVG() {
        #expect(SVGRenderer.isSVG(Data(#"<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"/>"#.utf8)))
        #expect(!SVGRenderer.isSVG(Data([0x89, 0x50, 0x4E, 0x47])))
    }

    @Test func sizeComesFromAttributesOrViewBox() throws {
        let sized = try #require(SVGRenderer.rasterize(Data(#"<svg width="40" height="20"/>"#.utf8), maxPixelSize: 512))
        #expect(sized.1 == CGSize(width: 40, height: 20))
        let boxed = try #require(SVGRenderer.rasterize(Data(#"<svg viewBox="0 0 30 10"/>"#.utf8), maxPixelSize: 512))
        #expect(boxed.1 == CGSize(width: 30, height: 10))
        let half = try #require(SVGRenderer.rasterize(Data(#"<svg width="60" viewBox="0 0 30 10"/>"#.utf8), maxPixelSize: 512))
        #expect(half.1 == CGSize(width: 60, height: 20))
    }

    @Test func fillsShapesWithColors() throws {
        let svg = #"""
        <svg width="40" height="20"><rect width="20" height="20" fill="#ff0000"/>
        <circle cx="30" cy="10" r="8" style="fill: rgb(0, 0, 255)"/></svg>
        """#
        let red = try pixel(svg, at: CGPoint(x: 10, y: 10))
        #expect(red.r > 240 && red.g < 10 && red.b < 10)
        let blue = try pixel(svg, at: CGPoint(x: 30, y: 10))
        #expect(blue.b > 240 && blue.r < 10)
        let empty = try pixel(svg, at: CGPoint(x: 39, y: 1))
        #expect(empty.a == 0)
    }

    @Test func appliesTransformsClipsAndStyleSheets() throws {
        let svg = #"""
        <svg width="40" height="20"><style>.on { fill: lime }</style>
        <clipPath id="c"><rect width="20" height="20"/></clipPath>
        <g clip-path="url(#c)"><rect class="on" width="40" height="20"/></g>
        <rect width="10" height="10" fill="navy" transform="translate(25 5)"/></svg>
        """#
        #expect(try pixel(svg, at: CGPoint(x: 5, y: 5)).g > 240, "the class rule colors the rect")
        #expect(try pixel(svg, at: CGPoint(x: 22, y: 2)).a == 0, "the clip hides the rest")
        #expect(try pixel(svg, at: CGPoint(x: 30, y: 10)).b > 100, "translate moves the square")
    }

    @Test func gradientsBlendBetweenStops() throws {
        let svg = #"""
        <svg width="100" height="10"><linearGradient id="g"><stop offset="0" stop-color="#000"/>
        <stop offset="1" stop-color="#fff"/></linearGradient><rect width="100" height="10" fill="url(#g)"/></svg>
        """#
        let left = try pixel(svg, at: CGPoint(x: 2, y: 5)), right = try pixel(svg, at: CGPoint(x: 98, y: 5))
        #expect(left.r < 30 && right.r > 225)
    }

    @Test func pathDataParsesRunTogetherNumbersAndArcs() throws {
        #expect(SVGParse.numbers("1.5.5-2e1,3") == [1.5, 0.5, -20, 3])
        let path = try #require(SVGPathParser.path("M10 10h20v20H10z m5 5 a5 5 0 1 0 10 0 a5 5 0 1 0-10 0"))
        let box = path.boundingBoxOfPath
        #expect(abs(box.minX - 10) < 0.5 && abs(box.maxX - 30) < 0.5 && abs(box.maxY - 30) < 0.5)
        // A path that breaks off keeps what came before, as browsers do.
        #expect(SVGPathParser.path("M0 0 L10 10 L oops")?.boundingBoxOfPath.width == 10)
    }

    @Test func refusesEntitiesAndOversizedDocuments() {
        let entities = #"<!DOCTYPE svg [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;">]><svg width="10" height="10"><text>&b;</text></svg>"#
        #expect(SVGRenderer.rasterize(Data(entities.utf8), maxPixelSize: 64) == nil)
        let deep = "<svg>" + String(repeating: "<g>", count: 100) + String(repeating: "</g>", count: 100) + "</svg>"
        #expect(SVGRenderer.rasterize(Data(deep.utf8), maxPixelSize: 64) == nil)
        let many = "<svg width=\"10\" height=\"10\">" + String(repeating: "<rect/>", count: 30_000) + "</svg>"
        #expect(SVGRenderer.rasterize(Data(many.utf8), maxPixelSize: 64) == nil)
        #expect(SVGRenderer.rasterize(Data(#"<svg width="100000" height="10"/>"#.utf8), maxPixelSize: 64) == nil)
    }

    @Test func useCyclesAndHugePathsFinishQuickly() {
        let cycle = #"""
        <svg width="10" height="10"><g id="a"><use href="#b"/><use href="#b"/></g><g id="b"><use href="#a"/><use href="#a"/></g></svg>
        """#
        let longPath = "<svg width=\"100\" height=\"100\"><path d=\"M0 0" + String(repeating: " l1 1 l-1 -1", count: 100_000) + "\"/></svg>"
        for svg in [cycle, longPath] {
            let elapsed = ContinuousClock().measure { _ = SVGRenderer.rasterize(Data(svg.utf8), maxPixelSize: 256) }
            #expect(elapsed < .seconds(2), "took \(elapsed)")
        }
    }

    /// A clip path whose `<use>` leads back to itself, directly or through others.
    @Test func clipPathCyclesEnd() {
        let own = ##"<svg width="10" height="10"><clipPath id="c"><g id="g"><use href="#g"/></g></clipPath><rect width="9" height="9" clip-path="url(#c)"/></svg>"##
        // Each level uses the next one ten times: 10^12 shapes if nothing stops it.
        let levels = (0..<12).map { n in
            "<g id=\"g\(n)\">" + String(repeating: "<use href=\"#g\(n + 1)\"/>", count: 10) + "</g>"
        }.joined()
        let bomb = "<svg width=\"10\" height=\"10\"><defs>\(levels)<g id=\"g12\"><rect width=\"1\" height=\"1\"/></g></defs>"
            + "<clipPath id=\"c\"><g><use href=\"#g0\"/></g></clipPath><rect width=\"9\" height=\"9\" clip-path=\"url(#c)\"/></svg>"
        for svg in [own, bomb] {
            let elapsed = ContinuousClock().measure { _ = SVGRenderer.rasterize(Data(svg.utf8), maxPixelSize: 64) }
            #expect(elapsed < .seconds(2), "took \(elapsed)")
        }
    }

    @Test func manyStyleCommentsStayLinear() {
        let css = String(repeating: "/**/", count: 200_000) + ".on { fill: lime }"
        var rules: [(selector: String, properties: [String: String])] = []
        let elapsed = ContinuousClock().measure { rules = SVGParse.styleSheet(css) }
        #expect(rules.map(\.selector) == [".on"])
        #expect(elapsed < .seconds(2), "took \(elapsed)")
    }

    /// Thousands of large translucent layers: each is cheap to write and slow to draw.
    @Test func slowDrawingIsCutShort() {
        let layers = String(repeating: "<g opacity=\".5\"><rect width=\"999\" height=\"999\"/></g>", count: 9_000)
        let svg = "<svg width=\"1000\" height=\"1000\">\(layers)</svg>"
        let elapsed = ContinuousClock().measure { _ = SVGRenderer.rasterize(Data(svg.utf8), maxPixelSize: 2048) }
        #expect(elapsed < SVGRenderer.maxDrawTime + .seconds(3), "took \(elapsed)")
    }
}
