import CoreGraphics
import Foundation

/// A parsed Mermaid diagram from MermaidParser/parse(_:). Class, ER, state, mind map and
/// git graph diagrams are parsed by MarkdownRendering's views; here they are unsupported(kind:).
public enum MermaidDiagram: Sendable {
    case flowchart(FlowchartDiagram)
    case sequence(SequenceDiagram)
    case pie(PieDiagram)
    case gantt(GanttDiagram)
    case timeline(TimelineDiagram)
    case journey(JourneyDiagram)
    case quadrant(QuadrantDiagram)
    case xyChart(XYChartDiagram)
    case sankey(SankeyDiagram)
    /// A `block-beta` grid; lay it out with FlowchartLayout/make(_:measurer:).
    case block(BlockDiagram)
    /// A diagram type this model doesn't describe. `kind` is its first word, such as `classDiagram`.
    case unsupported(kind: String)
}

// MARK: Gantt

/// A bar in a Gantt chart.
public struct GanttTask: Sendable, Equatable {
    public var name: String
    public var start: Date
    public var end: Date
    public var isDone = false
    public var isActive = false
    public var isCritical = false
    public var isMilestone = false
}

/// A named group of Gantt tasks.
public struct GanttSection: Sendable, Equatable {
    public var name: String
    public var tasks: [GanttTask]
}

/// A `gantt` chart.
public struct GanttDiagram: Sendable, Equatable {
    public var title: String?
    public var sections: [GanttSection]
    /// Whether task times have a time of day, so the axis should show hours.
    public var showsTime: Bool
}

// MARK: Timeline

/// A point on a timeline and the events at it.
public struct TimelinePeriod: Sendable, Equatable {
    public var label: String
    public var events: [String]
}

/// A group of timeline periods.
public struct TimelineSection: Sendable, Equatable {
    public var name: String?
    public var periods: [TimelinePeriod]
}

/// A `timeline` diagram.
public struct TimelineDiagram: Sendable, Equatable {
    public var title: String?
    public var sections: [TimelineSection]
}

// MARK: User journey

/// A step in a user journey, scored 1–5.
public struct JourneyTask: Sendable, Equatable {
    public var name: String
    /// 1 (bad) to 5 (good).
    public var score: Int
    public var actors: [String]
}

/// A stage of a user journey.
public struct JourneySection: Sendable, Equatable {
    public var name: String
    public var tasks: [JourneyTask]
}

/// A `journey` diagram.
public struct JourneyDiagram: Sendable, Equatable {
    public var title: String?
    public var sections: [JourneySection]
}

// MARK: Flowchart

/// Which way a flowchart's ranks run: `TD`, `BT`, `LR` or `RL`.
public enum FlowDirection: String, Sendable {
    case topToBottom, bottomToTop, leftToRight, rightToLeft
}

/// A flowchart node's outline, from its brackets: `[ ]`, `( )`, `{ }` and so on.
public enum NodeShape: Sendable {
    case rectangle, rounded, stadium, subroutine, cylinder, circle, doubleCircle, diamond, hexagon
    case parallelogram, parallelogramAlt, trapezoid, trapezoidAlt, asymmetric
    case startState, endState, forkBar
}

/// A flowchart node.
public struct FlowNode: Sendable, Equatable {
    public var id: String
    public var label: String
    public var shape: NodeShape
}

/// How an edge's line is drawn: `--`, `-.-`, `==` or `~~~`.
public enum EdgeStroke: Sendable { case solid, dotted, thick, invisible }
/// The mark at one end of an edge.
public enum ArrowHead: Sendable { case none, arrow, cross, circle }

/// A flowchart edge between two node IDs.
public struct FlowEdge: Sendable, Equatable {
    public var from: String
    public var to: String
    public var label: String?
    public var stroke: EdgeStroke
    public var startHead: ArrowHead
    public var endHead: ArrowHead
}

/// A `subgraph` box around some nodes.
public struct FlowSubgraph: Sendable, Equatable {
    public var id: String
    public var title: String
    public var nodeIDs: [String]
    public var parent: String?
}

/// A `flowchart` or `graph`.
public struct FlowchartDiagram: Sendable {
    public var direction: FlowDirection
    public var nodes: [FlowNode]
    public var edges: [FlowEdge]
    public var subgraphs: [FlowSubgraph]
}

// MARK: Sequence

/// A `participant` or `actor` in a sequence diagram.
public struct SequenceParticipant: Sendable, Equatable {
    public var id: String
    public var label: String
    public var isActor: Bool
}

/// Solid (`->`) or dashed (`-->`) message lines.
public enum SequenceLineStyle: Sendable { case solid, dashed }
/// A message's arrow head.
public enum SequenceArrow: Sendable { case filled, open, cross, async }

/// Where a note sits relative to its participants.
public enum NotePlacement: Sendable { case leftOf, rightOf, over }

/// One line of a sequence diagram, in order.
public enum SequenceEvent: Sendable, Equatable {
    case message(from: String, to: String, text: String, line: SequenceLineStyle, arrow: SequenceArrow)
    case note(placement: NotePlacement, participants: [String], text: String)
    case blockStart(kind: String, label: String)
    case blockDivider(kind: String, label: String)
    case blockEnd
}

/// A `sequenceDiagram`.
public struct SequenceDiagram: Sendable {
    public var participants: [SequenceParticipant]
    public var events: [SequenceEvent]
    public var autonumber: Bool
}

// MARK: Pie

/// A slice of a pie chart.
public struct PieSlice: Sendable, Equatable {
    public var label: String
    public var value: Double
}

/// A `pie` chart.
public struct PieDiagram: Sendable {
    public var title: String?
    public var showData: Bool
    public var slices: [PieSlice]
}

extension NodeShape: Equatable {}
extension EdgeStroke: Equatable {}
extension ArrowHead: Equatable {}
extension SequenceLineStyle: Equatable {}
extension SequenceArrow: Equatable {}
extension NotePlacement: Equatable {}
