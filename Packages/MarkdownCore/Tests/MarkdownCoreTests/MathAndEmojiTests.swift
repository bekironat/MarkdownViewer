import Foundation
import Testing
@testable import MarkdownCore

@Suite("Emoji shortcodes")
struct EmojiTests {
    static func inlines(_ source: String) -> [MarkdownInline] {
        guard case .paragraph(let inlines)? = MarkdownParser.parse(source).blocks.first else { return [] }
        return inlines
    }

    @Test func knownShortcodesBecomeEmoji() {
        #expect(Self.inlines("Ship it :rocket: :+1: :tada:") == [.text("Ship it 🚀 👍 🎉")])
    }

    @Test(arguments: ["12:30:00", ":not_a_real_emoji:", "a : b :", "::", ":smile"])
    func otherColonsStayText(source: String) {
        #expect(Self.inlines(source) == [.text(source)])
    }

    @Test func notInsideCode() {
        #expect(Self.inlines("`:rocket:`") == [.code(":rocket:")])
    }

    @Test func tableIsLoaded() {
        #expect(EmojiTable.shortcodes.count > 1500)
        #expect(EmojiTable.shortcodes["heart"] == "❤️")
    }
}

@Suite("Math")
struct MathTests {
    static func inlines(_ source: String) -> [MarkdownInline] { EmojiTests.inlines(source) }

    @Test func inlineDollarMath() {
        #expect(Self.inlines("Energy $E = mc^2$ here") == [.text("Energy "), .math("E = mc^2"), .text(" here")])
    }

    @Test func backtickDollarMath() {
        #expect(Self.inlines("$`a $ b`$") == [.math("a $ b")])
    }

    @Test func doubleDollarInline() {
        #expect(Self.inlines("so $$x+y$$ ok") == [.text("so "), .math("x+y"), .text(" ok")])
    }

    @Test(arguments: ["It costs $5 and $10.", "$ x$", "a $b $c", "price: $3", "\\$x$"])
    func dollarsThatAreNotMath(source: String) {
        #expect(!Self.inlines(source).contains { if case .math = $0 { true } else { false } })
    }

    @Test func notInsideCodeSpan() {
        #expect(Self.inlines("`$x$`") == [.code("$x$")])
    }

    @Test func displayBlockSingleLine() {
        #expect(MarkdownParser.parse("$$\\sum_i x_i$$").blocks == [.codeBlock(language: "math", code: "\\sum_i x_i")])
    }

    @Test func displayBlockMultiLine() {
        let doc = MarkdownParser.parse("Text\n$$\na^2 + b^2\n= c^2\n$$\nafter")
        #expect(doc.blocks == [
            .paragraph([.text("Text")]),
            .codeBlock(language: "math", code: "a^2 + b^2\n= c^2"),
            .paragraph([.text("after")]),
        ])
    }

    @Test func unclosedDisplayStaysText() {
        let doc = MarkdownParser.parse("$$\na\n\nb")
        #expect(!doc.blocks.contains { if case .codeBlock = $0 { true } else { false } })
    }

    @Test func mathFence() {
        #expect(MarkdownParser.parse("```math\nx^2\n```").blocks == [.codeBlock(language: "math", code: "x^2")])
    }

    @Test func plainTextUsesReadableFormula() {
        let doc = MarkdownParser.parse("Area $\\pi r^2$")
        #expect(doc.blocks[0].plainText == "Area π r2")
    }
}

@Suite("LaTeX to text")
struct LaTeXTextTests {
    @Test(arguments: [
        ("\\alpha + \\beta", "α + β"),
        ("\\frac{a}{b}", "a/b"),
        ("\\frac{a+b}{c}", "(a+b)/c"),
        ("\\sqrt{x}", "√x"),
        ("x \\leq y \\neq z", "x ≤ y ≠ z"),
        ("a - b", "a − b"),
        ("\\mathbb{R}", "ℝ"),
        ("\\sin x", "sin x"),
        ("\\text{if } x", "if x"),
        ("\\left(x\\right)", "(x)"),
        ("\\infty", "∞"),
    ])
    func converts(latex: String, expected: String) {
        #expect(LaTeXText.plainText(latex) == expected)
    }

    @Test func superAndSubscriptLevels() {
        let runs = LaTeXText.runs("x^{2} y_i")
        #expect(runs.contains(.init("2", level: 1)))
        #expect(runs.contains(.init("i", level: -1)))
        #expect(runs.first == .init("x", level: 0))
    }

    @Test func nestedScripts() {
        #expect(LaTeXText.runs("e^{x^2}").contains(.init("2", level: 2)))
    }

    @Test func matrixRowsBecomeLines() {
        let text = LaTeXText.plainText("\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}")
        #expect(text.split(separator: "\n").count == 2)
    }

    @Test func hostileInputIsBounded() {
        let deep = String(repeating: "{", count: 50_000) + "x" + String(repeating: "}", count: 50_000)
        let elapsed = ContinuousClock().measure { _ = LaTeXText.runs(deep) }
        #expect(elapsed < .seconds(2))
        let fracs = String(repeating: "\\frac{", count: 10_000) + "x"
        _ = LaTeXText.runs(fracs)
        _ = LaTeXText.runs("\\begin{matrix}" + String(repeating: "&", count: 10_000))
        _ = LaTeXText.runs("\\")
        _ = LaTeXText.runs("^_^_{")
    }
}
