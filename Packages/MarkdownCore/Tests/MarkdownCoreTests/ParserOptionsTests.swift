import Foundation
import Testing
@testable import MarkdownCore

/// Each `no…` option turns its syntax off and leaves the rest alone.
@Suite("Parser options")
struct ParserOptionsTests {
    static func inlines(_ markdown: String, _ options: MarkdownParser.Options) -> [MarkdownInline] {
        guard case .paragraph(let inlines)? = MarkdownParser.parse(markdown, options: options).blocks.first else { return [] }
        return inlines
    }

    @Test func defaultKeepsEveryExtension() {
        let doc = MarkdownParser.parse("| a |\n|---|\n| 1 |\n\n$x$ :rocket: [[Page]] www.example.com\n")
        guard case .table? = doc.blocks.first else { Issue.record("no table"); return }
        let inlines = Self.inlines("$x$ :rocket: [[Page]] www.example.com", [])
        #expect(inlines.contains(.math("x")))
        #expect(inlines.contains(.text(" 🚀 ")))
        #expect(inlines.contains { if case .link(let d, _, _) = $0 { d == "Page.md" } else { false } })
        #expect(inlines.contains { if case .link(let d, _, _) = $0 { d == "https://www.example.com" } else { false } })
    }

    @Test func noRawHTMLShowsTagsAsText() {
        let doc = MarkdownParser.parse("<details>\n<summary>Hi</summary>\n\nBody\n\n</details>\n", options: .noRawHTML)
        #expect(!doc.blocks.contains { if case .details = $0 { true } else { false } })
        #expect(Self.inlines("Press <kbd>K</kbd> or<br>*this*", .noRawHTML)
                == [.text("Press <kbd>K</kbd> or<br>"), .emphasis([.text("this")])])
        // Angle-bracket autolinks are CommonMark, not HTML.
        #expect(Self.inlines("<https://example.com>", .noRawHTML)
                == [.link(destination: "https://example.com", title: nil, content: [.text("https://example.com")])])
    }

    @Test func noImagesMakesLinks() {
        #expect(Self.inlines("![Logo](https://example.com/logo.png \"Title\")", .noImages)
                == [.link(destination: "https://example.com/logo.png", title: "Title", content: [.text("Logo")])])
        #expect(Self.inlines("![](a.png)", .noImages) == [.link(destination: "a.png", title: nil, content: [.text("a.png")])])
        // A badge image inside a link becomes the link's text.
        #expect(Self.inlines("[![build](b.svg)](https://ci.example.com)", .noImages)
                == [.link(destination: "https://ci.example.com", title: nil, content: [.text("build")])])
        // HTML <img> too.
        #expect(Self.inlines("<img src=\"x.png\" alt=\"X\">", .noImages)
                == [.link(destination: "x.png", title: nil, content: [.text("X")])])
    }

    @Test func noMathNoEmojiNoWikiLinksNoAutolinks() {
        #expect(Self.inlines("$x^2$", .noMath) == [.text("$x^2$")])
        #expect(MarkdownParser.parse("$$\nx\n$$\n", options: .noMath).blocks.first == .paragraph([.text("$$"), .softBreak, .text("x"), .softBreak, .text("$$")]))
        #expect(MarkdownParser.parse("```math\nx\n```\n", options: .noMath).blocks.first == .codeBlock(language: "math", code: "x"))
        #expect(Self.inlines(":rocket:", .noEmoji) == [.text(":rocket:")])
        #expect(Self.inlines("[[Page]]", .noWikiLinks) == [.text("[[Page]]")])
        #expect(Self.inlines("www.example.com and a_b@example.com", .noAutolinks) == [.text("www.example.com and a_b@example.com")])
        #expect(Self.inlines("<https://example.com>", .noAutolinks).count == 1)
    }

    @Test func noGitHubExtensions() {
        let options = MarkdownParser.Options.noGitHubExtensions
        let doc = MarkdownParser.parse("| a |\n|---|\n| 1 |\n", options: options)
        #expect(!doc.blocks.contains { if case .table = $0 { true } else { false } })
        #expect(Self.inlines("~~gone~~", options) == [.text("~~gone~~")])
        guard case .list(let list)? = MarkdownParser.parse("- [x] done\n", options: options).blocks.first else {
            Issue.record("no list"); return
        }
        #expect(list.items[0].checkbox == nil)
        guard case .blockQuote(_, let callout)? = MarkdownParser.parse("> [!NOTE]\n> Hi\n", options: options).blocks.first else {
            Issue.record("no quote"); return
        }
        #expect(callout == nil)
        let notes = MarkdownParser.parse("Text[^1]\n\n[^1]: Note\n", options: options)
        #expect(!notes.blocks.contains { if case .footnote = $0 { true } else { false } })
    }

    @Test func noExtendedSyntax() {
        let options = MarkdownParser.Options.noExtendedSyntax
        let front = MarkdownParser.parse("---\ntitle: T\n---\n\nText\n", options: options)
        #expect(front.metadataTitle == nil)
        #expect(!front.blocks.contains { if case .frontMatter = $0 { true } else { false } })
        #expect(Self.inlines("==a== ++b++ x^2^", options) == [.text("==a== ++b++ x^2^")])
        let heading = MarkdownParser.parse("## Title {#custom}\n", options: options)
        #expect(heading.outline.first?.anchor == "title-custom")
        let admonition = MarkdownParser.parse("!!! note\n    Body\n", options: options)
        #expect(!admonition.blocks.contains { if case .admonition = $0 { true } else { false } })
        let definitions = MarkdownParser.parse("Term\n: Definition\n", options: options)
        #expect(!definitions.blocks.contains { if case .definitionList = $0 { true } else { false } })
    }

    @Test func untrustedPreset() {
        let doc = MarkdownParser.parse("<script>alert(1)</script>\n\n![x](https://tracker.example.com/p.gif) [[secret]] $5 and $x$\n",
                                       options: .untrusted)
        #expect(!doc.blocks.contains { if case .html = $0 { true } else { false } })
        guard case .paragraph(let inlines)? = doc.blocks.last else { Issue.record("no paragraph"); return }
        #expect(!inlines.contains { if case .image = $0 { true } else { false } })
        #expect(inlines.contains(.text(" [[secret]] $5 and ")))
        #expect(inlines.contains(.math("x")))
    }

    @Test func smartPunctuationCombinesWithNoImages() {
        #expect(Self.inlines("![\"Quoted\" alt](a.png)", [.noImages, .smartPunctuation])
                == [.link(destination: "a.png", title: nil, content: [.text("“Quoted” alt")])])
    }
}
