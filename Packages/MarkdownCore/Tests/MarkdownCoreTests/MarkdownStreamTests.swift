import Foundation
import Testing
@testable import MarkdownCore

/// The stream must always agree with parsing the whole text at once.
@Suite("Markdown stream")
struct MarkdownStreamTests {
    /// Documents that exercise every way appended text can change earlier blocks.
    static let snippets: [String] = [
        "# Title\n\nSome *text* and **bold**.\n\nTitle\n=====\n\nPara\n---\n\n- a\n- b\n\n  continued\n\n1. one\n2. two\n",
        "Term\n: first\n\n: second\n\nTerm2\nTerm3\n: shared\n\nAfter\n\n: blank-separated definition\n",
        "---\ntitle: Front\ntags: x\n---\n\n# Heading\n\nBody\n",
        "+++\ntitle = \"Toml\"\n+++\nText\n",
        "---\n\nNot front matter, just a rule.\n\n---\n",
        "See [the docs][docs] and [^1].\n\nMore text.\n\nEven more.\n\n[^1]: A footnote\n\n    with more.\n\n[docs]: https://example.com \"Docs\"\n",
        "<details>\n<summary>Open me</summary>\n\n## Inside\n\nText\n\n</details>\n\nAfter\n\n<div align=\"center\">\n\n<img src=\"a.png\" width=\"40\">\n\n</div>\n",
        "```swift\nlet a = 1\n\nlet b = 2\n```\n\n~~~\nunclosed fence\n\nstill code\n",
        "> quote\nlazy line\n\n> [!NOTE]\n> callout\n\n    indented code\n\n    more\n\ntext\n",
        "| a | b |\n|:--|--:|\n| 1 | 2 |\n\n<!-- comment\n\nstill comment -->\n\n$$\nx^2\n$$\n",
        "Line one\r\nLine two\r\n\r\n# Heading\r\n\r\n\tTabbed code\r\n",
        "\u{FEFF}# BOM heading\n\nText with \"quotes\" -- and dashes... ok\n",
        "## Same\n\n## Same\n\n## Same {#custom}\n\n## custom\n\n<a id=\"anchor\"></a>\n\n## Same\n",
        "![logo](https://example.com/a.png) [![badge](b.svg)](https://example.com) :rocket: $x$ www.example.com a@b.co [[Page]]\n\n# ![icon](i.png) Title\n",
        "Use ==this== and x^2^ and ++that++ with HTML.\n\n!!! note \"Title\"\n    Body\n\n    More\n\n=== \"A\"\n    a\n\n=== \"B\"\n    b\n\n:::tip[Hi]\nText\n:::\n\nEnd HTML\n\n*[HTML]: Hyper Text\n",
    ]

    static func expectAgrees(_ stream: MarkdownStream, _ context: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let expected = MarkdownParser.parse(stream.text, options: stream.options)
        let doc = stream.document
        #expect(doc.blocks == expected.blocks, "\(context)", sourceLocation: sourceLocation)
        #expect(doc.anchors == expected.anchors, "\(context)", sourceLocation: sourceLocation)
        #expect(doc.outline == expected.outline, "\(context)", sourceLocation: sourceLocation)
        #expect(doc.metadataTitle == expected.metadataTitle, "\(context)", sourceLocation: sourceLocation)
    }

    @Test(arguments: [MarkdownParser.Options(), .smartPunctuation, .strictCommonMark, .untrusted,
                      [.untrusted, .smartPunctuation], [.noImages, .noAutolinks, .noEmoji]])
    func characterByCharacter(options: MarkdownParser.Options) {
        for snippet in Self.snippets {
            var stream = MarkdownStream(options: options)
            var firstFailure = true
            for character in snippet {
                stream.append(String(character))
                let expected = MarkdownParser.parse(stream.text, options: options)
                if stream.document.blocks != expected.blocks || stream.document.outline != expected.outline
                    || stream.document.anchors != expected.anchors, firstFailure {
                    firstFailure = false
                    Self.expectAgrees(stream, "after \(stream.text.debugDescription)")
                }
            }
            Self.expectAgrees(stream, snippet.debugDescription)
        }
    }

    /// Real documents, arriving in uneven chunks like a network response.
    @Test func realDocumentsInChunks() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../..").standardizedFileURL
        let files = ["README.md", "App/Resources/Samples/Feature Tour.md"]
        var generator = SeededGenerator(seed: 42)
        for file in files {
            let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            for options in [MarkdownParser.Options(), .smartPunctuation] {
                var stream = MarkdownStream(options: options)
                var rest = Substring(source)
                var step = 0
                while !rest.isEmpty {
                    let size = Int.random(in: 1...60, using: &generator)
                    stream.append(String(rest.prefix(size)))
                    rest = rest.dropFirst(size)
                    step += 1
                    if step % 7 == 0 || rest.isEmpty { Self.expectAgrees(stream, "\(file) at \(stream.text.utf8.count) bytes") }
                }
                #expect(stream.committedBlockCount > stream.document.blocks.count / 2, "\(file) should commit most blocks")
            }
        }
    }

    @Test func committedBlocksStayPut() {
        var stream = MarkdownStream()
        stream.append("# One\n\nFirst paragraph.\n\n## Two\n\nSecond paragraph.\n\nThird")
        let committed = stream.committedBlockCount
        #expect(committed == 3)  // all but the last two blocks
        let before = Array(stream.document.blocks.prefix(committed))
        stream.append(" paragraph, growing.\n\n- a list\n- that grows")
        #expect(Array(stream.document.blocks.prefix(committed)) == before)
        #expect(stream.committedBlockCount >= committed)
    }

    @Test func laterReferenceDefinitionRelinksCommittedText() {
        var stream = MarkdownStream()
        stream.append("Read [the guide][g].\n\nPara 2\n\nPara 3\n\nPara 4\n\n")
        #expect(stream.committedBlockCount > 0)
        stream.append("[g]: https://example.com/guide\n")
        Self.expectAgrees(stream, "reference defined after use")
        guard case .paragraph(let inlines)? = stream.document.blocks.first else { Issue.record("no paragraph"); return }
        #expect(inlines.contains { if case .link = $0 { true } else { false } })
    }

    @Test func openDetailsHoldsBackCommits() {
        var stream = MarkdownStream()
        stream.append("<details>\n<summary>S</summary>\n\nA\n\nB\n\nC\n\n")
        #expect(stream.committedBlockCount == 0)
        stream.append("</details>\n\nAfter\n\nMore\n\nEnd\n")
        Self.expectAgrees(stream, "closed details")
        #expect(stream.committedBlockCount >= 1)
    }

    @Test func editsKeepOrDropCommits() {
        var stream = MarkdownStream()
        let base = "# A\n\nOne\n\nTwo\n\nThree\n\nFour"
        stream.update(to: base)
        stream.update(to: base + "teen")          // typing at the end
        Self.expectAgrees(stream, "typed at end")
        stream.update(to: base.replacingOccurrences(of: "# A", with: "# B") + "teen")  // edit at the top
        Self.expectAgrees(stream, "edited at top")
        stream.update(to: "Short")
        Self.expectAgrees(stream, "replaced")
    }

    /// Streaming a long document must stay roughly linear: each chunk re-parses only the tail.
    @Test func streamingStaysLinear() {
        func run(_ paragraphs: Int) -> Duration {
            let unit = "## Section\n\nSome text with *emphasis* and a [link](https://x.io).\n\n- item\n- item\n\n"
            let source = String(repeating: unit, count: paragraphs)
            return ContinuousClock().measure {
                var stream = MarkdownStream()
                var rest = Substring(source)
                while !rest.isEmpty { stream.append(String(rest.prefix(24))); rest = rest.dropFirst(24) }
            }
        }
        _ = run(50)
        let small = run(300), large = run(1200)
        let ratio = large / max(small, .milliseconds(1))
        // Assembling the document copies the block array on each chunk, so allow some growth.
        #expect(ratio < 10, "4× input took \(ratio)× as long (\(small) → \(large))")
    }
}

/// Deterministic random numbers, so a failing chunking can be reproduced.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
