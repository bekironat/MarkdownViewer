import CoreGraphics
import Testing
@testable import MarkdownCore

@Suite("Mermaid")
struct MermaidTests {
    @Test func flowchartParsing() throws {
        let diagram = MermaidParser.parse("""
        flowchart LR
            A[Start] --> B{Is it?}
            B -->|Yes| C(Do it)
            B -- No --> D([Skip]) & E[(DB)]
            C -.-> F((End)); D ==> F
            subgraph group [My Group]
              C
              D
            end
            classDef red fill:#f00
        """)
        guard case .flowchart(let f) = diagram else { Issue.record("not flowchart"); return }
        #expect(f.direction == .leftToRight)
        #expect(f.nodes.map(\.id) == ["A", "B", "C", "D", "E", "F"])
        #expect(f.nodes[1].shape == .diamond && f.nodes[1].label == "Is it?")
        #expect(f.nodes[3].shape == .stadium)
        #expect(f.nodes[4].shape == .cylinder)
        #expect(f.nodes[5].shape == .circle)
        #expect(f.edges.count == 6)
        #expect(f.edges[1].label == "Yes")
        #expect(f.edges[2].label == "No" && f.edges[3].label == "No")
        #expect(f.edges[4].stroke == .dotted)
        #expect(f.edges[5].stroke == .thick)
        #expect(f.subgraphs.first?.title == "My Group")
        #expect(f.subgraphs.first?.nodeIDs == ["C", "D"])
    }

    @Test func flowchartLayoutHasNoOverlaps() {
        guard case .flowchart(let f) = MermaidParser.parse("""
        graph TD
          A --> B & C & D
          B --> E
          C --> E
          D --> F
          E --> F
          F --> A
        """) else { return }
        let layout = FlowchartLayout.make(f)
        #expect(layout.nodes.count == 6)
        #expect(layout.edges.count == 8)
        for (i, a) in layout.nodes.enumerated() {
            for b in layout.nodes[(i + 1)...] {
                #expect(!a.frame.intersects(b.frame), "\(a.id) overlaps \(b.id)")
            }
            #expect(a.frame.minX >= 0 && a.frame.maxX <= layout.size.width)
            #expect(a.frame.minY >= 0 && a.frame.maxY <= layout.size.height)
        }
        // Top-down: A above B, E above F.
        let y = Dictionary(uniqueKeysWithValues: layout.nodes.map { ($0.id, $0.frame.midY) })
        #expect(y["A"]! < y["B"]! && y["E"]! < y["F"]!)
    }

    @Test func sequenceParsing() {
        guard case .sequence(let s) = MermaidParser.parse("""
        sequenceDiagram
            autonumber
            actor U as User
            participant S as Server
            U->>S: Request
            S-->>U: Response
            alt ok
              S->>S: cache
            else fail
              S--xU: error
            end
            Note over U,S: done
        """) else { Issue.record("not sequence"); return }
        #expect(s.participants.map(\.label) == ["User", "Server"])
        #expect(s.participants[0].isActor)
        #expect(s.autonumber)
        #expect(s.events.count == 8)
        #expect(s.events[1] == .message(from: "S", to: "U", text: "Response", line: .dashed, arrow: .filled))
        let layout = SequenceLayout.make(s)
        #expect(layout.messages.count == 4)
        #expect(layout.blocks.count == 1 && layout.blocks[0].dividers.count == 1)
        #expect(layout.size.width > 200)
    }

    @Test func stateAndPie() {
        guard case .flowchart(let st) = MermaidParser.parse("""
        stateDiagram-v2
            [*] --> Idle
            Idle --> Running : start
            Running --> [*]
        """) else { Issue.record("not state"); return }
        #expect(st.nodes.count == 4)
        #expect(st.nodes.first?.shape == .startState)
        #expect(st.edges[1].label == "start")

        guard case .pie(let p) = MermaidParser.parse("pie title Pets\n  \"Dogs\" : 386\n  \"Cats\" : 85.5") else {
            Issue.record("not pie"); return
        }
        #expect(p.title == "Pets")
        #expect(p.slices == [PieSlice(label: "Dogs", value: 386), PieSlice(label: "Cats", value: 85.5)])
        if case .unsupported(let kind) = MermaidParser.parse("quadrantChart\n title x") { #expect(kind == "quadrantchart") }
        else { Issue.record("quadrantChart should be unsupported") }
    }
}
