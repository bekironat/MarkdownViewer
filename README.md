# Markdown Viewer (iOS / iPadOS)

A fully native Markdown reader. It uses SwiftUI and Swift only: no web views and no third-party dependencies.

## Features

- **Markdown**: CommonMark blocks and inlines plus GitHub extensions: tables (with alignment), task lists, strikethrough, autolinks, reference links, footnotes (`[^1]`, numbered in reading order, with links both ways), `> [!NOTE]` alerts, YAML/TOML front matter (shown as a collapsed Metadata row; its `title` is used when there's no H1), and inline HTML such as `<kbd>`, `<sub>`, `<sup>`, `<br>`, `<a id>`.
- **Math and emoji**: LaTeX math inline (`$…$`, `` $`…`$ ``) and as display blocks (`$$` or ```` ```math ````), Display math is typeset natively (stacked fractions, radicals, big operators with limits, stretchy delimiters, matrices, `cases` and aligned equations); inline math is readable formula text with real superscripts and subscripts. GitHub emoji shortcodes such as `:rocket:` become emoji.
- **Extensions**: definition lists (`Term` / `: definition`, and HTML `<dl>`), custom heading IDs (`## Title {#id}`), all 2,125 HTML named entities, `[[wiki links]]` to sibling Markdown files, `{width=…}` image sizes, `==highlight==`, `++inserted++` and `x^2^` superscript, abbreviations (`*[HTML]: HyperText Markup Language`, shown dotted; tap for the meaning), and optional smart punctuation (curly quotes, dashes, ellipses).
- **Admonitions and tabs**: MkDocs Material `!!! note "Title"` boxes with indented content (`???` collapsed, `???+` expanded), Docusaurus `:::tip[Title]` … `:::` boxes (nest with more colons), and MkDocs `=== "Tab"` tabbed sections (`===+` picks the tab shown first). Known types take the alert colors; others are neutral.
- **HTML blocks**: the HTML that READMEs use is rendered natively: centered logos and badge rows (`<p align="center">`, `<div>`, `<img width>`), `<picture>` light/dark sources, collapsible `<details>`/`<summary>` around Markdown, `<h1>`–`<h6>` (in the outline), `<table>`, `<pre>`, lists and `<a>` links. shields.io badges load as PNG. Other SVG images are drawn natively: shapes, paths, groups and transforms, `<use>`, gradients, clip paths, simple `<style>` rules and text (filters, masks and patterns are skipped; external files and entity declarations are never loaded).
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
  - quadrantChart, xychart-beta (bars and lines, horizontal too) and sankey-beta
  - block-beta (columns, spans, spaces, nested blocks and arrows), architecture-beta (groups, services, junctions and side-aware edges), C4 (Context, Container, Component, Dynamic and Deployment, with boundaries) and requirementDiagram

  Tap a diagram for a full-screen, pinch-to-zoom view. Diagram types that aren't supported show their source instead.
- **Streaming**: `MarkdownStream` (MarkdownCore) parses text that arrives a piece at a time, such as a reply streaming from a server or a model. Only the unfinished end is parsed again, and finished blocks keep their identity, so views don't redraw them. After every chunk the result equals a full parse. `StreamingMarkdownView(text:)` (MarkdownRendering) wraps it for SwiftUI, and `MarkdownDocumentView` shows any parsed document. Debug builds have a *Streaming Demo* sample.
- **Themes**: `MarkdownTheme` sets fonts (body, heading and code designs), colors (text, headings, links, code, syntax kinds, tables, rules, quotes and callouts) and spacing. Apply it with `.markdownTheme(_:)`. `.default` is the reader's own look; `.serif` is a bookish alternative, offered in Settings › Appearance as the Serif font. Sizes follow Dynamic Type.
- **Custom renderers**: apps that embed MarkdownRendering can draw their own views for chosen code-block languages, such as `.markdownCodeBlockRenderer(for: "chart") { block in ChartView(csv: block.code) }`, or replace any block with `.markdownBlockRenderer { block in … }` (return nil to keep the built-in view; `DefaultBlockView` wraps it). Renderers reach blocks nested in lists, quotes and `<details>`. Links go through SwiftUI's `openURL` environment as usual.
- **Selecting text**: *Select Text* in the reader's menu opens the whole document as one text, so a selection can run across headings, paragraphs, lists, code and tables. `SelectableMarkdownView` (MarkdownRendering) offers the same view to other apps.
- **HTML export**: `document.html()` (MarkdownCore) gives a safe HTML fragment and `document.htmlPage()` a complete page with a light and dark stylesheet. In the reader, *Share as HTML* sends the page as a file. Math and Mermaid diagrams are exported as their source, ready for KaTeX and Mermaid.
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
Package.swift              Exposes both libraries so other apps can depend on this repository
scripts/check-api.sh       Checks the public API for breaking changes against a release tag
.github/workflows/ci.yml   Tests, iOS build and API check on every push and pull request
```

## Using the Libraries in Another App

Add this repository with Swift Package Manager (*File › Add Package Dependencies…* in Xcode, or
in `Package.swift`) and choose the products you need:

```swift
.package(url: "https://github.com/bekironat/MarkdownViewer", from: "1.1.0"),

.product(name: "MarkdownCore", package: "MarkdownViewer"),       // parser only, no UI
.product(name: "MarkdownRendering", package: "MarkdownViewer"),  // SwiftUI views
```

```swift
import MarkdownCore
import MarkdownRendering

ScrollView {
    MarkdownDocumentView(MarkdownParser.parse(text))
        .padding()
}
.markdownTheme(.serif)
```

Every extension is on by default. `MarkdownParser.Options` can turn groups of them off
(`.noRawHTML`, `.noImages`, `.noMath`, `.noEmoji`, `.noWikiLinks`, `.noAutolinks`,
`.noGitHubExtensions`, `.noExtendedSyntax`), and has two presets: `.strictCommonMark` for plain
CommonMark, and `.untrusted` for text your app doesn't control, such as a model's reply (no raw
HTML, images become links, no wiki links):

```swift
StreamingMarkdownView(text: reply, options: .untrusted)
```

To get HTML instead of views:

```swift
let fragment = MarkdownParser.parse(text).html()
let page = MarkdownParser.parse(text).htmlPage(language: "en")
```

Both libraries support iOS 18 and macOS 15.

**Documentation.** The public API is documented in DocC, with guides for parsing, streaming, HTML
export, theming and custom renderers. Build it with *Product › Build Documentation* in Xcode, or:

```bash
xcodebuild docbuild -project MarkdownViewer.xcodeproj -scheme MarkdownRendering -destination 'generic/platform=iOS'
```

**Versions.** Releases are tagged with [semantic versions](https://semver.org) and listed in
[CHANGELOG.md](CHANGELOG.md). A patch release only fixes bugs; a minor release adds features
without breaking code that uses the libraries; anything else is a major release. New kinds of
blocks and inline content are added in minor releases, so `switch` statements over
`MarkdownBlock` and `MarkdownInline` should have a `default` case. Before tagging a minor or
patch release, check that the public API still builds against the previous release:

```bash
scripts/check-api.sh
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

They include the [CommonMark 0.31.2](https://spec.commonmark.org/0.31.2/) spec examples and the
[GFM](https://github.github.com/gfm/) extension examples (tables, task lists, strikethrough,
autolinks). Currently 581 of 652 CommonMark examples and all 23 GFM examples match, and 589 with
`.strictCommonMark`. The rest are
listed in `Tests/MarkdownCoreTests/Spec/*-known-failures.txt`: mostly raw HTML, which is drawn
natively instead of passed through, plus places where GitHub's autolinks and `[[wiki links]]`
deliberately read text that plain CommonMark leaves alone. The tests fail when a passing
example breaks, or when a listed one starts passing. After an intended change, rewrite the lists
and review the diff:

```bash
cd Packages/MarkdownCore && SPEC_RECORD=1 swift test --filter SpecTests
```

Run the rendering tests (macOS). They include snapshot tests that draw each kind of block and
compare it with the reference images in `Tests/MarkdownRenderingTests/__Snapshots__`:

```bash
cd Packages/MarkdownRendering && swift test
```

After an intended visual change, record new reference images and check them before committing.
The references depend on the Mac's fonts, so re-record them after a macOS update if they all
start to differ:

```bash
cd Packages/MarkdownRendering && SNAPSHOT_RECORD=1 swift test --filter SnapshotTests
```

`swift test` in the repository root runs both packages' tests.

GitHub Actions (`.github/workflows/ci.yml`) runs the tests except the snapshots, builds the app
for the iOS Simulator and runs `scripts/check-api.sh` on every push to `main` and every pull request.

To run on a device, set your team under *Signing & Capabilities* (or set `DEVELOPMENT_TEAM` in `project.yml`).


## License

Copyright (C) 2026 bekironat

MarkdownViewer is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 3 (GPL-3.0). If you distribute a modified version, you must release its source code under the same license. See [LICENSE](LICENSE) for the full text. Third-party components are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
