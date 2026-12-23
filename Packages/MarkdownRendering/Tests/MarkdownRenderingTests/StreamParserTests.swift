import MarkdownCore
import Testing
@testable import MarkdownRendering

@Suite("Streaming view parser")
@MainActor
struct StreamParserTests {
    @Test func growingTextIsParsedFromTheStartOnce() {
        let parser = StreamParser()
        let text = "# Title\n\nSome *text*.\n\n- a\n- b\n\nEnd"
        for end in text.indices {
            let shown = String(text[...end])
            #expect(parser.document(for: shown, options: []).blocks == MarkdownParser.parse(shown).blocks)
        }
        #expect(parser.fullParses == 1)
    }

    @Test func changedTextAndOptionsAreShown() {
        let parser = StreamParser()
        _ = parser.document(for: "one\n\ntwo\n\nthree\n\nfour", options: [])
        #expect(parser.document(for: "other", options: []).blocks == [.paragraph([.text("other")])])
        let html = "a <b>c</b>"
        #expect(parser.document(for: html, options: .noRawHTML).blocks == MarkdownParser.parse(html, options: .noRawHTML).blocks)
    }
}
