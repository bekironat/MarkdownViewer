import Foundation
import Testing
@testable import MarkdownCore

/// Documents come from the web: no input may crash the parser or take it unreasonably long.
@Suite("Hostile input")
struct HostileInputTests {
    /// Deepest nesting of container blocks in `blocks`.
    static func depth(_ blocks: [MarkdownBlock]) -> Int {
        blocks.map { block -> Int in
            switch block {
            case .blockQuote(let b, _), .container(_, let b), .details(_, let b, _): 1 + depth(b)
            case .list(let list): 1 + (list.items.map { depth($0.blocks) }.max() ?? 0)
            case .footnote(let note): 1 + depth(note.blocks)
            default: 0
            }
        }.max() ?? 0
    }

    static func inlineDepth(_ inlines: [MarkdownInline]) -> Int {
        InlineParser.nestingDepth(inlines)
    }

    static func time(_ source: String) -> (MarkdownDocument, Duration) {
        var doc: MarkdownDocument!
        let elapsed = ContinuousClock().measure { doc = MarkdownParser.parse(source) }
        return (doc, elapsed)
    }

    static let deepDocuments: [String] = {
        var documents: [String] = []
        documents.append(String(repeating: ">", count: 5000) + " deep")
        documents.append((0..<2000).map { String(repeating: "  ", count: $0) + "- a" }.joined(separator: "\n"))
        let opens = String(repeating: "<details><summary>s</summary>\n\n", count: 3000)
        documents.append(opens + "x\n\n" + String(repeating: "</details>\n\n", count: 3000))
        documents.append(String(repeating: "<div>", count: 20000) + "x")
        documents.append(String(repeating: "> - ", count: 3000) + "x")
        documents.append(String(repeating: "> <div>\n>\n", count: 50) + "x")
        documents.append("[^1]\n\n[^1]: " + String(repeating: ">", count: 3000) + " x")
        return documents
    }()

    @Test(arguments: deepDocuments)
    func deepNestingIsCapped(source: String) {
        let (doc, _) = Self.time(source)
        #expect(Self.depth(doc.blocks) <= MarkdownParser.maxBlockNesting)
        #expect(doc.blocks.contains { !$0.plainText.isEmpty })   // the text survives, flattened
    }

    @Test func deepEmphasisIsCapped() {
        let source = String(repeating: "*a ", count: 5000) + String(repeating: " b*", count: 5000)
        let (doc, _) = Self.time(source)
        guard case .paragraph(let inlines)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(Self.inlineDepth(inlines) <= InlineParser.maxNesting)
    }

    @Test func moderateNestingStillRenders() {
        let doc = MarkdownParser.parse("> > > > quote\n\n- a\n  - b\n    - c\n\n***bold italic***")
        #expect(Self.depth([doc.blocks[0]]) == 4)
        #expect(doc.blocks[2] == .paragraph([.emphasis([.strong([.text("bold italic")])])]))
    }

    /// Each case doubles in size; linear parsing roughly doubles in time, quadratic quadruples.
    @Test(arguments: [
        ("unclosed divs", "<div>\n\ntext\n\n"),
        ("underscore closers", "a_ "),
        ("links", "[a](b) "),
        ("bare URLs", "https://x.io/a "),
        ("reference brackets", "[a][ "),
        ("open brackets", "[ "),
        ("unclosed titles", "[a](b \"t "),
        ("mixed emphasis", "*a **b "),
        ("carets", "a^b "),
        ("highlights", "==a "),
        ("inserts", "++a "),
        ("docusaurus openers", ":::note\n"),
        ("mkdocs tabs", "=== \"t\"\n    x\n"),
        ("mkdocs admonitions", "!!! note\n    x\n"),
        ("paired emphasis", "*a* "),
        ("unclosed destinations", "[a](b"),
        ("unclosed inline comments", "x <!--a> "),
        ("unclosed HTML links", "x <a href=y>t "),
        ("reference definitions", "[a]: b\n"),
    ])
    func parsingStaysLinear(name: String, unit: String) {
        _ = Self.time(String(repeating: unit, count: 2000))   // warm up
        let (_, small) = Self.time(String(repeating: unit, count: 20000))
        let (_, large) = Self.time(String(repeating: unit, count: 80000))
        let ratio = large / max(small, .milliseconds(1))
        #expect(ratio < 8, "\(name): 4× input took \(ratio)× as long (\(small) → \(large))")
    }

    /// Definition lists grow one term or definition at a time; each step must not copy the whole list.
    @Test(arguments: [
        ("many terms", "", "Term\n: definition\n"),
        ("many definitions", "Term\n", ": definition\n"),
        ("blank lines inside a definition", "Term\n: definition\n", "\n"),
    ])
    func definitionListsStayLinear(name: String, prefix: String, unit: String) {
        // The fastest of three runs, so one slow moment on a busy machine can't fail the ratio.
        func run(_ n: Int) -> Duration {
            let input = prefix + String(repeating: unit, count: n) + "    more\n"
            return (0..<3).map { _ in Self.time(input).1 }.min()!
        }
        _ = run(2000)
        let small = run(10000), large = run(40000)
        let ratio = large / max(small, .milliseconds(1))
        #expect(ratio < 8, "\(name): 4× input took \(ratio)× as long (\(small) → \(large))")
    }

    @Test func unclosedContainersStillGroupWhenClosed() {
        // An unclosed <div> before a closed <details> mustn't stop the details from grouping.
        let doc = MarkdownParser.parse("<div>\n\n<details><summary>S</summary>\n\nBody\n\n</details>\n\nAfter")
        #expect(doc.blocks.contains { if case .details(_, let b, _) = $0 { return b == [.paragraph([.text("Body")])] }; return false })
        #expect(doc.blocks.last == .paragraph([.text("After")]))
    }

    @Test func closingTagClosesInnerUnclosedContainers() {
        let doc = MarkdownParser.parse("<div align=\"center\">\n\n<details><summary>S</summary>\n\nBody\n\n</div>\n\nAfter")
        #expect(doc.blocks.count == 2)
        guard case .container(.center, _) = doc.blocks[0] else { Issue.record("not grouped: \(doc.blocks[0])"); return }
        #expect(doc.blocks[1] == .paragraph([.text("After")]))
    }

    /// Trailing punctuation is trimmed from a bare URL one character at a time.
    @Test(arguments: [")", "&a;", "."])
    func longURLEndingsStayLinear(unit: String) {
        let (_, elapsed) = Self.time("https://example.com/" + String(repeating: unit, count: 50_000))
        #expect(elapsed < .seconds(2), "took \(elapsed)")
    }

    /// Runs `work` on a thread with the stack a background task gets. Running out of it ends the process.
    static func onSmallStack(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let thread = Thread { work(); done.resume() }
            thread.stackSize = 512 * 1024
            thread.start()
        }
    }

    @Test(arguments: ["\\hat", "\\frac", "\\sqrt", "\\sqrt[", "\\left(", "'", "^b", "_b", "a^", "{", "\\begin{matrix}"])
    func deepMathFitsTheStack(unit: String) async {
        let latex = String(repeating: unit, count: 20_000)
        await Self.onSmallStack {
            _ = LaTeXText.plainText(latex)
            _ = MathParser.parse(latex) == MathParser.parse(latex)
        }
    }

    @Test func primesAndExtraScriptsStayFlat() {
        let prime = MathNode.atom("′", .ordinary)
        #expect(MathParser.parse("f''") == .scripts(MathParser.parse("f"), sup: .row([prime, prime]), sub: nil))
        #expect(LaTeXText.plainText("\\hat{x} + \\frac{a}{b}") == "x\u{0302} + a/b")
    }

    @Test func oversizedDiagramsShowTheirSource() {
        func isUnsupported(_ source: String) -> Bool {
            if case .unsupported = MermaidParser.parse(source) { true } else { false }
        }
        let many = (0..<120).map { "a\($0)" }.joined(separator: " & ") + " --> " + (0..<120).map { "b\($0)" }.joined(separator: " & ")
        #expect(isUnsupported("graph TD\n" + many))
        #expect(isUnsupported("graph TD\n" + (0..<300).map { "subgraph s\($0)\nx\($0)\nend\n" }.joined()))
        #expect(isUnsupported("pie\n" + String(repeating: "%% comment\n", count: 10_000)))
        #expect(!isUnsupported("graph TD\n" + (0..<400).map { "n\($0) --> n\($0 + 1)\n" }.joined()))
    }

    /// 500 edges that each cross up to a thousand layers would take a quarter of a million curve segments.
    @Test func longEdgesKeepLabelsWithinTheBudget() {
        let source = "graph TD\n" + (0..<500).map { "n\($0) --> n\($0 + 1)\nr -->|go| n\($0)\n" }.joined()
        guard case .flowchart(let chart) = MermaidParser.parse(source) else { Issue.record("not drawn"); return }
        let layout = FlowchartLayout.make(chart)
        #expect(layout.edges.count == 1000)
        #expect(layout.edges.filter { $0.label != nil }.count == 500)
        #expect(layout.edges.map(\.segments.count).reduce(0, +) < 25_000)
    }
}
