# ``MarkdownRendering``

Native SwiftUI views for Markdown documents, with themes and custom renderers.

## Overview

MarkdownRendering draws the documents MarkdownCore parses: text, code with syntax highlighting,
tables, images, Mermaid diagrams, math, callouts, admonitions and tabs, all without a web view.

```swift
import MarkdownCore
import MarkdownRendering

struct ReaderView: View {
    let text: String

    var body: some View {
        ScrollView {
            MarkdownDocumentView(MarkdownParser.parse(text))
                .padding()
        }
        .markdownTheme(.serif)
    }
}
```

For text that is still arriving, use ``StreamingMarkdownView`` instead.

## Topics

### Showing Documents

- ``MarkdownDocumentView``
- ``StreamingMarkdownView``
- ``BlockView``
- ``SelectableMarkdownView``

### Appearance

- <doc:Theming>
- ``MarkdownTheme``
- ``CodeTheme``

### Custom Views

- <doc:CustomRenderers>
- ``MarkdownRenderers``
- ``MarkdownCodeBlock``
- ``DefaultBlockView``

### Links and Context

- ``RenderContext``
- ``InternalLink``

### Utilities

- ``Clipboard``
- ``PlatformColor``
- ``PlatformImage``
