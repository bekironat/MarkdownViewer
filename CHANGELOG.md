# Changelog

Changes to the MarkdownCore and MarkdownRendering libraries. Versions follow
[semantic versioning](https://semver.org); see *Versions* in the README.

## Unreleased

### MarkdownCore

- Syntax highlighting for GDScript (`gdscript`, `gd`), HLSL (`hlsl`, `fx`, `cginc`, `usf`, `ush`) and
  GLSL (`glsl`, `vert`, `frag`), including Godot's shading language (`gdshader`). HLSL and GLSL
  were highlighted as C++ before; they now have their own shader keywords and vector and matrix types.
- C++ highlights Unreal Engine macros (`UCLASS`, `UPROPERTY`, `UFUNCTION`, `USTRUCT`,
  `GENERATED_BODY`, `UE_LOG`, `TEXT` and more) as macros and `int32`-style integers as types;
  `unreal`, `ue` and `ue5` fences use C++.
- C# shows PascalCase method calls (`Update()`, `GetComponent<Rigidbody>()`) as functions rather
  than types; `new Vector3(…)` still shows the type.

### Project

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
