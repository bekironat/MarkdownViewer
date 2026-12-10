import Foundation
import Testing
@testable import MarkdownCore

@Suite("Math parser")
struct MathParserTests {
    @Test func fractionsRootsAndScripts() {
        #expect(MathParser.parse(#"\frac{a}{b}"#) == .fraction(.atom("a", .variable), .atom("b", .variable), hasRule: true))
        #expect(MathParser.parse(#"\sqrt[3]{x}"#) == .root(.atom("x", .variable), index: .atom("3", .ordinary)))
        #expect(MathParser.parse("x_i^2") == .scripts(.atom("x", .variable), sup: .atom("2", .ordinary), sub: .atom("i", .variable)))
        #expect(MathParser.parse("f'") == .scripts(.atom("f", .variable), sup: .atom("′", .ordinary), sub: nil))
        #expect(MathParser.parse(#"\sum_{i=1}^n"#) == .scripts(.atom("∑", .largeOperator(limits: true)),
                                                               sup: .atom("n", .variable),
                                                               sub: .row([.atom("i", .variable), .atom("=", .relation), .atom("1", .ordinary)])))
    }

    @Test func atomsGetTheirClass() {
        #expect(MathParser.parse("a-b") == .row([.atom("a", .variable), .atom("−", .binary), .atom("b", .variable)]))
        #expect(MathParser.parse(#"x \leq y"#) == .row([.atom("x", .variable), .atom("≤", .relation), .atom("y", .variable)]))
        #expect(MathParser.parse(#"\sin x"#) == .row([.atom("sin", .function(limits: false)), .atom("x", .variable)]))
        #expect(MathParser.parse(#"\lim"#) == .atom("lim", .function(limits: true)))
        #expect(MathParser.parse(#"\mathbb{R}"#) == .atom("ℝ", .ordinary))
        #expect(MathParser.parse(#"\text{if } x"#) == .row([.text("if "), .atom("x", .variable)]))
    }

    @Test func delimitersAndAccents() {
        #expect(MathParser.parse(#"\left( x \right]"#) == .fenced(open: "(", .atom("x", .variable), close: "]"))
        #expect(MathParser.parse(#"\left\langle x \right."#) == .fenced(open: "⟨", .atom("x", .variable), close: ""))
        #expect(MathParser.parse(#"\Big("#) == .delimiter("(", size: 2))
        #expect(MathParser.parse(#"\hat{x}"#) == .accent(.hat, .atom("x", .variable)))
        #expect(MathParser.parse(#"\binom{n}{k}"#) == .fenced(open: "(", .fraction(.atom("n", .variable), .atom("k", .variable), hasRule: false), close: ")"))
    }

    @Test func environments() {
        guard case .array(let matrix) = MathParser.parse(#"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#) else {
            Issue.record("not an array"); return
        }
        #expect(matrix.rows.count == 2 && matrix.rows.allSatisfy { $0.count == 2 })
        #expect(matrix.open == "(" && matrix.close == ")")

        guard case .array(let cases) = MathParser.parse(#"\begin{cases} 1 & x > 0 \\ 0 & \text{otherwise} \end{cases}"#) else {
            Issue.record("not an array"); return
        }
        #expect(cases.open == "{" && cases.close.isEmpty && cases.rows.count == 2)

        guard case .array(let aligned) = MathParser.parse("a &= b \\\\ &= c") else { Issue.record("not an array"); return }
        #expect(aligned.isAligned && aligned.rows.count == 2)

        guard case .array(let lines) = MathParser.parse("a \\\\ b \\\\") else { Issue.record("not an array"); return }
        #expect(lines.rows.count == 2, "a trailing \\\\ adds no empty row")
    }

    @Test func strayCommandsDontLoseText() {
        #expect(MathParser.parse(#"a \end{x} b"#) == .row([.atom("a", .variable), .atom("b", .variable)]))
        #expect(MathParser.parse(#"a \right) b"#) == .row([.atom("a", .variable), .atom(")", .ordinary), .atom("b", .variable)]))
        #expect(MathParser.parse(#"\unknowncommand"#) == .text("unknowncommand"))
        #expect(MathParser.parse("}}a{") == .row([.atom("a", .variable), .row([])]), "an empty group is a placeholder, as in {}^{14}C")
    }

    @Test func hostileInputIsBoundedAndFast() {
        let deep = String(repeating: "{", count: 50_000) + "x" + String(repeating: "}", count: 50_000)
        let fractions = String(repeating: #"\frac{1}{"#, count: 5_000) + "x" + String(repeating: "}", count: 5_000)
        let lefts = String(repeating: #"\left("#, count: 5_000)
        let envs = String(repeating: #"\begin{matrix}"#, count: 5_000)
        let long = String(repeating: #"a_{i}^{2} + \sqrt{b} \cdot "#, count: 20_000)
        for input in [deep, fractions, lefts, envs, long] {
            let elapsed = ContinuousClock().measure { _ = MathParser.parse(input) }
            #expect(elapsed < .seconds(2), "took \(elapsed) for \(input.prefix(20))…")
        }
    }
}
