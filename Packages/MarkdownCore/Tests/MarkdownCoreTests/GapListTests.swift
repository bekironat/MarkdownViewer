import Foundation
import Testing
@testable import MarkdownCore

private func inlines(_ source: String, options: MarkdownParser.Options = []) -> [MarkdownInline] {
    guard case .paragraph(let inlines)? = MarkdownParser.parse(source, options: options).blocks.first else { return [] }
    return inlines
}

@Suite("Image size attributes")
struct ImageAttributeTests {
    @Test func widthAndHeight() {
        #expect(inlines("![logo](a.png){width=120 height=\"80px\"}")
                == [.image(source: "a.png", alt: "logo", title: nil, width: 120, height: 80)])
    }

    @Test func classesIgnoredAndPercentNotASize() {
        #expect(inlines("![x](a.png){.wide #hero width=50%}")
                == [.image(source: "a.png", alt: "x", title: nil, width: nil, height: nil)])
    }

    @Test func otherBracesStayText() {
        #expect(inlines("![x](a.png){not attributes}")
                == [.image(source: "a.png", alt: "x", title: nil), .text("{not attributes}")])
        #expect(inlines("[link](a){width=3}") == [.link(destination: "a", title: nil, content: [.text("link")]),
                                                  .text("{width=3}")])
    }
}

@Suite("Wiki links")
struct WikiLinkTests {
    @Test(arguments: [
        ("[[Getting Started]]", "Getting%20Started.md", "Getting Started"),
        ("[[Install|how to install]]", "Install.md", "how to install"),
        ("[[Guide#First Steps]]", "Guide.md#first-steps", "Guide › First Steps"),
        ("[[#Local Section]]", "#local-section", "Local Section"),
        ("[[notes.md]]", "notes.md", "notes.md"),
    ])
    func links(source: String, destination: String, text: String) {
        #expect(inlines(source) == [.link(destination: destination, title: nil, content: [.text(text)])])
    }

    @Test(arguments: ["[[]]", "[[a\nb]]", "[[a [b]]]", "`[[code]]`"])
    func notWikiLinks(source: String) {
        #expect(!inlines(source).contains { if case .link = $0 { true } else { false } })
    }
}

@Suite("Smart punctuation")
struct SmartPunctuationTests {
    @Test(arguments: [
        ("\"Hello,\" she said.", "“Hello,” she said."),
        ("It's Swift's 'best' year", "It’s Swift’s ‘best’ year"),
        ("the '90s", "the ’90s"),
        ("pages 1--5 --- done...", "pages 1–5 — done…"),
        ("a - b", "a - b"),
    ])
    func converts(source: String, expected: String) {
        #expect(inlines(source, options: .smartPunctuation) == [.text(expected)])
    }

    @Test func offByDefault() {
        #expect(inlines("\"a\" -- b...") == [.text("\"a\" -- b...")])
    }

    @Test func quotesAcrossEmphasisAndNotInCode() {
        #expect(inlines("\"*hi*\" `\"x\"`", options: .smartPunctuation)
                == [.text("“"), .emphasis([.text("hi")]), .text("” "), .code("\"x\"")])
    }

    @Test func headingOutlineUsesCurlyText() {
        let doc = MarkdownParser.parse("# \"Quoted\"", options: .smartPunctuation)
        #expect(doc.outline.first?.title == "“Quoted”")
        #expect(doc.outline.first?.anchor == "quoted")
    }
}

@Suite("More highlighted languages")
struct MoreLanguageTests {
    func kinds(_ code: String, _ lang: String) -> [String: TokenKind] {
        var out: [String: TokenKind] = [:]
        for seg in SyntaxHighlighter.highlight(code, language: lang) where seg.kind != .plain {
            out[seg.text.trimmingCharacters(in: .whitespacesAndNewlines)] = seg.kind
        }
        return out
    }

    @Test(arguments: [("csharp", "public"), ("php", "function"), ("dart", "final"), ("lua", "local"),
                      ("haskell", "where"), ("scala", "val"), ("elixir", "defmodule"), ("powershell", "param"),
                      ("zig", "const"), ("julia", "struct"), ("perl", "sub"), ("graphql", "query"),
                      ("proto", "message"), ("groovy", "def"), ("r", "function")])
    func keywords(language: String, keyword: String) {
        #expect(SyntaxHighlighter.displayName(for: language) != "Code")
        #expect(kinds("\(keyword) x", language)[keyword] == .keyword)
    }

    @Test func blockCommentsThatStartLikeLineComments() {
        #expect(kinds("--[[ a\nb ]] local", "lua")["--[[ a\nb ]]"] == .comment)
        #expect(kinds("#= a\nb =# end", "julia")["#= a\nb =#"] == .comment)
        #expect(kinds("<# a\nb #> param", "powershell")["<# a\nb #>"] == .comment)
    }
}

@Suite("More Mermaid diagrams")
struct MoreMermaidTests {
    static func flowchart(_ source: String) -> FlowchartDiagram? {
        if case .flowchart(let f) = MermaidParser.parse(source) { return f }
        return nil
    }

    @Test func classDiagram() throws {
        let f = try #require(Self.flowchart("""
        classDiagram
            direction LR
            class Animal {
                <<abstract>>
                +String name
                +speak() void
            }
            Animal <|-- Dog
            Dog "1" *-- "4" Leg : has
            Dog : +bark()
        """))
        #expect(f.direction == .leftToRight)
        #expect(f.nodes.map(\.id) == ["Animal", "Dog", "Leg"])
        #expect(f.nodes[0].label.hasPrefix("«abstract»\nAnimal\n"))
        #expect(f.nodes[0].label.contains("+speak() void"))
        #expect(f.nodes[1].label.contains("+bark()"))
        #expect(f.edges.count == 2)
        #expect(f.edges[0].startHead == .arrow && f.edges[0].endHead == .none)
        #expect(f.edges[1].startHead == .circle)
        #expect(f.edges[1].label == "1 · has · 4")
        #expect(MermaidParser.kindName(of: "classDiagram\nA") == "Class diagram")
    }

    @Test func erDiagram() throws {
        let f = try #require(Self.flowchart("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
            ORDER ||..|{ "LINE ITEM" : contains
            CUSTOMER {
                string name PK "full name"
                int age
            }
        """))
        #expect(f.nodes.map(\.id) == ["CUSTOMER", "ORDER", "LINE ITEM"])
        #expect(f.edges[0].label == "places\n1 : 0..*")
        #expect(f.edges[1].stroke == .dotted)
        #expect(f.edges[1].label == "contains\n1 : 1..*")
        #expect(f.nodes[0].label.contains("string name  PK  full name"))
    }

    @Test func mindmap() throws {
        let f = try #require(Self.flowchart("""
        mindmap
          root((Project))
            Goals
              Speed
            [Risks]
        """))
        #expect(f.nodes.map(\.label) == ["Project", "Goals", "Speed", "Risks"])
        #expect(f.edges.map { "\($0.from)>\($0.to)" } == ["m0>m1", "m1>m2", "m0>m3"])
    }

    @Test func gitGraph() throws {
        let f = try #require(Self.flowchart("""
        gitGraph
            commit id: "init"
            branch feature
            commit
            checkout main
            commit tag: "v1"
            merge feature
        """))
        #expect(f.nodes.count == 4)
        #expect(f.nodes[0].label == "init")
        #expect(f.nodes[2].label == "v1")
        #expect(f.edges.filter { $0.to == "g3" }.map(\.from).sorted() == ["g1", "g2"])
        #expect(f.subgraphs.map(\.title) == ["feature"])
    }

    @Test func gantt() throws {
        guard case .gantt(let g) = MermaidParser.parse("""
        gantt
            title Release
            dateFormat YYYY-MM-DD
            section Build
            Design      :done, a1, 2026-01-01, 10d
            Implement   :crit, a2, after a1, 2w
            section Ship
            Launch      :milestone, 2026-02-01, 0d
            Follow up   :3d
        """) else { Issue.record("not gantt"); return }
        #expect(g.title == "Release")
        #expect(g.sections.map(\.name) == ["Build", "Ship"])
        let design = g.sections[0].tasks[0]
        let implement = g.sections[0].tasks[1]
        #expect(design.isDone)
        #expect(implement.isCritical)
        #expect(implement.start == design.end)
        #expect(implement.end.timeIntervalSince(implement.start) == 14 * 86_400)
        #expect(g.sections[1].tasks[0].isMilestone)
        #expect(g.sections[1].tasks[1].start == g.sections[1].tasks[0].end)
    }

    @Test func timeline() throws {
        guard case .timeline(let t) = MermaidParser.parse("""
        timeline
            title Social media
            section Early
            2002 : LinkedIn
            2004 : Facebook : Google
                 : Flickr
        """) else { Issue.record("not timeline"); return }
        #expect(t.title == "Social media")
        #expect(t.sections.first?.periods == [
            TimelinePeriod(label: "2002", events: ["LinkedIn"]),
            TimelinePeriod(label: "2004", events: ["Facebook", "Google", "Flickr"]),
        ])
    }

    @Test func journey() throws {
        guard case .journey(let j) = MermaidParser.parse("""
        journey
            title My day
            section Work
            Make tea: 5: Me
            Commute: 1: Me, Cat
            Bad line
        """) else { Issue.record("not journey"); return }
        #expect(j.sections.first?.tasks == [
            JourneyTask(name: "Make tea", score: 5, actors: ["Me"]),
            JourneyTask(name: "Commute", score: 1, actors: ["Me", "Cat"]),
        ])
    }

    @Test(arguments: ["classDiagram", "erDiagram", "mindmap", "gitGraph", "gantt", "timeline", "journey"])
    func hostileInputIsBounded(kind: String) {
        let body = (0..<20_000).map { i in
            switch kind {
            case "mindmap": String(repeating: " ", count: i % 50) + "n\(i)"
            case "gitGraph": i % 3 == 0 ? "branch b\(i)" : "commit"
            case "gantt": "t\(i) :\(i)d"
            case "journey": "t\(i): 3: a"
            case "timeline": "\(i) : e"
            default: "A\(i) --> A\(i + 1)"
            }
        }.joined(separator: "\n")
        let elapsed = ContinuousClock().measure { _ = MermaidParser.parse(kind + "\n" + body) }
        #expect(elapsed < .seconds(3))
    }
}

@Suite("Audit regressions")
struct AuditRegressionTests {
    @Test func wikiLinkWithSchemeStaysAPageName() {
        #expect(inlines("[[zoommtg:join]]")
                == [.link(destination: "zoommtg%3Ajoin.md", title: nil, content: [.text("zoommtg:join")])])
    }

    @Test func oversizedImageDimensionsAreDropped() {
        #expect(inlines("![x](a.png){width=4001 height=4000}")
                == [.image(source: "a.png", alt: "x", title: nil, width: nil, height: 4000)])
        #expect(HTMLConverter.dimension("99999") == nil)
        #expect(HTMLConverter.dimension("320") == 320)
    }

    @Test func definitionKeepsRelativeIndentation() {
        let doc = MarkdownParser.parse("Term\n:   - one\n\n        - nested\n")
        guard case .definitionList(let items)? = doc.blocks.first,
              case .list(let outer)? = items.first?.definitions.first?.first else {
            Issue.record("expected a list inside the definition: \(doc.blocks)"); return
        }
        #expect(outer.items.count == 1)
        #expect(outer.items.first?.blocks.contains { if case .list = $0 { true } else { false } } == true)
    }
}
