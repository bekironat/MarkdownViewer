# Custom Renderers

Draw your own views for chosen code blocks, or for any block.

## Overview

Register a view for fenced code blocks of a language. The block's code is passed in, so a
`chart` fence can become a chart:

```swift
MarkdownDocumentView(document)
    .markdownCodeBlockRenderer(for: "chart", "plot") { block in
        ChartView(csv: block.code)
    }
```

To replace any kind of block, return a view from `markdownBlockRenderer(_:)`, or `nil` to keep
the built-in one. ``DefaultBlockView`` draws a block the built-in way, so you can wrap it:

```swift
.markdownBlockRenderer { block in
    guard case .table = block else { return nil }
    return AnyView(ScrollView(.horizontal) { DefaultBlockView(block: block) })
}
```

### Precedence

- Renderers reach blocks nested inside lists, quotes, footnotes, `<details>`, admonitions and tabs.
- A renderer set closer to the Markdown view wins over one set further out.
- Block renderers are tried before code-block renderers.
- A code-block renderer can replace the built-in `mermaid` and `math` drawing.

Links in your views go through SwiftUI's `openURL` environment as usual.
