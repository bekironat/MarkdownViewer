import Testing
@testable import MarkdownCore

@Suite("Syntax highlighting")
struct HighlighterTests {
    func kinds(_ code: String, _ lang: String) -> [String: TokenKind] {
        var map: [String: TokenKind] = [:]
        for seg in SyntaxHighlighter.highlight(code, language: lang) where seg.kind != .plain {
            map[seg.text.trimmingCharacters(in: .whitespaces)] = seg.kind
        }
        return map
    }

    @Test func roundTripsText() {
        let code = "fn main() {\n    let s = r#\"raw \"x\"\"#; // hi\n    println!(\"{}\", 'a');\n}"
        let joined = SyntaxHighlighter.highlight(code, language: "rust").map(\.text).joined()
        #expect(joined == code)
    }

    @Test func rust() {
        let k = kinds("#[derive(Debug)]\nfn longest<'a>(x: &'a str) -> Vec<u8> { vec![1]; Some(0x1F) }", "rust")
        #expect(k["#[derive(Debug)]"] == .attribute)
        #expect(k["fn"] == .keyword)
        #expect(k["'a"] == .lifetime)
        #expect(k["str"] == .type)
        #expect(k["vec!"] == .macro)
        #expect(k["0x1F"] == .number)
        #expect(k["longest"] == .function)
    }

    @Test func swift() {
        let k = kinds("@MainActor final class A { /* a /* nested */ b */ let x = #\"q\"# ; #if DEBUG\n}", "swift")
        #expect(k["@MainActor"] == .attribute)
        #expect(k["/* a /* nested */ b */"] == .comment)
        #expect(k["#\"q\"#"] == .string)
        #expect(k["#if"] == .preprocessor)
        #expect(k["A"] == .type)
    }

    @Test func bashAndJSON() {
        let b = kinds("$ cargo build --release # build\necho \"$HOME\"", "bash")
        #expect(b["cargo"] == .function)
        #expect(b["--release"] == .attribute)
        #expect(b["# build"] == .comment)
        let j = kinds("{\"name\": \"x\", \"n\": 1.5e3, \"ok\": true}", "json")
        #expect(j["\"name\""] == .property)
        #expect(j["\"x\""] == .string)
        #expect(j["1.5e3"] == .number)
    }

    @Test func plainTextIsUntouched() {
        #expect(SyntaxHighlighter.highlight("let x = 1", language: "text") == [HighlightSegment(text: "let x = 1", kind: .plain)])
    }
}
