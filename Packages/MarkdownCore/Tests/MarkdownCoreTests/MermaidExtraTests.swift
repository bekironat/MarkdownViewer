import CoreGraphics
import Foundation
import Testing
@testable import MarkdownCore

@Suite("More Mermaid diagrams")
struct MermaidExtraTests {
    @Test func quadrantChart() throws {
        guard case .quadrant(let q) = MermaidParser.parse("""
        quadrantChart
            title Campaigns
            x-axis Low Reach --> High Reach
            y-axis Low Engagement
            quadrant-1 Expand
            quadrant-3 Re-evaluate
            Campaign A: [0.3, 0.6]
            Point B:::hot: [1.4, -0.2] radius: 10
        """) else { Issue.record("not a quadrant chart"); return }
        #expect(q.title == "Campaigns")
        #expect(q.xAxis == ("Low Reach", "High Reach") && q.yAxis == ("Low Engagement", ""))
        #expect(q.quadrants == ["Expand", "", "Re-evaluate", ""])
        #expect(q.points == [QuadrantPoint(label: "Campaign A", x: 0.3, y: 0.6), QuadrantPoint(label: "Point B", x: 1, y: 0)])
    }

    @Test func xyChart() {
        guard case .xyChart(let c) = MermaidParser.parse("""
        xychart-beta horizontal
            title "Sales"
            x-axis "Month" [jan, "feb, early", mar]
            y-axis "Revenue" 0 --> 100
            bar [10, 20, 30]
            line [5, 15, 25]
        """) else { Issue.record("not an XY chart"); return }
        #expect(c.horizontal && c.title == "Sales" && c.xTitle == "Month" && c.yTitle == "Revenue")
        #expect(c.categories == ["jan", "feb, early", "mar"])
        #expect(c.yRange == 0...100)
        #expect(c.series.map(\.kind) == [.bar, .line] && c.series[0].values == [10, 20, 30])
    }

    @Test func xyChartNumbersANumericAxis() {
        guard case .xyChart(let c) = MermaidParser.parse("xychart-beta\n x-axis 1 --> 5\n line [1, 2, 3, 4, 5]") else {
            Issue.record("not an XY chart"); return
        }
        #expect(c.categories == ["1", "2", "3", "4", "5"])
        guard case .xyChart(let plain) = MermaidParser.parse("xychart-beta\n bar [4, 5]") else { return }
        #expect(plain.categories == ["1", "2"])
    }

    @Test func sankey() {
        guard case .sankey(let s) = MermaidParser.parse("""
        sankey-beta
        %% source,target,value
        "Bio, conversion",Losses,26.8
        A,B,10
        A,A,5
        bad line
        B,C,-3
        """) else { Issue.record("not a sankey diagram"); return }
        #expect(s.links == [SankeyLink(source: "Bio, conversion", target: "Losses", value: 26.8), SankeyLink(source: "A", target: "B", value: 10)])
    }

    @Test func sankeyLayoutFillsColumnsAndConservesFlow() throws {
        guard case .sankey(let s) = MermaidParser.parse("sankey-beta\nA,B,10\nA,C,30\nB,D,10\nC,D,30") else { return }
        let layout = SankeyLayout.make(s, size: CGSize(width: 300, height: 200))
        #expect(layout.columns == 3)
        let d = try #require(layout.nodes.first { $0.name == "D" })
        #expect(d.column == 2 && abs(d.frame.maxX - 300) < 0.5)
        let a = try #require(layout.nodes.first { $0.name == "A" })
        let outOfA = layout.links.filter { layout.nodes[$0.source].name == "A" }.map(\.thickness).reduce(0, +)
        #expect(abs(outOfA - a.frame.height) < 0.5)
        // A cycle still lays out.
        guard case .sankey(let cycle) = MermaidParser.parse("sankey-beta\nA,B,1\nB,A,1") else { return }
        #expect(SankeyLayout.make(cycle, size: CGSize(width: 100, height: 100)).nodes.count == 2)
    }

    @Test func requirementDiagram() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        requirementDiagram
            requirement test_req {
            id: 1
            text: "the test text."
            risk: high
            }
            element test_entity {
            type: simulation
            }
            test_entity - satisfies -> test_req
            test_req <- copies - test_entity
        """) else { Issue.record("not a flowchart"); return }
        #expect(f.nodes.map(\.id) == ["test_req", "test_entity"])
        #expect(f.nodes[0].label.hasPrefix("«Requirement»\ntest_req\n"))
        #expect(f.nodes[0].label.contains("Text: the test text.") && f.nodes[0].label.contains("Risk: High"))
        #expect(f.edges.map(\.label) == ["«satisfies»", "«copies»"])
        #expect(f.edges.allSatisfy { $0.from == "test_entity" && $0.to == "test_req" })
    }

    @Test func c4Diagram() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        C4Container
          title Containers
          Person(user, "Customer", "Buys things", $tags="v1")
          System_Boundary(sb, "Shop") {
            Container(web, "Web App", "Swift", "Serves pages")
            ContainerDb(db, "Database", "Postgres")
          }
          Rel(user, web, "Uses", "HTTPS")
          BiRel(web, db, "Reads")
          Rel_Back(db, user, "Notifies")
          UpdateLayoutConfig($c4ShapeInRow="3")
        """) else { Issue.record("not a flowchart"); return }
        #expect(Set(f.nodes.map(\.id)) == ["user", "web", "db"])
        #expect(f.nodes.first { $0.id == "web" }?.label == "«container»\nWeb App\n[Swift]\nServes pages")
        #expect(f.nodes.first { $0.id == "db" }?.shape == .cylinder)
        #expect(f.nodes.first { $0.id == "user" }?.label == "«person»\nCustomer\nBuys things")
        #expect(f.subgraphs.map(\.title) == ["Shop\n[System]"])
        #expect(Set(f.subgraphs[0].nodeIDs) == ["web", "db"])
        #expect(f.edges.count == 3)
        #expect(f.edges[0].label == "Uses\n[HTTPS]" && f.edges[1].startHead == .arrow)
        #expect(f.edges[2].from == "user" && f.edges[2].to == "db")
    }

    @Test func architectureDiagram() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        architecture-beta
            group api(cloud)[API]
            group inner[Inner] in api
            service db(database)[Database] in inner
            service server(server)[Server] in api
            junction j
            db:L -- R:server
            server:R --> L:j
        """) else { Issue.record("not a flowchart"); return }
        #expect(f.direction == .leftToRight)
        #expect(f.nodes.first { $0.id == "db" }?.label == "⛁ Database")
        #expect(f.subgraphs.first { $0.id == "inner" }?.parent == "api")
        #expect(f.subgraphs.first { $0.id == "inner" }?.nodeIDs == ["db"])
        // `db:L -- R:server` puts the server on the left, so the edge is turned around.
        #expect(f.edges[0].from == "server" && f.edges[0].to == "db")
        #expect(f.edges[1].endHead == .arrow)
    }

    @Test func architectureGroupsThatContainThemselvesDontLoop() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        architecture-beta
            group a[A] in b
            group b[B] in a
            service s[S] in a
        """) else { return }
        _ = FlowchartLayout.make(f)
        #expect(f.subgraphs.contains { $0.parent == nil })
    }

    @Test func blockDiagram() throws {
        guard case .block(let b) = MermaidParser.parse("""
        block-beta
          columns 3
          a["Front end"] b("API") c[("DB")]
          d:2 space
          block:g:3
            columns 2
            e f
          end
          arrow<["go"]>(right)
          a --> b
          b -- "SQL" --> c
        """) else { Issue.record("not a block diagram"); return }
        let layout = FlowchartLayout.make(b)
        let frames = Dictionary(uniqueKeysWithValues: layout.nodes.map { ($0.id, $0.frame) })
        let a = try #require(frames["a"]), c = try #require(frames["c"]), d = try #require(frames["d"])
        #expect(abs(a.minY - c.minY) < 0.5 && c.minX > a.maxX, "a and c share the first row")
        #expect(d.minY > a.maxY && abs(d.minX - a.minX) < 0.5 && d.width > a.width * 1.9, "d spans two columns")
        #expect(layout.nodes.first { $0.id == "c" }?.shape == .cylinder)
        #expect(layout.nodes.first { $0.id == "arrow" }?.label.lines == ["go"])
        #expect(layout.clusters.count == 1)
        let e = try #require(frames["e"]), f = try #require(frames["f"])
        #expect(abs(e.minY - f.minY) < 0.5 && layout.clusters[0].frame.contains(e))
        #expect(layout.edges.count == 2 && layout.edges[1].label?.lines == ["SQL"])
    }

    @Test func unclosedBlocksAndKindNames() {
        guard case .block(let b) = MermaidParser.parse("block-beta\nblock:x\nblock:y\na b") else { Issue.record("not a block diagram"); return }
        #expect(FlowchartLayout.make(b).nodes.count == 2)
        #expect(MermaidParser.kindName(of: "C4Context\n") == "C4 diagram")
        #expect(MermaidParser.kindName(of: "sankey-beta\n") == "Sankey diagram")
    }

    @Test func clusterTitlesStayClearOfEdgeLabels() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        C4Context
          Person(reader, "Reader", "Opens Markdown files")
          System_Boundary(app, "Markdown Viewer") {
            System(viewer, "Reader", "Renders documents natively")
          }
          Rel(reader, viewer, "Reads with")
        """) else { Issue.record("not a flowchart"); return }
        let layout = FlowchartLayout.make(f)
        func rect(_ l: DiagramLabel) -> CGRect {
            CGRect(x: l.center.x - l.size.width / 2, y: l.center.y - l.size.height / 2, width: l.size.width, height: l.size.height)
        }
        for cluster in layout.clusters {
            for edge in layout.edges { if let label = edge.label { #expect(!rect(label).intersects(rect(cluster.title))) } }
            #expect(cluster.frame.contains(rect(cluster.title)))
        }
    }

    @Test func repeatedSubgraphIDsDontCrash() {
        guard case .flowchart(let f) = MermaidParser.parse("flowchart TD\nsubgraph s\na\nend\nsubgraph s\nb\nend\ns --> a") else {
            Issue.record("not a flowchart"); return
        }
        #expect(FlowchartLayout.make(f).nodes.count >= 2)
    }

    @Test func hostileInputsStayBoundedAndFast() {
        let sources = [
            "quadrantChart\n" + String(repeating: "p: [0.5, 0.5]\n", count: 20_000),
            "xychart-beta\nbar [" + Array(repeating: "1", count: 50_000).joined(separator: ",") + "]",
            "sankey-beta\n" + (0..<5_000).map { "n\($0),n\($0 + 1),1" }.joined(separator: "\n"),
            "block-beta\n" + String(repeating: "block\n", count: 500) + String(repeating: "a ", count: 5_000),
            "requirementDiagram\n" + (0..<3_000).map { "element e\($0) {\n}" }.joined(separator: "\n"),
            "C4Context\n" + String(repeating: "Boundary(b, \"B\") {\n", count: 3_000),
            "architecture-beta\n" + (0..<3_000).map { "service s\($0)[S]\ns\($0):R -- L:s\($0 + 1)" }.joined(separator: "\n"),
        ]
        for source in sources {
            let elapsed = ContinuousClock().measure {
                switch MermaidParser.parse(source) {
                case .flowchart(let f): _ = FlowchartLayout.make(f)
                case .block(let b): _ = FlowchartLayout.make(b)
                case .sankey(let s): _ = SankeyLayout.make(s, size: CGSize(width: 600, height: 400))
                default: break
                }
            }
            #expect(elapsed < .seconds(5), "\(source.prefix(20)) took \(elapsed)")
        }
    }
}
