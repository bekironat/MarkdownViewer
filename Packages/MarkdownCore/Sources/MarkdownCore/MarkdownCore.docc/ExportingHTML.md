# Exporting HTML

Turn a document into HTML for a web page, an email or a file to share.

## Overview

``MarkdownDocument/html(options:)`` gives a fragment to place in a page of your own, and
``MarkdownDocument/htmlPage(title:language:stylesheet:head:options:)`` a complete page with a
stylesheet that follows light and dark appearance:

```swift
let document = MarkdownParser.parse(text)
let fragment = document.html()
try Data(document.htmlPage(language: "en").utf8).write(to: file)
```

Set ``HTMLOptions/baseURL`` to the document's web address so relative links and images still work
elsewhere, and ``HTMLOptions/idPrefix`` when several documents share a page.

### Safety

Whatever the Markdown was, the output has no scripts or event handlers. Text and attributes are
escaped, and links that could run a script, such as `javascript:`, become plain text. Of the
document's own inline HTML, only formatting tags such as `<kbd>` are written, without attributes.

Images still load from the addresses in the document. For text you don't control, turn them into
links when you parse:

```swift
let html = MarkdownParser.parse(reply, options: .untrusted).html()
```

### Math and diagrams

Math is written as LaTeX between `\(…\)` and `\[…\]`, and Mermaid diagrams as source in
`<pre class="mermaid">`. The page has no scripts of its own, so on its own it shows them as text.
To have them drawn, pass the scripts you want to use:

```swift
let page = document.htmlPage(head: """
    <link rel="stylesheet" href="/katex/katex.min.css">
    <script defer src="/katex/katex.min.js"></script>
    <script defer src="/katex/contrib/auto-render.min.js" onload="renderMathInElement(document.body)"></script>
    <script type="module">import mermaid from "/mermaid/mermaid.esm.min.mjs"; mermaid.initialize({})</script>
    """)
```

### Styling

Pass your own `stylesheet`, or add to ``HTMLOptions/defaultStylesheet``. Alerts use GitHub's class
names (`markdown-alert`, `markdown-alert-note`…), highlighted code uses `hl-` and the
``TokenKind`` (`hl-keyword`, `hl-string`…), and tabs are `<details>` that close each other.
