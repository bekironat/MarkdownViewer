import Foundation
import Testing
@testable import MarkdownCore

@Suite("HTML export")
struct HTMLExportTests {
    private func html(_ markdown: String, _ options: HTMLOptions = HTMLOptions(), parse: MarkdownParser.Options = []) -> String {
        MarkdownParser.parse(markdown, options: parse).html(options: options)
    }

    // MARK: Blocks beyond the specs

    @Test func headingsHaveTheAnchorsLinksPointTo() {
        #expect(html("## A & B\n\n[go](#a--b)") == """
        <h2 id="a--b">A &amp; B</h2>
        <p><a href="#a--b">go</a></p>

        """)
    }

    @Test func idPrefixAppliesToIDsAndTheirLinks() {
        let out = html("# Top {#top}\n\n[go](#top) x[^n]\n\n[^n]: Note", HTMLOptions(idPrefix: "m1-"))
        #expect(out.contains("<h1 id=\"m1-top\">"))
        #expect(out.contains("href=\"#m1-top\""))
        #expect(out.contains("<li value=\"1\" id=\"m1-fn-n\">"))
        #expect(out.contains("href=\"#m1-fnref-n\""))
        #expect(!out.contains("id=\"top\""))
    }

    @Test func footnotesAreOneListWithLinksBothWays() {
        let out = html("a[^x] b[^y] c[^x]\n\n[^x]: First\n[^y]: Second")
        #expect(out.components(separatedBy: "<section class=\"footnotes\" id=\"footnotes\">").count == 2)
        #expect(out.components(separatedBy: "id=\"fnref-x\"").count == 2, "only the first reference gets the id")
        #expect(out.components(separatedBy: "href=\"#fn-x\"").count == 3)
        #expect(out.contains("<li value=\"2\" id=\"fn-y\">\n<p>Second <a class=\"footnote-back\" href=\"#fnref-y\""))
    }

    @Test func alertsAndAdmonitions() {
        #expect(html("> [!WARNING]\n> Hot") == """
        <div class="markdown-alert markdown-alert-warning">
        <p class="markdown-alert-title">Warning</p>
        <p>Hot</p>
        </div>

        """)
        let danger = html("!!! danger \"Stop *now*\"\n    Text")
        #expect(danger.contains("class=\"markdown-alert markdown-alert-caution admonition admonition-danger\""))
        #expect(danger.contains("<p class=\"markdown-alert-title\">Stop <em>now</em></p>"))
        let closed = html("??? tip \"More\"\n    Text")
        #expect(closed.contains("<details class=\"markdown-alert markdown-alert-tip admonition admonition-tip\">\n<summary>More</summary>"))
    }

    @Test func tabsAndDetails() {
        let out = html("=== \"One\"\n    First\n\n=== \"Two\"\n    Second")
        #expect(out.contains("<details name=\"tabs-1\" open>\n<summary>One</summary>\n<p>First</p>\n</details>"))
        #expect(out.contains("<details name=\"tabs-1\">\n<summary>Two</summary>"))
        #expect(html("<details open><summary>S</summary>\n\n*x*\n\n</details>").contains("<details open>\n<summary>S</summary>\n<p><em>x</em></p>"))
    }

    @Test func codeMathAndDiagrams() {
        #expect(html("```swift\nlet a = \"<b>\"\n```") == """
        <pre><code class="language-swift"><span class="hl-keyword">let</span> a = <span class="hl-string">&quot;&lt;b&gt;&quot;</span>
        </code></pre>

        """)
        #expect(!html("```swift\nlet a = 1\n```", HTMLOptions(highlightsCode: false)).contains("<span"))
        #expect(html("$a<b$") == "<p><span class=\"math\">\\(a&lt;b\\)</span></p>\n")
        #expect(html("$$\nx^2\n$$") == "<div class=\"math\">\\[x^2\\]</div>\n")
        #expect(html("```mermaid\ngraph TD\nA-->B\n```") == "<pre class=\"mermaid\">graph TD\nA--&gt;B</pre>\n")
    }

    @Test func imagesForLightAndDark() {
        let out = html("""
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="dark.png">
          <source media="(prefers-color-scheme: light)" srcset="light.png">
          <img src="light.png" alt="Logo" width="120">
        </picture>
        """)
        #expect(out.contains("<picture><source media=\"(prefers-color-scheme: dark)\" srcset=\"dark.png\"><img src=\"light.png\" alt=\"Logo\" width=\"120\" /></picture>"))
        #expect(html("![a](x.png#gh-dark-mode-only)").contains("<img src=\"x.png\" alt=\"a\" class=\"dark-only\" />"))
    }

    @Test func frontMatterIsLeftOut() {
        #expect(html("---\ntitle: T\n---\n\nText") == "<p>Text</p>\n")
    }

    // MARK: Addresses

    @Test func relativeAddressesResolveAgainstTheDocument() {
        let base = HTMLOptions(baseURL: URL(string: "https://raw.githubusercontent.com/o/r/main/docs/a.md"))
        #expect(html("[x](b.md#c)", base).contains("href=\"https://github.com/o/r/blob/main/docs/b.md#c\""))
        #expect(html("![x](/img/a.png)", base).contains("src=\"https://raw.githubusercontent.com/o/r/main/img/a.png\""))
        #expect(html("[x](#here)", base).contains("href=\"#here\""))
        #expect(html("[x](mailto:a@b.c)", base).contains("href=\"mailto:a@b.c\""))
        #expect(html("![x](a%20b.png)", base).contains("/docs/a%20b.png\""))
        #expect(html("![x](<a b.png>)", base).contains("/docs/a%20b.png\""))
        // A file's path stays private.
        let file = HTMLOptions(baseURL: URL(filePath: "/Users/someone/Documents/a.md"))
        #expect(html("[x](b.md)", file) == "<p><a href=\"b.md\">x</a></p>\n")
    }

    // MARK: Hostile input

    @Test(arguments: [
        "javascript:alert(1)", "JavaScript:alert(1)", "java&#x0A;script:alert(1)", "java&Tab;script:alert(1)",
        "&#1;javascript:alert(1)", "javascript&colon;alert(1)", "vbscript:x", "data:text/html,x", "file:///etc/passwd", "blob:x",
    ])
    func unsafeLinksBecomeText(_ url: String) {
        for source in ["[a](<\(url)>)", "[a][r]\n\n[r]: <\(url)>", "<a href=\"\(url)\">a</a>", "<p align=\"center\"><a href=\"\(url)\">a</a></p>"] {
            let out = html(source)
            #expect(!out.contains("href"), "\(source) gave \(out)")
            #expect(out.contains("a"))
        }
        #expect(!html("![a](<\(url)>)").contains("src"))
        #expect(!html("[a](<\(url)>)", HTMLOptions(baseURL: URL(string: "https://example.com/a.md"))).contains("href"))
    }

    @Test func embeddedDataOnlyInImages() {
        #expect(html("![a](data:image/png;base64,AAAA)").contains("src=\"data:image/png;base64,AAAA\""))
        #expect(html("![a](data:image/svg+xml,x)").contains("src=\"data:image/svg+xml,x\""))
        #expect(!html("[a](data:image/svg+xml,x)").contains("href"))
        #expect(html("![a](data:text/html,x)") == "<p>a</p>\n")
        #expect(!html("[a](data:image/png;base64,AAAA)").contains("href"))
    }

    @Test func documentHTMLKeepsOnlyBareFormattingTags() {
        #expect(html("<kbd onclick=\"x()\">K</kbd>") == "<p><kbd>K</kbd></p>\n")
        #expect(html("a <b>b") == "<p>a <b>b</b></p>\n")
        #expect(html("a </kbd>b") == "<p>a b</p>\n")
        #expect(html("<b><i>x</b></i>y") == "<p><b><i>x</i></b>y</p>\n")
        #expect(html("*<u>a* b</u>") == "<p><em><u>a</u></em> b</p>\n")
        #expect(html("<script>alert(1)</script>").contains("&lt;script&gt;"))
        #expect(!html("x <img src=a onerror=\"alert(1)\">").contains("onerror"))
    }

    /// `<` or `"` followed by a combining mark is one `Character` that isn't `<` or `"`.
    @Test func escapingIsNotFooledByCombiningMarks() {
        #expect(html("\\<\u{338}img>").contains("&lt;\u{338}"))
        #expect(html("[a](b '\"\u{301} onclick=x')").contains("title=\"&quot;\u{301} onclick=x\""))
        #expect(html("```\n<\u{301}script>\n```").contains("&lt;\u{301}script"))
    }

    @Test func attributesFromTheDocumentCantEscape() {
        for source in ["```a\"onclick=\"x\ncode\n```", "![\" onerror=\"x](a.png)", "# T {#a\"onclick=\"x}",
                       "<a id='x\"onclick=\"y'></a>text", "a[^\"x=\"]\n\n[^\"x=\"]: n", "*[AB]: \" onclick=\"x\n\nAB"] {
            let out = html(source)
            #expect(HTMLCheck.problem(in: out) == nil, "\(source) gave \(out)")
            #expect(!out.contains("\"onclick=\"") && !out.contains("\" onclick=\"") && !out.contains("\" onerror=\""), "\(out)")
        }
    }

    /// Every spec example, and a mix of all the syntax, gives balanced tags the writer knows.
    @Test func outputIsAlwaysWellFormed() throws {
        var sources: [String] = []
        for file in ["commonmark-0.31.2.json", "gfm-0.29-extensions.json"] {
            let data = try Data(contentsOf: SpecTests.directory.appending(path: file))
            sources += try JSONDecoder().decode([SpecTests.Example].self, from: data).map(\.markdown)
        }
        sources.append(sources.joined(separator: "\n\n"))
        for source in sources {
            for options: MarkdownParser.Options in [[], .untrusted, .strictCommonMark] {
                let out = html(source, parse: options)
                if let problem = HTMLCheck.problem(in: out) {
                    Issue.record("\(problem)\nMarkdown: \(source.prefix(300).debugDescription)\nHTML: \(out.prefix(600))")
                }
            }
        }
    }

    // MARK: Pages

    @Test func page() {
        let document = MarkdownParser.parse("# A <b> & C\n\nText")
        let page = document.htmlPage(language: "en", head: "<meta name=\"x\">")
        #expect(page.hasPrefix("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">"))
        #expect(page.contains("<title>\(HTMLWriter.escape(document.title ?? ""))</title>"))
        #expect(page.contains(HTMLOptions.defaultStylesheet))
        #expect(page.contains("<meta name=\"x\">\n</head>"))
        #expect(!page.contains("<script"))
        #expect(document.htmlPage(title: "</title><script>").contains("<title>&lt;/title&gt;&lt;script&gt;</title>"))
        #expect(!document.htmlPage(stylesheet: "").contains("<style>"))
    }

    @Test func streamedDocumentsExportTheSame() {
        let source = "# T\n\na[^1] **b**\n\n- x\n- y\n\n[^1]: n"
        var stream = MarkdownStream()
        for character in source { stream.append(String(character)) }
        #expect(stream.document.html() == html(source))
    }
}

/// A strict check of the writer's own output: known tags, balanced, quoted attributes, no handlers.
enum HTMLCheck {
    private static let void: Set<String> = ["br", "hr", "img", "input", "source"]
    private static let known: Set<String> = [
        "a", "abbr", "b", "big", "blockquote", "br", "cite", "code", "dd", "del", "details", "div", "dl", "dt", "em",
        "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img", "input", "ins", "kbd", "li", "mark", "ol", "p", "picture",
        "pre", "q", "s", "samp", "section", "small", "source", "span", "strike", "strong", "sub", "summary", "sup",
        "table", "tbody", "td", "th", "thead", "tr", "tt", "u", "ul", "var",
    ]
    private static let attributes: Set<String> = [
        "align", "alt", "aria-label", "checked", "class", "disabled", "height", "href", "id", "media", "name", "open",
        "src", "srcset", "start", "title", "type", "value", "width",
    ]

    static func problem(in html: String) -> String? {
        let tag = /<(\/?)([a-z0-9]+)((?: [a-z-]+(?:="[^"<>]*")?)*)( ?\/)?>/
        var stack: [String] = []
        // Scalar semantics, as a browser reads it.
        var rest = Substring(html).unicodeScalars
        while let start = rest.firstIndex(of: "<") {
            rest = rest[start...]
            guard let match = Substring(rest).prefixMatch(of: tag.matchingSemantics(.unicodeScalar)) else {
                return "Not a tag: \(String(rest.prefix(60)))"
            }
            let name = String(match.2)
            guard known.contains(name) else { return "Unknown tag \(name)" }
            for attribute in match.3.matches(of: /([a-z-]+)(="[^"]*")?/.matchingSemantics(.unicodeScalar))
            where !attributes.contains(String(attribute.1)) { return "Unknown attribute in \(match.0)" }
            if match.1 == "/" {
                guard stack.popLast() == name else { return "Unbalanced </\(name)>" }
            } else if !void.contains(name) {
                stack.append(name)
            }
            rest = rest[match.range.upperBound...]
        }
        return stack.isEmpty ? nil : "Unclosed \(stack)"
    }
}
