import Foundation
import Testing
@testable import MarkdownCore

@Suite("Footnotes")
struct FootnoteTests {
    func references(in inlines: [MarkdownInline]) -> [(String, Int)] {
        inlines.compactMap {
            if case .footnoteReference(let label, let number) = $0 { return (label, number) }
            return nil
        }
    }

    func footnotes(_ doc: MarkdownDocument) -> [Footnote] {
        doc.blocks.compactMap { if case .footnote(let note) = $0 { return note } else { return nil } }
    }

    @Test func numberedInReferenceOrderAndLinked() {
        let doc = MarkdownParser.parse("""
        First[^b] then[^A] and again[^b].

        [^a]: Alpha.
        [^b]: Beta.
        [^unused]: Never referenced.
        """)
        guard case .paragraph(let inlines) = doc.blocks[0] else { Issue.record("not a paragraph"); return }
        let refs = references(in: inlines)
        #expect(refs.map(\.0) == ["b", "a", "b"])
        #expect(refs.map(\.1) == [1, 2, 1])

        let notes = footnotes(doc)
        #expect(notes.map(\.label) == ["b", "a"])
        #expect(notes.map(\.number) == [1, 2])
        #expect(notes.first?.blocks == [.paragraph([.text("Beta.")])])
        // The definitions don't leave paragraphs behind; the footnotes follow the text.
        #expect(doc.blocks.count == 3)
        #expect(doc.anchors["fn-b"] == 1)
        #expect(doc.anchors["fn-a"] == 2)
        #expect(doc.anchors["fnref-b"] == 0)
        #expect(doc.outline.map(\.title) == ["Footnotes"])
        #expect(doc.outline.first?.blockIndex == 1)
    }

    @Test func undefinedReferenceStaysText() {
        let doc = MarkdownParser.parse("See [^missing] here.")
        #expect(doc.blocks == [.paragraph([.text("See [^missing] here.")])])
    }

    @Test func multiParagraphDefinitionWithCode() {
        let doc = MarkdownParser.parse("""
        Text.[^long]

        [^long]: First paragraph,
        lazily continued.

            Second paragraph.

                indented code

        After.
        """)
        let note = footnotes(doc).first
        #expect(note?.blocks.count == 3)
        #expect(note?.blocks.first == .paragraph([.text("First paragraph,"), .softBreak, .text("lazily continued.")]))
        if case .codeBlock(_, let code)? = note?.blocks.last { #expect(code == "indented code") } else { Issue.record("no code") }
        // "After." is back in the document, before the footnote.
        #expect(doc.blocks[1] == .paragraph([.text("After.")]))
        #expect(doc.blocks.count == 3)
    }

    @Test func footnoteReferringToAnotherAndInsideFormatting() {
        let doc = MarkdownParser.parse("""
        **Bold[^1]** text.

        [^1]: See also[^2].
        [^2]: Second.
        """)
        guard case .paragraph(let inlines) = doc.blocks[0], case .strong(let bold) = inlines[0] else {
            Issue.record("no bold"); return
        }
        #expect(references(in: bold).map(\.1) == [1])
        #expect(footnotes(doc).map(\.number) == [1, 2])
        #expect(doc.anchors["fnref-2"] == 1)  // referenced from the first footnote's block
    }

    @Test func notALinkReferenceDefinition() {
        // `[^x]: …` must not be swallowed as a link reference, and `[^x]` isn't a link.
        let doc = MarkdownParser.parse("A[^x]\n\n[^x]: https://example.com")
        #expect(footnotes(doc).count == 1)
    }
}

@Suite("Front matter")
struct FrontMatterTests {
    @Test func yamlFrontMatterIsSeparatedAndGivesTheTitle() {
        let doc = MarkdownParser.parse("""
        ---
        title: "Getting Started"
        tags: [swift, ios]
        ---
        Intro paragraph.
        """)
        #expect(doc.blocks.first == .frontMatter(language: "yaml", text: "title: \"Getting Started\"\ntags: [swift, ios]"))
        #expect(doc.blocks.count == 2)
        #expect(doc.outline.isEmpty)
        #expect(doc.title == "Getting Started")
    }

    @Test func headingWinsOverMetadataTitle() {
        let doc = MarkdownParser.parse("---\ntitle: Meta\n---\n# Real Title\n")
        #expect(doc.title == "Real Title")
        #expect(doc.anchors["real-title"] == 1)
    }

    @Test func tomlFrontMatter() {
        let doc = MarkdownParser.parse("+++\ntitle = 'Hugo Post'\ndraft = false\n+++\nBody")
        #expect(doc.blocks.first == .frontMatter(language: "toml", text: "title = 'Hugo Post'\ndraft = false"))
        #expect(doc.title == "Hugo Post")
    }

    @Test func leadingRuleIsNotFrontMatter() {
        let doc = MarkdownParser.parse("---\n\nSome text\n\n---\n")
        #expect(doc.blocks == [.thematicBreak, .paragraph([.text("Some text")]), .thematicBreak])

        let setext = MarkdownParser.parse("---\nJust a sentence here.\n---\n")
        if case .frontMatter? = setext.blocks.first { Issue.record("prose treated as front matter") }
    }
}
