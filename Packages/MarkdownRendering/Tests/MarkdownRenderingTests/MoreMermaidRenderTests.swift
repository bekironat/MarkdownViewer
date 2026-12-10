import AppKit
import MarkdownCore
import SwiftUI
import Testing
@testable import MarkdownRendering

/// Every newer diagram type draws natively, not as its source.
@MainActor @Test func newerMermaidTypesDraw() throws {
    let samples: [(String, String)] = [
        ("quadrant", """
        quadrantChart
            title Reach and engagement of campaigns
            x-axis Low Reach --> High Reach
            y-axis Low Engagement --> High Engagement
            quadrant-1 We should expand
            quadrant-2 Need to promote
            quadrant-3 Re-evaluate
            quadrant-4 May be improved
            Campaign A: [0.3, 0.6]
            Campaign B: [0.45, 0.23]
            Campaign C: [0.57, 0.69]
            Campaign D: [0.78, 0.34]
            Campaign E: [0.40, 0.34]
            Campaign F: [0.35, 0.78]
        """),
        ("xy", """
        xychart-beta
            title "Sales Revenue"
            x-axis [jan, feb, mar, apr, may, jun, jul, aug, sep, oct, nov, dec]
            y-axis "Revenue (in $)" 4000 --> 11000
            bar [5000, 6000, 7500, 8200, 9500, 10500, 11000, 10200, 9200, 8500, 7000, 6000]
            line [5000, 6000, 7500, 8200, 9500, 10500, 11000, 10200, 9200, 8500, 7000, 6000]
        """),
        ("sankey", """
        sankey-beta
        Agricultural 'waste',Bio-conversion,124.729
        Bio-conversion,Liquid,0.597
        Bio-conversion,Losses,26.862
        Bio-conversion,Solid,280.322
        Bio-conversion,Gas,81.144
        Biofuel imports,Liquid,35
        Biomass imports,Solid,35
        Coal imports,Coal,11.606
        Coal reserves,Coal,63.965
        Coal,Solid,75.571
        Liquid,Transport,100
        Solid,Industry,300
        Gas,Industry,81
        """),
        ("block", """
        block-beta
          columns 3
          a["Frontend"] b("API") c[("Database")]
          d["Wide block"]:2 e(("Cache"))
          block:group1:3
            columns 2
            h["Worker 1"] i["Worker 2"]
          end
          a --> b
          b -- "SQL" --> c
          b --> e
        """),
        ("requirement", """
        requirementDiagram
            requirement test_req {
            id: 1
            text: the test text.
            risk: high
            verifymethod: test
            }
            element test_entity {
            type: simulation
            }
            test_entity - satisfies -> test_req
        """),
        ("c4", """
        C4Context
          title System Context diagram for Internet Banking System
          Person(customerA, "Banking Customer A", "A customer of the bank, with personal bank accounts.")
          Enterprise_Boundary(b1, "BankBoundary") {
            System(SystemAA, "Internet Banking System", "Allows customers to view information about their bank accounts.")
            SystemDb_Ext(SystemE, "Mainframe Banking System", "Stores all of the core banking information.")
          }
          System_Ext(SystemC, "E-mail system", "The internal Microsoft Exchange e-mail system.")
          Rel(customerA, SystemAA, "Uses")
          Rel(SystemAA, SystemE, "Uses", "XML/HTTPS")
          Rel_Back(customerA, SystemC, "Sends e-mails to")
        """),
        ("architecture", """
        architecture-beta
            group api(cloud)[API]
            service db(database)[Database] in api
            service disk1(disk)[Storage] in api
            service server(server)[Server] in api
            service gateway(internet)[Gateway]
            db:L -- R:server
            disk1:T -- B:server
            gateway:R --> L:server
        """),
    ]
    for (name, source) in samples {
        if case .unsupported = DiagramCache.shared.layout(for: source) { Issue.record("\(name) isn't drawn natively") }
        let view = MermaidBlockView(source: source).padding(16).frame(width: 640)
        let image = try #require(SnapshotTests.draw(view, dark: false, width: 640), "\(name) didn't draw")
        #expect(image.height > 150, "\(name) is only \(image.height) pixels tall")
    }
}
