import MarkdownCore
import SwiftUI
import Testing
@testable import MarkdownRendering

@Suite("Math typesetter")
@MainActor
struct MathTypesetterTests {
    let typesetter = MathTypesetter(baseSize: 20)

    @Test func fractionsSitOnTheAxis() {
        let fraction = typesetter.layout(MathParser.parse(#"\frac{1}{2}"#))
        let one = typesetter.layout(MathParser.parse("1"))
        #expect(fraction.ascent > one.ascent, "the numerator is raised")
        #expect(fraction.descent > 5, "the denominator hangs below the baseline")
        #expect(fraction.items.contains { if case .rule = $0 { true } else { false } }, "it has a rule")
    }

    @Test func relationsAndBinariesGetSpace() {
        let tight = typesetter.layout(MathParser.parse("ab")).width
        let spaced = typesetter.layout(MathParser.parse("a=b")).width
        let equals = typesetter.layout(MathParser.parse("=")).width
        #expect(spaced > tight + equals + 3, "thick spaces around =")
        // A leading minus is unary: no space after it.
        let unary = typesetter.layout(MathParser.parse("-a")).width
        let minus = typesetter.layout(MathParser.parse("-")).width
        let a = typesetter.layout(MathParser.parse("a")).width
        #expect(unary < minus + a + 1)
    }

    @Test func scriptsAreSmallerAndShifted() {
        let squared = typesetter.layout(MathParser.parse("x^2"))
        let x = typesetter.layout(MathParser.parse("x"))
        #expect(squared.ascent > x.ascent + 3)
        #expect(squared.width < x.width + 14)
    }

    @Test func displayLimitsGoAboveAndBelow() {
        let display = typesetter.layout(MathParser.parse(#"\sum_{i=1}^{n}"#), display: true)
        let inline = typesetter.layout(MathParser.parse(#"\sum_{i=1}^{n}"#), display: false)
        #expect(display.height > inline.height)
        #expect(display.width < inline.width)
    }

    @Test func delimitersGrowWithTheirContent() {
        let small = typesetter.layout(MathParser.parse(#"\left( x \right)"#))
        let tall = typesetter.layout(MathParser.parse(#"\left( \frac{\frac{a}{b}}{\frac{c}{d}} \right)"#))
        #expect(tall.height > small.height * 2)
    }

    @Test func longFormulasLayOutQuickly() {
        let formula = String(repeating: #"\frac{a_i^2}{\sqrt{b}} + "#, count: 400) + "x"
        let elapsed = ContinuousClock().measure { _ = typesetter.layout(MathParser.parse(formula)) }
        #expect(elapsed < .seconds(1), "took \(elapsed)")
    }
}
