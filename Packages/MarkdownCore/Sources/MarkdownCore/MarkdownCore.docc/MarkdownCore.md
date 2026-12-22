# ``MarkdownCore``

Parse Markdown, Mermaid diagrams and LaTeX math into plain Swift values, with no UI dependencies.

## Overview

MarkdownCore turns Markdown source into a ``MarkdownDocument``: an array of ``MarkdownBlock``
values plus the outline and anchors a reader needs for navigation. It covers CommonMark and the
GitHub extensions, along with syntax from other tools (definition lists, admonitions, tabs,
abbreviations, wiki links and more).

```swift
import MarkdownCore

let document = MarkdownParser.parse(source, options: .smartPunctuation)
for item in document.outline {
    print(String(repeating: "  ", count: item.level - 1) + item.title)
}
```

Parsing never fails and is safe on untrusted input: nesting depth, link sizes and diagram sizes
are all bounded, and dangerous link schemes are never produced.

To draw documents in SwiftUI, use the MarkdownRendering library.

## Topics

### Essentials

- <doc:ParsingMarkdown>
- ``MarkdownParser``
- ``MarkdownDocument``
- ``OutlineItem``

### Streaming

- <doc:StreamingMarkdown>
- ``MarkdownStream``

### HTML

- <doc:ExportingHTML>
- ``HTMLOptions``

### Blocks

- ``MarkdownBlock``
- ``MarkdownList``
- ``MarkdownListItem``
- ``MarkdownTable``
- ``TableAlignment``
- ``Callout``
- ``Admonition``
- ``MarkdownTab``
- ``DefinitionItem``
- ``Footnote``
- ``BlockAlignment``

### Inline Content

- ``MarkdownInline``
- ``InlineMark``
- ``LaTeXText``

### Math

- ``MathParser``
- ``MathNode``
- ``MathAtomKind``
- ``MathAccent``
- ``MathStyleChange``
- ``MathArray``

### Anchors

- ``Slugger``

### Code Highlighting

- ``SyntaxHighlighter``
- ``HighlightSegment``
- ``TokenKind``

### Mermaid Diagrams

- ``MermaidParser``
- ``MermaidDiagram``
- ``FlowchartDiagram``
- ``SequenceDiagram``
- ``PieDiagram``
- ``GanttDiagram``
- ``TimelineDiagram``
- ``JourneyDiagram``
- ``QuadrantDiagram``
- ``QuadrantPoint``
- ``XYChartDiagram``
- ``XYSeries``
- ``XYSeriesKind``
- ``SankeyDiagram``
- ``SankeyLink``
- ``BlockDiagram``

### Diagram Layout

- ``FlowchartLayout``
- ``SequenceLayout``
- ``SankeyLayout``
- ``TextMeasurer``
- ``DiagramLabel``

### Documents on the Web

- ``RemoteMarkdown``
- ``LimitedDownload``
