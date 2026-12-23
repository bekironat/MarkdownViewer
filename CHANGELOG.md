# Changelog

Changes to the MarkdownCore and MarkdownRendering libraries. Versions follow
[semantic versioning](https://semver.org); see *Versions* in the README.

## 1.2.2 – 2026-12-23

### MarkdownCore

- Java highlighting colours the newer keywords `permits`, `when`, `non-sealed` and `value`, and those of
  modules (`module`, `requires`, `exports` …). They stay plain where they are ordinary names, as in
  Mockito's `when(…)`.

## 1.2.1 – 2026-12-23

### MarkdownCore

- Parsing is 4 to 9 times as fast for prose, READMEs and lists of link definitions. 1.1.0 had made it
  slower: trimming the spaces that end a paragraph took most of the time.
- `MarkdownStream` reuses the inline content of a list or table that is still growing.
- Fixed: a formula of a few thousand nested commands (`\hat\hat…`, `\sqrt[\sqrt[…`) or primes could
  exhaust the stack and crash the app.
- Fixed: input that took time proportional to its length squared, such as unclosed link destinations
  (`[a](b[a](b…`), long runs of `)` after a URL, and many emphasized words in one paragraph.
- A link destination may nest at most 32 parentheses, as in cmark.
- Mermaid diagrams over 50,000 bytes, 1,000 nodes, 2,000 edges or 200 subgraphs come back as
  `.unsupported`, so the source is shown instead of a layout that freezes the app.

### MarkdownRendering

- `StreamingMarkdownView` parsed the whole text again on every update; now only its unfinished end.
- Fixed: an SVG whose clip path refers to itself crashed the app. Drawing an SVG now stops after 4
  seconds, so an image made to be slow can't keep a processor core busy.

## 1.2.0 – 2026-12-22

### MarkdownCore

- HTML export: `MarkdownDocument.html(options:)` gives a fragment and `htmlPage(…)` a complete page
  with a light and dark stylesheet. The output is safe for any Markdown: everything is escaped,
  links that could run a script become text, and only bare formatting tags are kept from the
  document's HTML. `HTMLOptions` sets the address relative links resolve from, code highlighting
  and a prefix for `id`s. Math and Mermaid are written as source, in the form KaTeX, MathJax and
  Mermaid look for.
- `RemoteMarkdown.resolve` no longer escapes a relative link twice, so `my%20file.md` and images
  with `%20` in their name load in documents from the web.

### Project

- The spec examples now check the public HTML export instead of a writer of the tests' own.

## 1.1.0 – 2026-12-21

### MarkdownCore

- Parser options that turn extensions off: `.noRawHTML`, `.noImages` (images become links),
  `.noMath`, `.noEmoji`, `.noWikiLinks`, `.noAutolinks`, `.noGitHubExtensions` and
  `.noExtendedSyntax`, with the presets `.strictCommonMark` and `.untrusted`. The default is
  unchanged. `MarkdownStream` and `StreamingMarkdownView` take them too.
- Syntax highlighting for GDScript (`gdscript`, `gd`), HLSL (`hlsl`, `fx`, `cginc`, `usf`, `ush`) and
  GLSL (`glsl`, `vert`, `frag`), including Godot's shading language (`gdshader`). HLSL and GLSL
  were highlighted as C++ before; they now have their own shader keywords and vector and matrix types.
- C++ highlights Unreal Engine macros (`UCLASS`, `UPROPERTY`, `UFUNCTION`, `USTRUCT`,
  `GENERATED_BODY`, `UE_LOG`, `TEXT` and more) as macros and `int32`-style integers as types;
  `unreal`, `ue` and `ue5` fences use C++.
- C# shows PascalCase method calls (`Update()`, `GetComponent<Rigidbody>()`) as functions rather
  than types; `new Vector3(…)` still shows the type.
- Closer to the CommonMark and GFM specs (581 of 652 CommonMark examples and all 23 GFM
  extension examples match, up from 546 and 18):
  - Lists with an empty item (`- a`, `-`, `- b`) stay tight, and an item can start on the line
    after its marker. Blank lines inside a nested list no longer make the outer list loose.
  - Link reference definitions can spread over several lines, and their labels, destinations
    and titles take backslash escapes and entities. Labels match with full Unicode case folding.
  - Backslash escapes work in inline link titles, and a non-breaking space no longer ends a link
    destination.
  - Tabs after `#`, `>` and list markers count as spaces.
  - Spaces at the end of a paragraph are dropped instead of shown.
  - Lazy continuation lines in quotes and lists stay paragraph text (`===` no longer makes a
    heading there, and a quote doesn't swallow lines after its code).
  - A code fence that is never closed no longer ends with an extra empty line.
  - Code fence info strings take escapes and entities.
  - GFM email autolinks (`user@example.com`), `ftp://` autolinks, and bare URLs no longer take
    a trailing `&entity;`.

### Project

- The CommonMark spec examples also run with `.strictCommonMark` (589 of 652 match; the rest are
  raw HTML and one link edge case).
- The CommonMark 0.31.2 spec examples and the GFM extension examples run as tests, with the
  examples that don't match yet listed so regressions are caught.
- Continuous integration on GitHub Actions: tests, an iOS Simulator build and the API check.

## 1.0.0 – 2026-12-10

The first tagged release. Everything below is new.

### MarkdownCore

- CommonMark parser with GitHub extensions: tables, task lists, strikethrough, autolinks,
  footnotes, alerts and GitHub-compatible heading anchors.
- YAML and TOML front matter, HTML blocks drawn natively, math, emoji shortcodes, definition
  lists, `{#id}` headings, wiki links and image sizes.
- `==highlight==`, `++inserted++`, `^superscript^`, abbreviations, MkDocs and Docusaurus
  admonitions, and MkDocs tabs.
- `MarkdownStream` for incremental parsing of text that arrives in pieces.
- `MathParser` and `MathNode`: LaTeX math as a tree for typesetting.
- Syntax highlighting for 35 languages, and Mermaid parsing and layout.
- Quadrant, XY and sankey charts, block diagrams (with their own grid layout), and
  architecture, C4 and requirement diagrams.

### MarkdownRendering

- `MarkdownDocumentView` and `StreamingMarkdownView`.
- `MarkdownTheme` for fonts, colors and spacing, with `.default` and `.serif` presets.
- Custom renderers for code-block languages or any block, and `DefaultBlockView`.
- Native views for code, tables, images, Mermaid diagrams, math, callouts, admonitions and tabs.
- Typeset display math, drawn with a TeX-style layout.
- SVG images drawn natively, within size and nesting limits.
- Quadrant, XY and sankey chart views; block, architecture, C4 and requirement diagrams.
- `SelectableMarkdownView`: the whole document as one selectable text.
