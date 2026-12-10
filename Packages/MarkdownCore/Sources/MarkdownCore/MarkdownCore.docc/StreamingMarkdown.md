# Streaming Markdown

Show Markdown while it is still arriving, without parsing everything again for every piece.

## Overview

``MarkdownStream`` keeps a document up to date as text is appended, for example a reply
streaming from a server or a model. After every change its ``MarkdownStream/document`` equals a
full parse of the text so far, but only the unfinished end is parsed again.

```swift
var stream = MarkdownStream(options: .smartPunctuation)
for try await chunk in reply {
    stream.append(chunk)
    render(stream.document)
}
```

### Committed blocks

Appending text can only change the last two top-level blocks. Blocks before them are
*committed*: ``MarkdownStream/committedBlockCount`` says how many, and they keep their index and
value while text is only appended. Views that compare blocks by value, such as
MarkdownRendering's `MarkdownDocumentView`, skip redrawing them.

Commits are held back while the result could still change: while an HTML container such as
`<details>` is open, or while the start of the text could still become front matter. A link
reference, footnote or abbreviation defined after the text that uses it updates the committed
blocks without parsing their source again.

### Editing

``MarkdownStream/update(to:)`` takes the full new text. When the change is after the committed
part, the commits are kept; any other change parses everything again.
