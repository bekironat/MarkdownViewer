import AppKit
import MarkdownCore
import Testing
@testable import MarkdownRendering

@Suite("Selectable text")
@MainActor
struct SelectableTextTests {
    func text(_ markdown: String) -> NSAttributedString {
        MarkdownAttributedText.make(MarkdownParser.parse(markdown))
    }

    @Test func joinsBlocksIntoOneText() {
        let string = text("# Title\n\nFirst *para*.\n\n- one\n- two\n\n```swift\nlet x = 1\n```\n\n| A | B |\n|---|---|\n| 1 | 2 |\n").string
        #expect(string == "Title\nFirst para.\n•\tone\n•\ttwo\nSWIFT\nlet x = 1\nA\tB\n1\t2")
    }

    @Test func nestedListsIndentDeeper() throws {
        let result = text("- outer\n  - inner\n")
        let inner = (result.string as NSString).range(of: "inner")
        let style = try #require(result.attribute(.paragraphStyle, at: inner.location, effectiveRange: nil) as? NSParagraphStyle)
        let outer = try #require(result.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.firstLineHeadIndent > outer.firstLineHeadIndent)
    }

    @Test func keepsWebLinksButNotOthers() {
        let result = text("[web](https://example.com) and [script](javascript:alert(1)) and [file](other.md)")
        var links: [URL] = []
        result.enumerateAttribute(.link, in: NSRange(location: 0, length: result.length)) { value, _, _ in
            if let url = value as? URL { links.append(url) }
        }
        #expect(links == [URL(string: "https://example.com")!])
    }

    @Test func skipsFrontMatterAndShowsImageDescriptions() {
        let string = text("---\ntitle: Hidden\n---\n\n![A cat](cat.png)\n").string
        #expect(string == "A cat")
    }
}
