import Foundation
import Testing
@testable import MarkdownCore

@Suite("Block parsing")
struct BlockParsingTests {
    @Test func headingsGetGitHubSlugs() {
        let doc = MarkdownParser.parse("""
        # Title
        ## 2. Variables & Constants
        ## `Span` and **bold**
        ## Title
        Setext
        ------
        """)
        let anchors = doc.outline.map(\.anchor)
        #expect(anchors == ["title", "2-variables--constants", "span-and-bold", "title-1", "setext"])
        #expect(doc.outline.map(\.level) == [1, 2, 2, 2, 2])
    }

    @Test func fencedCodeKeepsContentAndLanguage() {
        let doc = MarkdownParser.parse("""
        ```rust
        fn main() {

            println!("hi");
        }
        ```
        after
        """)
        #expect(doc.blocks.count == 2)
        guard case .codeBlock(let lang, let code) = doc.blocks[0] else { Issue.record("not code"); return }
        #expect(lang == "rust")
        #expect(code == "fn main() {\n\n    println!(\"hi\");\n}")
    }

    @Test func tablesWithAlignmentAndEscapedPipes() {
        let doc = MarkdownParser.parse("""
        | Left | Center | Right |
        |:---|:---:|---:|
        | `a|b` | x \\| y | **z** |
        | only one |
        """)
        guard case .table(let t) = doc.blocks.first else { Issue.record("not table"); return }
        #expect(t.alignments == [.left, .center, .right])
        #expect(t.rows.count == 2)
        #expect(t.rows[0][0] == [.code("a|b")])
        #expect(t.rows[0][1].plainText == "x | y")
        #expect(t.rows[1].count == 3)
    }

    @Test func nestedListsAndTasks() {
        let doc = MarkdownParser.parse("""
        - one
          - nested
        - [x] done
        - [ ] todo

        1. first
        2. second
        """)
        #expect(doc.blocks.count == 2)
        guard case .list(let l) = doc.blocks[0] else { Issue.record("not list"); return }
        #expect(l.items.count == 3)
        #expect(l.tight)
        #expect(l.items[1].checkbox == true)
        #expect(l.items[2].checkbox == false)
        guard case .list(let nested) = l.items[0].blocks.last else { Issue.record("no nested list"); return }
        #expect(nested.items.count == 1)
        guard case .list(let ordered) = doc.blocks[1] else { Issue.record("not ordered"); return }
        #expect(ordered.ordered && ordered.start == 1 && ordered.items.count == 2)
    }

    @Test func listItemWithFencedCode() {
        let doc = MarkdownParser.parse("""
        1. Step:

           ```swift
           let x = 1
           ```
        2. Next
        """)
        guard case .list(let l) = doc.blocks.first else { Issue.record("not list"); return }
        #expect(l.items.count == 2)
        #expect(!l.tight)
        guard case .codeBlock(let lang, let code) = l.items[0].blocks.last else { Issue.record("no code"); return }
        #expect(lang == "swift")
        #expect(code == "let x = 1")
    }

    @Test func blockQuoteCallout() {
        let doc = MarkdownParser.parse("""
        > [!WARNING]
        > Be careful.
        > lazy line
        continued
        """)
        guard case .blockQuote(let blocks, let callout) = doc.blocks.first else { Issue.record("no quote"); return }
        #expect(callout == .warning)
        #expect(blocks.first?.plainText == "Be careful. lazy line continued")
    }

    @Test func htmlAnchorsAreRegistered() {
        let doc = MarkdownParser.parse("""
        <a id="top"></a>

        Para with <a name="inline"></a> anchor.
        """)
        #expect(doc.anchors["top"] == 0)
        #expect(doc.anchors["inline"] == 1)
    }

    @Test func anchorLineDoesNotSwallowTheNextHeading() {
        let doc = MarkdownParser.parse("""
        <a id="week-01"></a>
        ### Week 01 — Layout

        Body.
        """)
        #expect(doc.blocks.count == 3)
        #expect(doc.anchors["week-01"] == 0)
        #expect(doc.outline.map(\.title) == ["Week 01 — Layout"])
        #expect(doc.outline.first?.blockIndex == 1)
    }

    @Test func thematicBreakVersusSetext() {
        let doc = MarkdownParser.parse("text\n\n---\n\n* * *")
        #expect(doc.blocks.count == 3)
        #expect(doc.blocks[1] == .thematicBreak)
        #expect(doc.blocks[2] == .thematicBreak)
    }
}

@Suite("Inline parsing")
struct InlineParsingTests {
    func inlines(_ s: String) -> [MarkdownInline] {
        guard case .paragraph(let i) = MarkdownParser.parse(s).blocks.first else { return [] }
        return i
    }

    @Test func emphasisAndStrong() {
        #expect(inlines("**bold** and *it* and ***both***") == [
            .strong([.text("bold")]), .text(" and "), .emphasis([.text("it")]), .text(" and "),
            .emphasis([.strong([.text("both")])]),
        ])
    }

    @Test func intrawordUnderscoreIsLiteral() {
        #expect(inlines("snake_case_name") == [.text("snake_case_name")])
    }

    @Test func codeSpansAreLiteral() {
        #expect(inlines("use `Vec<*T*>` here") == [.text("use "), .code("Vec<*T*>"), .text(" here")])
        #expect(inlines("``a ` b``") == [.code("a ` b")])
    }

    @Test func linksAndReferences() {
        let result = inlines("[Go](#week-01 \"t\") and [ref] and <https://a.io>\n\n[ref]: https://x.dev")
        #expect(result == [
            .link(destination: "#week-01", title: "t", content: [.text("Go")]),
            .text(" and "),
            .link(destination: "https://x.dev", title: nil, content: [.text("ref")]),
            .text(" and "),
            .link(destination: "https://a.io", title: nil, content: [.text("https://a.io")]),
        ])
    }

    @Test func genericsAreNotHTML() {
        #expect(inlines("Array<Float> and <b>x</b>") == [
            .text("Array<Float> and "), .html("<b>"), .text("x"), .html("</b>"),
        ])
    }

    @Test func strikethroughAndBareURL() {
        #expect(inlines("~~old~~ see https://swift.org.") == [
            .strikethrough([.text("old")]), .text(" see "),
            .link(destination: "https://swift.org", title: nil, content: [.text("https://swift.org")]),
            .text("."),
        ])
    }

    @Test func imageAndEntities() {
        #expect(inlines("![alt *x*](img.png) &amp; &#169;") == [
            .image(source: "img.png", alt: "alt x", title: nil), .text(" & ©"),
        ])
    }

    @Test func hardBreak() {
        #expect(inlines("a  \nb\\\nc") == [.text("a"), .lineBreak, .text("b"), .lineBreak, .text("c")])
    }
}

@Suite("Sample documents")
struct SampleDocumentTests {
    /// Parses the real cheatsheets when they exist on this machine (skipped elsewhere).
    @Test(arguments: [
        "~/Desktop/Language CheatSheet/Rust_Programming_Language_Cheatsheet.md",
        "~/Desktop/Language CheatSheet/Swift_Programming_Language_Cheatsheet v2.md",
        "~/Projects/SwiftSystemAcademy/Documentation/swift-systems-academy-cheatsheet.md",
    ])
    func internalLinksResolve(path: String) throws {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let start = Date()
        let doc = MarkdownParser.parse(text)
        let elapsed = Date().timeIntervalSince(start)
        print("\(url.lastPathComponent): \(doc.blocks.count) blocks, \(doc.outline.count) headings, \(String(format: "%.3f", elapsed))s")
        let fragments = Self.linkDestinations(doc.blocks).filter { $0.hasPrefix("#") }.map { String($0.dropFirst()) }
        let missing = Set(fragments.filter { doc.anchors[$0.removingPercentEncoding ?? $0] == nil })
        #expect(missing.isEmpty, "unresolved anchors: \(missing.sorted().prefix(20))")
        #expect(!fragments.isEmpty || doc.outline.count > 10)
    }

    static func linkDestinations(_ blocks: [MarkdownBlock]) -> [String] {
        var out: [String] = []
        func walk(_ inlines: [MarkdownInline]) {
            for i in inlines {
                switch i {
                case .link(let d, _, let c): out.append(d); walk(c)
                case .emphasis(let c), .strong(let c), .strikethrough(let c): walk(c)
                default: break
                }
            }
        }
        func visit(_ b: MarkdownBlock) {
            switch b {
            case .paragraph(let i), .heading(_, let i, _): walk(i)
            case .blockQuote(let bs, _): bs.forEach(visit)
            case .list(let l): l.items.flatMap(\.blocks).forEach(visit)
            case .table(let t): (t.header + t.rows.flatMap { $0 }).forEach(walk)
            default: break
            }
        }
        blocks.forEach(visit)
        return out
    }
}

/// Behaviour behind spec fixes that the spec examples don't show directly.
@Suite("Spec fixes")
struct SpecFixTests {
    @Test func unclosedFenceHasNoTrailingEmptyLine() {
        let doc = MarkdownParser.parse("```swift\nlet a = 1\n")
        #expect(doc.blocks == [.codeBlock(language: "swift", code: "let a = 1")])
    }

    @Test func emptyListItemsKeepListTight() {
        let doc = MarkdownParser.parse("- one\n-\n- three\n")
        guard case .list(let list) = doc.blocks.first else { Issue.record("not a list"); return }
        #expect(list.tight)
        #expect(list.items.count == 3)
        #expect(list.items[1].blocks.isEmpty)
    }

    @Test func multiLineReferenceDefinition() {
        let doc = MarkdownParser.parse("[docs]:\n  https://example.com/docs\n  \"The docs\"\n\nSee [docs].\n")
        #expect(doc.blocks == [.paragraph([
            .text("See "),
            .link(destination: "https://example.com/docs", title: "The docs", content: [.text("docs")]),
            .text("."),
        ])])
    }

    @Test func bareEmailWithUnderscoreIsOneLink() {
        let doc = MarkdownParser.parse("Mail first_last@example.com today.")
        #expect(doc.blocks == [.paragraph([
            .text("Mail "),
            .link(destination: "mailto:first_last@example.com", title: nil, content: [.text("first_last@example.com")]),
            .text(" today."),
        ])])
    }

    @Test func underscoresAwayFromEmailStillEmphasize() {
        let doc = MarkdownParser.parse("_word_ and a@b.co")
        guard case .paragraph(let inlines) = doc.blocks.first else { Issue.record("not a paragraph"); return }
        #expect(inlines.first == .emphasis([.text("word")]))
    }

    @Test func trailingSpacesAreNotKept() {
        let doc = MarkdownParser.parse("Text   \n")
        #expect(doc.blocks == [.paragraph([.text("Text")])])
    }
}
