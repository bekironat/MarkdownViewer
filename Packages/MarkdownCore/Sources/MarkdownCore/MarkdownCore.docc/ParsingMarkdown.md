# Parsing Markdown

Turn Markdown text into a document you can walk, search and navigate.

## Overview

Call ``MarkdownParser/parse(_:options:)`` with the whole text. The result's
``MarkdownDocument/blocks`` are the top-level blocks in source order; a block's index is its
identity, which is what ``MarkdownDocument/anchors`` and ``OutlineItem/blockIndex`` refer to.

```swift
let document = MarkdownParser.parse(text)

// Jump to a heading by its GitHub-style anchor.
if let index = document.anchors["installation"] {
    scroll(toBlock: index)
}
```

### Walking blocks

Switch over ``MarkdownBlock``. Container blocks hold more blocks, so a recursive function covers
the whole tree:

```swift
func headings(in blocks: [MarkdownBlock]) -> [String] {
    blocks.flatMap { block -> [String] in
        switch block {
        case .heading(_, let content, _): [content.plainText]
        case .blockQuote(let children, _): headings(in: children)
        case .admonition(let note): headings(in: note.blocks)
        default: []
        }
    }
}
```

Inline content is already parsed. Use the `plainText` property of an array of inlines for
the text a reader sees.

### What is supported

- CommonMark blocks and inlines.
- GitHub extensions: tables, task lists, strikethrough, autolinks, footnotes, alerts such as
  `> [!NOTE]`, and heading anchors that match GitHub's.
- YAML and TOML front matter, as ``MarkdownBlock/frontMatter(language:text:)``.
- HTML that READMEs use: aligned containers, `<details>`, `<picture>`, `<img>`, `<table>` and
  more become native blocks.
- Math (`$…$`, `$$…$$`), emoji shortcodes, definition lists, `{#id}` heading IDs, wiki links,
  `{width=…}` image sizes, `==highlight==`, `++inserted++`, `^superscript^`, abbreviations,
  MkDocs and Docusaurus admonitions, and MkDocs tabs.

### Options

``MarkdownParser/Options/smartPunctuation`` turns straight quotes into curly ones, `--` and
`---` into dashes, and `...` into an ellipsis. Code is left alone.

Every extension is on by default. The `no…` options turn groups of them off, and what they would
have matched is read as plain CommonMark, usually as text:

| Option | Turns off |
|---|---|
| ``MarkdownParser/Options/noRawHTML`` | HTML blocks and inline HTML, which show as text |
| ``MarkdownParser/Options/noImages`` | Images, which become links to the image |
| ``MarkdownParser/Options/noMath`` | `$…$` and `$$…$$` (a code block fenced as `math` is still math) |
| ``MarkdownParser/Options/noEmoji`` | `:shortcode:` emoji |
| ``MarkdownParser/Options/noWikiLinks`` | `[[Page]]` links |
| ``MarkdownParser/Options/noAutolinks`` | Bare URLs and email addresses (`<https://…>` still links) |
| ``MarkdownParser/Options/noGitHubExtensions`` | Tables, task lists, strikethrough, footnotes and alerts |
| ``MarkdownParser/Options/noExtendedSyntax`` | Front matter, definition lists, `{#id}` headings, admonitions, tabs, `==`/`++`/`^` marks, abbreviations and image sizes |

Two presets combine them:

- ``MarkdownParser/Options/strictCommonMark`` turns every extension off, so a document reads as the
  CommonMark spec says. HTML and images are still drawn.
- ``MarkdownParser/Options/untrusted`` is for text your app doesn't control, such as a reply from a
  server or a model: no raw HTML, no images downloaded without a tap, and no wiki links that
  would open local files.

```swift
let reply = MarkdownParser.parse(text, options: [.untrusted, .smartPunctuation])
```

``MarkdownStream`` and `StreamingMarkdownView` take the same options.
