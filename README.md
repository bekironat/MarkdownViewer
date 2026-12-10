# Markdown Viewer (iOS / iPadOS)

A fully native Markdown reader. It uses SwiftUI and Swift only: no web views and no third-party dependencies.

## Features

- **Markdown**: CommonMark blocks and inlines plus GitHub extensions: tables (with alignment), task lists, strikethrough, autolinks, reference links, footnotes (`[^1]`, numbered in reading order, with links both ways), `> [!NOTE]` alerts, YAML/TOML front matter (shown as a collapsed Metadata row; its `title` is used when there's no H1), and inline HTML such as `<kbd>`, `<sub>`, `<sup>`, `<br>`, `<a id>`.
- **Math and emoji**: LaTeX math inline (`$…$`, `` $`…`$ ``) and as display blocks (`$$` or ```` ```math ````), shown as readable formula text with real superscripts and subscripts, Greek letters, fractions, roots and matrices. GitHub emoji shortcodes such as `:rocket:` become emoji.
- **Extensions**: definition lists (`Term` / `: definition`, and HTML `<dl>`), custom heading IDs (`## Title {#id}`), all 2,125 HTML named entities, `[[wiki links]]` to sibling Markdown files, `{width=…}` image sizes, and optional smart punctuation (curly quotes, dashes, ellipses).
- **HTML blocks**: the HTML that READMEs use is rendered natively: centered logos and badge rows (`<p align="center">`, `<div>`, `<img width>`), `<picture>` light/dark sources, collapsible `<details>`/`<summary>` around Markdown, `<h1>`–`<h6>` (in the outline), `<table>`, `<pre>`, lists and `<a>` links. shields.io badges load as PNG; other SVG images show their alt text.
- **Code**: syntax highlighting with Xcode-like light and dark themes. Supported languages are Swift, Rust, Kotlin, Java, C/C++/Obj-C/Metal, Python, JS/TS, Go, Bash, JSON, TOML, YAML, SQL, WAT, HTML/XML, CSS, Ruby, Dockerfile, diff, C#, PHP, Dart, Lua, Haskell, Scala, Elixir, R, PowerShell, Zig, Julia, Perl, Groovy, GraphQL and Protocol Buffers. Code blocks also have a copy button, optional line wrapping and line numbers.
- **Mermaid**, drawn natively with SwiftUI `Canvas` and Swift Charts:
  - flowchart / graph (all node shapes, edge styles and labels, subgraphs, TD/LR/BT/RL)
  - sequenceDiagram (actors, notes, loop/alt/opt/par blocks, autonumber)
  - stateDiagram-v2
  - pie
  - classDiagram and erDiagram (boxes with members or attributes, relationship labels and cardinalities)
  - mindmap and gitGraph (drawn as trees and branch lanes)
  - gantt (Swift Charts bars by section; done, active, critical and milestone tasks)
  - timeline and journey

  Tap a diagram for a full-screen, pinch-to-zoom view. Diagram types that aren't supported show their source instead.
- **Streaming**: `MarkdownStream` (MarkdownCore) parses text that arrives a piece at a time, such as a reply streaming from a server or a model. Only the unfinished end is parsed again, and finished blocks keep their identity, so views don't redraw them. After every chunk the result equals a full parse. `StreamingMarkdownView(text:)` (MarkdownRendering) wraps it for SwiftUI, and `MarkdownDocumentView` shows any parsed document. Debug builds have a *Streaming Demo* sample.
- **Themes**: `MarkdownTheme` sets fonts (body, heading and code designs), colors (text, headings, links, code, syntax kinds, tables, rules, quotes and callouts) and spacing. Apply it with `.markdownTheme(_:)`. `.default` is the reader's own look; `.serif` is a bookish alternative, offered in Settings › Appearance as the Serif font. Sizes follow Dynamic Type.
- **Custom renderers**: apps that embed MarkdownRendering can draw their own views for chosen code-block languages, such as `.markdownCodeBlockRenderer(for: "chart") { block in ChartView(csv: block.code) }`, or replace any block with `.markdownBlockRenderer { block in … }` (return nil to keep the built-in view; `DefaultBlockView` wraps it). Renderers reach blocks nested in lists, quotes and `<details>`. Links go through SwiftUI's `openURL` environment as usual.
- **Navigation**:
  - The table of contents opens as a side column on iPad and a sheet on iPhone. You can filter it and choose how many heading levels it shows.
  - Heading anchors match GitHub's, so links like `[x](#2-variables--constants)` work.
  - Links between files work: relative `.md` links open in the reader.
  - A floating **Back** button returns you to where you were before you followed a link.
  - Find in document highlights matches and lets you step to the next or previous one.
  - The app remembers your reading position in each file.
- **Web**:
  - **+** › *Open URL…* reads Markdown from any https address. GitHub and GitLab file pages, repositories and folders open as their raw Markdown or README.
  - Links between remote documents work the same way as local ones: relative links, repository-root links and `#anchors`. Relative images load from the same place.
  - Links to anything that isn't Markdown open in a built-in WebKit viewer: web pages, PDFs, images, audio and video, remote or local. Markdown links tapped inside that viewer return to the reader.
  - Documents read from the web are listed under *From the Web* and stay readable offline from the URL cache. Use *Reload* to fetch a fresh copy.
- **Files**:
  - Files you put in *Files › On My iPhone › Markdown Viewer* show up in the library.
  - **+** opens any file or folder in place, using security-scoped bookmarks and a Recents list.
  - The app registers as a viewer for `.md`, so "Open in…" from Files works.

## Layout

```
Packages/MarkdownCore/     Pure-Swift engine (no UIKit), unit-tested with `swift test`
  Markdown/                Block + inline parser, GitHub slugger, entities, remote URL rules
  Highlight/               Table-driven tokenizer + language specs
  Mermaid/                 Parsers + Sugiyama-style layered layout, sequence layout
Packages/MarkdownRendering/ SwiftUI renderers for iOS and macOS, shared with other apps: blocks,
                           inline text, code, tables, images, theme, Mermaid canvas + viewer
App/Sources/               SwiftUI app
  Library/                 Library, folders, recents, settings
  Reader/                  Reader screen, outline, find bar
  Web/                     WebKit viewer for HTML, PDF and media links
project.yml                XcodeGen spec (MarkdownViewer.xcodeproj is generated from it)
```

## Build

```bash
xcodegen generate          # regenerate the Xcode project after adding files
open MarkdownViewer.xcodeproj
```

Run the engine tests (they also parse your cheatsheets if they're at their usual paths):

```bash
cd Packages/MarkdownCore && swift test
```

Run the rendering tests (macOS):

```bash
cd Packages/MarkdownRendering && swift test
```

To run on a device, set your team under *Signing & Capabilities* (or set `DEVELOPMENT_TEAM` in `project.yml`).
