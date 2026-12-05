import Foundation
import Testing
@testable import MarkdownCore

@Suite("Named entities")
struct NamedEntityTests {
    @Test(arguments: [("&hearts;", "♥"), ("&CounterClockwiseContourIntegral;", "∳"), ("&nsubE;", "⫅̸"),
                      ("&frac12;", "½"), ("&amp;", "&"), ("&notanentity;", "&notanentity;"), ("&copy", "&copy")])
    func decodes(source: String, expected: String) {
        #expect(MarkdownParser.parse(source).blocks == [.paragraph([.text(expected)])])
    }

    @Test func tableIsComplete() {
        #expect(Entities.named.count == 2125)
    }
}

@Suite("Custom heading IDs")
struct HeadingIDTests {
    @Test func atxHeadingWithID() {
        let doc = MarkdownParser.parse("## Install it {#setup}\n\n[jump](#setup)")
        #expect(doc.blocks[0] == .heading(level: 2, content: [.text("Install it")], anchor: "setup"))
        #expect(doc.anchors["setup"] == 0)
        #expect(doc.outline.first?.title == "Install it")
    }

    @Test func setextHeadingWithID() {
        let doc = MarkdownParser.parse("Title {#top}\n=====")
        #expect(doc.blocks[0] == .heading(level: 1, content: [.text("Title")], anchor: "top"))
    }

    @Test func generatedSlugAvoidsCustomID() {
        let doc = MarkdownParser.parse("# A {#b}\n\n# B")
        #expect(doc.blocks[1] == .heading(level: 1, content: [.text("B")], anchor: "b-1"))
    }

    @Test(arguments: ["# Set {a, b}", "# Braces {# }", "# {#only-id}", "# Code `{#x}` here"])
    func otherBracesStayInTitle(source: String) {
        guard case .heading(_, let content, _)? = MarkdownParser.parse(source).blocks.first else {
            Issue.record("no heading"); return
        }
        #expect(content.plainText.contains("{"))
    }
}

@Suite("Definition lists")
struct DefinitionListTests {
    static func list(_ source: String) -> [DefinitionItem]? {
        for block in MarkdownParser.parse(source).blocks {
            if case .definitionList(let items) = block { return items }
        }
        return nil
    }

    static func item(_ term: String, _ definitions: String...) -> DefinitionItem {
        DefinitionItem(term: [.text(term)], definitions: definitions.map { [.paragraph([.text($0)])] })
    }

    @Test func basic() {
        #expect(Self.list("Apple\n: A fruit.") == [Self.item("Apple", "A fruit.")])
    }

    @Test func severalDefinitionsAndTerms() {
        let source = "Apple\n: A fruit.\n: A company.\n\nOrange\n: A colour."
        #expect(Self.list(source) == [Self.item("Apple", "A fruit.", "A company."), Self.item("Orange", "A colour.")])
    }

    @Test func termsWithoutBlankLines() {
        #expect(Self.list("A\n: one\nB\n: two") == [Self.item("A", "one"), Self.item("B", "two")])
    }

    @Test func sharedDefinition() {
        #expect(Self.list("Color\nColour\n: Hue.") == [
            DefinitionItem(term: [.text("Color")], definitions: []), Self.item("Colour", "Hue."),
        ])
    }

    @Test func blankLineBetweenTermAndDefinition() {
        #expect(Self.list("Term\n\n: Definition") == [Self.item("Term", "Definition")])
    }

    @Test func indentedContinuationAndLazyLines() {
        let items = Self.list("Term\n: First line\nlazy line\n\n    Second paragraph\n\n    - a list\n\nAfter")
        #expect(items?.first?.definitions.first == [
            .paragraph([.text("First line"), .softBreak, .text("lazy line")]),
            .paragraph([.text("Second paragraph")]),
            .list(MarkdownList(ordered: false, start: 1, tight: true, items: [
                MarkdownListItem(checkbox: nil, blocks: [.paragraph([.text("a list")])]),
            ])),
        ])
        #expect(MarkdownParser.parse("Term\n: d\n\nAfter").blocks.last == .paragraph([.text("After")]))
    }

    @Test func inlineMarkupInTermsAndDefinitions() {
        #expect(Self.list("**Bold** term\n: has `code`") == [DefinitionItem(
            term: [.strong([.text("Bold")]), .text(" term")],
            definitions: [[.paragraph([.text("has "), .code("code")])]])])
    }

    @Test(arguments: [":rocket: launch", "key: value", ":", ":no-space", "Para\n\n:\n"])
    func notADefinition(source: String) {
        #expect(Self.list(source) == nil)
    }

    @Test func htmlDefinitionList() {
        let items = Self.list("<dl>\n<dt>Term</dt>\n<dd>Meaning</dd>\n<dd>Other</dd>\n</dl>")
        #expect(items?.count == 1)
        #expect(items?.first?.term == [.text("Term")])
        #expect(items?.first?.definitions.count == 2)
    }

    @Test func plainTextAndSearch() {
        let doc = MarkdownParser.parse("Apple\n: A fruit.")
        #expect(doc.blocks[0].plainText == "Apple\nA fruit.")
    }

    @Test func deepNestingIsCapped() {
        let source = (0..<500).map { String(repeating: "  ", count: $0) + "T\n" + String(repeating: "  ", count: $0) + ": d" }
            .joined(separator: "\n")
        let doc = MarkdownParser.parse(source)
        #expect(HostileInputTests.depth(doc.blocks) <= MarkdownParser.maxBlockNesting)
    }
}
