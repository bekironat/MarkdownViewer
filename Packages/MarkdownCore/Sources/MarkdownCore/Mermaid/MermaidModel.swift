import CoreGraphics
import Foundation

public enum MermaidDiagram: Sendable {
    case flowchart(FlowchartDiagram)
    case sequence(SequenceDiagram)
    case pie(PieDiagram)
    case unsupported(kind: String)
}

// MARK: Flowchart

public enum FlowDirection: String, Sendable {
    case topToBottom, bottomToTop, leftToRight, rightToLeft
}

public enum NodeShape: Sendable {
    case rectangle, rounded, stadium, subroutine, cylinder, circle, doubleCircle, diamond, hexagon
    case parallelogram, parallelogramAlt, trapezoid, trapezoidAlt, asymmetric
    case startState, endState, forkBar
}

public struct FlowNode: Sendable, Equatable {
    public var id: String
    public var label: String
    public var shape: NodeShape
}

public enum EdgeStroke: Sendable { case solid, dotted, thick, invisible }
public enum ArrowHead: Sendable { case none, arrow, cross, circle }

public struct FlowEdge: Sendable, Equatable {
    public var from: String
    public var to: String
    public var label: String?
    public var stroke: EdgeStroke
    public var startHead: ArrowHead
    public var endHead: ArrowHead
}

public struct FlowSubgraph: Sendable, Equatable {
    public var id: String
    public var title: String
    public var nodeIDs: [String]
    public var parent: String?
}

public struct FlowchartDiagram: Sendable {
    public var direction: FlowDirection
    public var nodes: [FlowNode]
    public var edges: [FlowEdge]
    public var subgraphs: [FlowSubgraph]
}

// MARK: Sequence

public struct SequenceParticipant: Sendable, Equatable {
    public var id: String
    public var label: String
    public var isActor: Bool
}

public enum SequenceLineStyle: Sendable { case solid, dashed }
public enum SequenceArrow: Sendable { case filled, open, cross, async }

public enum NotePlacement: Sendable { case leftOf, rightOf, over }

public enum SequenceEvent: Sendable, Equatable {
    case message(from: String, to: String, text: String, line: SequenceLineStyle, arrow: SequenceArrow)
    case note(placement: NotePlacement, participants: [String], text: String)
    case blockStart(kind: String, label: String)
    case blockDivider(kind: String, label: String)
    case blockEnd
}

public struct SequenceDiagram: Sendable {
    public var participants: [SequenceParticipant]
    public var events: [SequenceEvent]
    public var autonumber: Bool
}

// MARK: Pie

public struct PieSlice: Sendable, Equatable {
    public var label: String
    public var value: Double
}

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
