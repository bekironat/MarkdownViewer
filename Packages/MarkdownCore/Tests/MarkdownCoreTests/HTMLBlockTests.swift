import Foundation
import Testing
@testable import MarkdownCore

@Suite("HTML blocks")
struct HTMLBlockTests {
    @Test func centeredLogoAndBadgeRow() {
        let doc = MarkdownParser.parse("""
        <p align="center">
          <img src="logo.png" width="120" alt="Logo">
        </p>

        <p align="center">
          <a href="https://ci.example"><img src="https://img.shields.io/badge/ci-passing-green" alt="CI"></a>
          <a href="LICENSE"><img src="license.svg" height="20px" alt="License"></a>
        </p>
        """)
        #expect(doc.blocks.count == 2)
        #expect(doc.blocks[0] == .container(alignment: .center, blocks: [
            .paragraph([.image(source: "logo.png", alt: "Logo", title: nil, width: 120)]),
        ]))
        #expect(doc.blocks[1] == .container(alignment: .center, blocks: [
            .paragraph([
                .link(destination: "https://ci.example", title: nil, content: [
                    .image(source: "https://img.shields.io/badge/ci-passing-green", alt: "CI", title: nil),
                ]),
                .text(" "),
                .link(destination: "LICENSE", title: nil, content: [
                    .image(source: "license.svg", alt: "License", title: nil, height: 20),
                ]),
            ]),
        ]))
    }

    @Test func detailsWrapsTheMarkdownBetweenItsTags() {
        let doc = MarkdownParser.parse("""
        <details>
        <summary>Install <b>now</b></summary>

        - one
        - two

        </details>

        After
        """)
        #expect(doc.blocks.count == 2)
        guard case .details(let summary, let blocks, let isOpen) = doc.blocks[0] else {
            Issue.record("not details: \(doc.blocks[0])"); return
        }
        #expect(summary == [.text("Install "), .strong([.text("now")])])
        #expect(!isOpen)
        guard case .list(let list)? = blocks.first else { Issue.record("no list"); return }
        #expect(list.items.count == 2)
        #expect(doc.blocks[1] == .paragraph([.text("After")]))
    }

    @Test func nestedDetailsAndOpenAttribute() {
        let doc = MarkdownParser.parse("""
        <details open><summary>Outer</summary>

        <details><summary>Inner</summary>

        Text

        </details>
        </details>
        """)
        #expect(doc.blocks.count == 1)
        guard case .details(_, let outer, let isOpen) = doc.blocks[0] else { Issue.record("not details"); return }
        #expect(isOpen)
        guard case .details(let innerSummary, let inner, _)? = outer.first else { Issue.record("no inner"); return }
        #expect(innerSummary == [.text("Inner")])
        #expect(inner == [.paragraph([.text("Text")])])
    }

    @Test func centeredDivAroundMarkdownKeepsHeadingsInOutline() {
        let doc = MarkdownParser.parse("""
        <div align="center">

        # My App

        A *tagline*.

        </div>

        ## Usage
        """)
        #expect(doc.blocks.count == 2)
        guard case .container(.center, let inner) = doc.blocks[0] else { Issue.record("not centered"); return }
        #expect(inner.count == 2)
        #expect(doc.outline.map(\.title) == ["My App", "Usage"])
        #expect(doc.anchors["my-app"] == 0)
        #expect(doc.title == "My App")
    }

    @Test func htmlHeadingGetsAnAnchor() {
        let doc = MarkdownParser.parse("<h1 align=\"center\">Hello <code>World</code></h1>\n\n<h2 id=\"custom\">Second</h2>")
        #expect(doc.blocks[0] == .container(alignment: .center, blocks: [
            .heading(level: 1, content: [.text("Hello "), .code("World")], anchor: "hello-world"),
        ]))
        #expect(doc.outline.map(\.anchor) == ["hello-world", "custom"])
    }

    @Test func unclosedContainerDoesNotSwallowTheDocument() {
        let doc = MarkdownParser.parse("<div>\nhello\n\n# Heading\n\nText")
        #expect(doc.blocks.count == 3)
        #expect(doc.blocks[0] == .paragraph([.text("hello")]))
        #expect(doc.outline.map(\.title) == ["Heading"])
    }

    @Test func htmlTable() {
        let doc = MarkdownParser.parse("""
        <table>
          <tr><th>Name</th><th align="right">Stars</th></tr>
          <tr><td><a href="https://a">A</a></td><td>10</td></tr>
          <tr><td>B</td></tr>
        </table>
        """)
        guard case .table(let table) = doc.blocks[0] else { Issue.record("not a table"); return }
        #expect(table.header == [[.text("Name")], [.text("Stars")]])
        #expect(table.alignments == [.none, .right])
        #expect(table.rows.count == 2)
        #expect(table.rows[1] == [[.text("B")], []])
    }

    @Test func pictureWithDarkAndLightSources() {
        let doc = MarkdownParser.parse("""
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="dark.png">
          <img alt="Logo" src="light.png">
        </picture>
        """)
        #expect(doc.blocks == [.paragraph([
            .image(source: "light.png#gh-light-mode-only", alt: "Logo", title: nil),
            .image(source: "dark.png#gh-dark-mode-only", alt: "Logo", title: nil),
        ])])
    }

    @Test func preBecomesACodeBlock() {
        let doc = MarkdownParser.parse("<pre><code class=\"language-swift\">let x = 1 &lt; 2\nprint(x)\n</code></pre>")
        #expect(doc.blocks == [.codeBlock(language: "swift", code: "let x = 1 < 2\nprint(x)")])
    }

    @Test func commentsAndAnchorsStayInvisible() {
        let doc = MarkdownParser.parse("<!-- hidden -->\n\n<a name=\"top\"></a>\n\nText")
        #expect(doc.blocks.count == 3)
        if case .html = doc.blocks[0] {} else { Issue.record("comment became visible") }
        if case .html = doc.blocks[1] {} else { Issue.record("anchor became visible") }
        #expect(doc.anchors["top"] == 1)
    }

    @Test func inlineAnchorTagIsALink() {
        let doc = MarkdownParser.parse("See <a href=\"https://x.dev\" title=\"X\">the <b>docs</b></a> now.")
        #expect(doc.blocks == [.paragraph([
            .text("See "),
            .link(destination: "https://x.dev", title: "X", content: [.text("the "), .html("<b>"), .text("docs"), .html("</b>")]),
            .text(" now."),
        ])])
    }

    @Test func urlAsLinkTextStaysOneLink() {
        let doc = MarkdownParser.parse("Visit [https://nextjs.org/docs](https://nextjs.org/docs) now.")
        #expect(doc.blocks == [.paragraph([
            .text("Visit "),
            .link(destination: "https://nextjs.org/docs", title: nil, content: [.text("https://nextjs.org/docs")]),
            .text(" now."),
        ])])
    }
}
