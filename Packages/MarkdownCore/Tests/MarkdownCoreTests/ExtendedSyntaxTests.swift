import Foundation
import Testing
@testable import MarkdownCore

private func inlines(_ source: String) -> [MarkdownInline] {
    guard case .paragraph(let inlines)? = MarkdownParser.parse(source).blocks.first else { return [] }
    return inlines
}

@Suite("Inline marks")
struct InlineMarkTests {
    @Test func highlightInsertedAndSuperscript() {
        #expect(inlines("a ==hi== b") == [.text("a "), .mark(.highlight, [.text("hi")]), .text(" b")])
        #expect(inlines("++new++") == [.mark(.inserted, [.text("new")])])
        #expect(inlines("x^2^ y") == [.text("x"), .mark(.superscript, [.text("2")]), .text(" y")])
        #expect(inlines("**==both==**") == [.strong([.mark(.highlight, [.text("both")])])])
    }

    @Test(arguments: ["a == b", "C++ and C++", "2^10 and 3^4", "===x===", "+++x+++", "a ^ b ^ c", "x^^y^^"])
    func plainTextStaysText(source: String) {
        #expect(inlines(source).plainText == source)
        #expect(!inlines(source).contains { if case .mark = $0 { true } else { false } })
    }

    @Test func tildesStayStrikethroughLikeGitHub() {
        #expect(inlines("~one~ ~~two~~") == [.strikethrough([.text("one")]), .text(" "), .strikethrough([.text("two")])])
    }

    @Test func footnotesAndMathKeepTheirCarets() {
        let doc = MarkdownParser.parse("See[^1] and $x^2$.\n\n[^1]: Note\n")
        guard case .paragraph(let content)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(content.contains(.footnoteReference(label: "1", number: 1)))
        #expect(content.contains(.math("x^2")))
    }
}

@Suite("Abbreviations")
struct AbbreviationTests {
    @Test func definedWordsAreMarkedAnywhereInTheDocument() {
        let doc = MarkdownParser.parse("Write HTML, not XHTML or HTML5. `HTML` in code stays.\n\n*[HTML]: Hyper Text Markup Language\n")
        #expect(doc.blocks.count == 1, "the definition line is not shown")
        guard case .paragraph(let content)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(content.first == .text("Write "))
        #expect(content.dropFirst().first == .abbreviation(text: "HTML", title: "Hyper Text Markup Language"))
        #expect(content.filter { if case .abbreviation = $0 { true } else { false } }.count == 1)
        #expect(content.contains(.code("HTML")))
        #expect(doc.blocks[0].hasAbbreviations)
    }

    @Test func abbreviationsInsideEmphasisAndLinks() {
        let doc = MarkdownParser.parse("*[CSS]: Cascading Style Sheets\n\n**CSS** and [CSS docs](https://x.io)\n")
        guard case .paragraph(let content)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(content.first == .strong([.abbreviation(text: "CSS", title: "Cascading Style Sheets")]))
        #expect(content.last == .link(destination: "https://x.io", title: nil,
                                      content: [.abbreviation(text: "CSS", title: "Cascading Style Sheets"), .text(" docs")]))
    }

    @Test func notADefinitionStaysText() {
        #expect(inlines("*[not a def] here").plainText == "*[not a def] here")
        #expect(MarkdownParser.parse("Para\n*[X]: inside a paragraph\n").blocks.count == 1)
    }

    @Test func manyDefinitionsAreCapped() {
        let defs = (0..<3000).map { "*[W\($0)]: word \($0)" }.joined(separator: "\n")
        let text = String(repeating: "W1 W2999 plain words ", count: 2000)
        var doc: MarkdownDocument!
        let elapsed = ContinuousClock().measure { doc = MarkdownParser.parse(defs + "\n\n" + text) }
        #expect(elapsed < .seconds(3), "took \(elapsed)")
        guard case .paragraph(let content)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(content.contains(.abbreviation(text: "W1", title: "word 1")))
        #expect(!content.contains(.abbreviation(text: "W2999", title: "word 2999")), "past the cap")
    }
}

@Suite("Admonitions and tabs")
struct AdmonitionTests {
    static func note(_ source: String) -> Admonition? {
        guard case .admonition(let note)? = MarkdownParser.parse(source).blocks.first else { return nil }
        return note
    }

    @Test func mkdocsAdmonitions() {
        let note = Self.note("!!! note \"Heads up\"\n    Body **text**.\n\n    Second paragraph.\n\nAfter\n")
        #expect(note == Admonition(kind: "note", title: [.text("Heads up")], blocks: [
            .paragraph([.text("Body "), .strong([.text("text")]), .text(".")]),
            .paragraph([.text("Second paragraph.")]),
        ]))
        #expect(note?.style == .note)
        #expect(MarkdownParser.parse("!!! note \"Heads up\"\n    Body\n\nAfter\n").blocks.last == .paragraph([.text("After")]))

        let collapsed = Self.note("??? tip\n    Hidden\n")
        #expect(collapsed?.title == [.text("Tip")])
        #expect(collapsed?.collapsible == true && collapsed?.isOpen == false)
        #expect(Self.note("???+ danger inline end \"Careful\"\n    x\n")?.isOpen == true)
        #expect(Self.note("???+ danger inline end \"Careful\"\n    x\n")?.style == .caution)
        #expect(Self.note("!!! example \"\"\n    x\n")?.title == [])
        #expect(Self.note("!!! example\n    x\n")?.style == nil)
    }

    @Test(arguments: ["!!! Wow, look at this", "!!! note\nnot indented", "!!!note\n    x", "??? \n    x"])
    func notAnAdmonition(source: String) {
        #expect(Self.note(source) == nil)
    }

    @Test func docusaurusAdmonitions() {
        #expect(Self.note(":::tip[Pro tip]\nUse **this**.\n:::\n") == Admonition(kind: "tip", title: [.text("Pro tip")],
            blocks: [.paragraph([.text("Use "), .strong([.text("this")]), .text(".")])]))
        #expect(Self.note(":::info Read this first\nText\n:::")?.title == [.text("Read this first")])
        #expect(Self.note(":::warning\nText\n:::")?.title == [.text("Warning")])
        let nested = Self.note("::::note\nOuter\n:::tip\nInner\n:::\nStill outer\n::::\n\nAfter\n")
        #expect(nested?.blocks.count == 3)
        if case .admonition(let inner)? = nested?.blocks[1] { #expect(inner.kind == "tip") } else { Issue.record("no inner admonition") }
        #expect(MarkdownParser.parse(":::\n").blocks == [.paragraph([.text(":::")])])
    }

    @Test func tabs() {
        let doc = MarkdownParser.parse("=== \"Swift\"\n    ```swift\n    let a = 1\n    ```\n\n===+ \"Rust\"\n    ## Rust setup\n\n    let a = 1;\n\nAfter\n")
        guard case .tabs(let tabs, let selected)? = doc.blocks.first else { Issue.record("no tabs: \(doc.blocks)"); return }
        #expect(tabs.map(\.title) == [[.text("Swift")], [.text("Rust")]])
        #expect(selected == 1)
        #expect(tabs[0].blocks == [.codeBlock(language: "swift", code: "let a = 1")])
        #expect(doc.blocks.count == 2)
        #expect(doc.outline.map(\.title) == ["Rust setup"])
        #expect(doc.anchors["rust-setup"] == 0)
        #expect(MarkdownParser.parse("Title\n===\n").blocks == [.heading(level: 1, content: [.text("Title")], anchor: "title")])
    }
}
