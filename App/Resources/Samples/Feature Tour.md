---
title: Feature Tour
description: Everything Markdown Viewer renders, in one document.
tags: [markdown, mermaid, syntax-highlighting]
---
# Feature Tour

A quick tour of everything **Markdown Viewer** renders natively — no web views.[^native] The *Metadata* row above is this file's YAML front matter; tap it to see the fields. Tap the list icon (top right) for the table of contents, the magnifier to search, or any link below to jump.

- [Text formatting](#text-formatting)
- [Code with syntax highlighting](#code-with-syntax-highlighting)
- [Tables](#tables)
- [Mermaid diagrams](#mermaid-diagrams)
  - [Flowchart](#flowchart)
  - [Sequence diagram](#sequence-diagram)
  - [State diagram](#state-diagram)
  - [Pie chart](#pie-chart)
  - [Class and ER diagrams](#class-and-er-diagrams)
  - [Gantt chart](#gantt-chart)
  - [Mind map, timeline, journey and git graph](#mind-map-timeline-journey-and-git-graph)
  - [Charts: quadrant, XY and sankey](#charts-quadrant-xy-and-sankey)
  - [Block, architecture, C4 and requirement diagrams](#block-architecture-c4-and-requirement-diagrams)
- [Lists, quotes and callouts](#lists-quotes-and-callouts)
- [Links to the web](#links-to-the-web)
- [HTML in Markdown](#html-in-markdown)
- [Math and emoji](#math-and-emoji)
- [Definitions and entities](#definitions)
- [Wiki links, image sizes and more](#wiki-links-image-sizes-and-more)
- [Admonitions, tabs and marks](#admonitions-tabs-and-marks)
- [Footnotes](#footnotes)

---

## Text Formatting

Regular text with **bold**, *italic*, ***both***, ~~strikethrough~~, `inline code`, <kbd>⌘</kbd> + <kbd>F</kbd>, H<sub>2</sub>O and E = mc<sup>2</sup>.
Links work too: [Swift.org](https://swift.org), an autolink https://www.rust-lang.org, and an [internal link back to the top](#feature-tour).

Hard line breaks end with two spaces  
like this one.

Footnotes are numbered in the order you meet them.[^order] Tap a number to jump to its note, and the ↩︎ arrow beside the note to come back.[^back]

## Code With Syntax Highlighting

```swift
@MainActor
final class Counter: ObservableObject {
    @Published private(set) var value = 0   // observable state

    func increment(by step: Int = 1) async throws {
        guard step > 0 else { throw CounterError.invalidStep(step) }
        value += step
        print("Value is now \(value)")
    }
}
```

```rust
use std::collections::HashMap;

#[derive(Debug, Clone)]
struct Config<'a> { name: &'a str, retries: u32 }

fn word_count(text: &str) -> HashMap<&str, usize> {
    let mut counts = HashMap::new();
    for word in text.split_whitespace() {
        *counts.entry(word).or_insert(0) += 1;
    }
    println!("{} unique words", counts.len());
    counts
}
```

```kotlin
data class User(val id: Long, val name: String?)

suspend fun load(id: Long): User = withContext(Dispatchers.IO) {
    api.fetch(id) ?: error("missing user $id")
}
```

```bash
$ cargo build --release && ./target/release/app --port 8080 # run it
export RUST_LOG="debug"
```

```json
{ "name": "markdown-viewer", "version": 1.0, "native": true, "tags": ["ios", "swiftui"] }
```

## Tables

| Feature | Rust | Swift | Kotlin |
|:---|:---:|:---:|---:|
| Memory | Ownership | ARC | GC |
| Null safety | `Option<T>` | `T?` | `T?` |
| Errors | `Result<T, E>` | `throws` | Exceptions |
| Async | `async`/`.await` | `async`/`await` | `suspend` |

## Mermaid Diagrams

### Flowchart

```mermaid
flowchart TD
    A[Open a Markdown file] --> B{Has headings?}
    B -->|Yes| C[Build outline]
    B -->|No| D[Plain reading view]
    C --> E[(Remember position)]
    D --> E
    E --> F([Enjoy reading])
    F -.->|tap a link| B
```

```mermaid
graph LR
    subgraph Parsing
      P1[Block parser] --> P2[Inline parser]
    end
    subgraph Rendering
      R1[SwiftUI views] --> R2[Syntax highlighter]
      R1 --> R3((Mermaid))
    end
    P2 ==> R1
```

### Sequence Diagram

```mermaid
sequenceDiagram
    autonumber
    actor U as Reader
    participant A as App
    participant F as Files
    U->>A: Tap "Open"
    A->>F: Request document
    F-->>A: Security-scoped URL
    loop Every block
        A->>A: Parse & render
    end
    alt Has Mermaid
        A-->>U: Native diagram
    else Plain text
        A-->>U: Formatted text
    end
    Note over U,A: Everything stays on device
```

### State Diagram

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Loading : open
    Loading --> Reading : parsed
    Loading --> Failed : error
    Reading --> Searching : find
    Searching --> Reading : done
    Reading --> [*]
```

### Pie Chart

```mermaid
pie title Code blocks in the sample cheatsheets
    "Swift" : 439
    "Rust" : 141
    "Bash" : 19
    "Other" : 64
```

### Class and ER Diagrams

```mermaid
classDiagram
    direction LR
    class Document {
        <<protocol>>
        +String title
        +render() View
    }
    class MarkdownFile {
        +URL url
        +reload()
    }
    Document <|.. MarkdownFile
    MarkdownFile "1" *-- "many" Block : contains
```

```mermaid
erDiagram
    LIBRARY ||--o{ DOCUMENT : lists
    DOCUMENT ||--|{ HEADING : has
    DOCUMENT {
        string url PK
        date opened
    }
```

### Gantt Chart

```mermaid
gantt
    title Release plan
    dateFormat YYYY-MM-DD
    section Build
    Parser        :done, p, 2026-01-05, 10d
    Renderer      :active, r, after p, 2w
    section Ship
    Beta          :crit, b, after r, 7d
    Launch        :milestone, after b, 0d
```

### Mind Map, Timeline, Journey and Git Graph

```mermaid
mindmap
  root((Markdown Viewer))
    Reading
      Outline
      Search
    Rendering
      Code
      Diagrams
      Math
```

```mermaid
timeline
    title Markdown
    2004 : Markdown by John Gruber
    2014 : CommonMark
    2017 : GitHub Flavored Markdown spec
```

```mermaid
journey
    title Opening a README
    section Find it
      Paste the URL: 4: Reader
      Wait for download: 3: Reader
    section Read it
      Jump with the outline: 5: Reader
```

```mermaid
gitGraph
    commit id: "init"
    branch feature
    commit id: "math"
    commit id: "emoji"
    checkout main
    commit id: "fix"
    merge feature tag: "v1.1"
```

### Charts: Quadrant, XY and Sankey

```mermaid
quadrantChart
    title Reach and engagement
    x-axis Low Reach --> High Reach
    y-axis Low Engagement --> High Engagement
    quadrant-1 Expand
    quadrant-2 Promote
    quadrant-3 Re-evaluate
    quadrant-4 Improve
    Campaign A: [0.3, 0.6]
    Campaign B: [0.45, 0.23]
    Campaign C: [0.57, 0.69]
    Campaign D: [0.78, 0.34]
```

```mermaid
xychart-beta
    title "Monthly downloads"
    x-axis [jan, feb, mar, apr, may, jun]
    y-axis "Downloads" 0 --> 1200
    bar [320, 410, 560, 720, 900, 1100]
    line [320, 410, 560, 720, 900, 1100]
```

```mermaid
sankey-beta
Visitors,Readers,700
Visitors,Bounced,300
Readers,Subscribers,180
Readers,Left,520
Subscribers,Paid,60
Subscribers,Free,120
```

### Block, Architecture, C4 and Requirement Diagrams

```mermaid
block-beta
  columns 3
  app["App"] api("API") db[("Database")]
  cache(("Cache")):3
  app --> api
  api -- "SQL" --> db
```

```mermaid
architecture-beta
    group cloud(cloud)[Cloud]
    service web(internet)[Web] in cloud
    service server(server)[Server] in cloud
    service db(database)[Database] in cloud
    web:R --> L:server
    server:R -- L:db
```

```mermaid
C4Context
  Person(reader, "Reader", "Opens Markdown files")
  System_Boundary(app, "Markdown Viewer") {
    System(viewer, "Reader", "Renders documents natively")
    SystemDb(library, "Library", "Recent files and positions")
  }
  Rel(reader, viewer, "Reads with")
  Rel(viewer, library, "Remembers in")
```

```mermaid
requirementDiagram
    requirement offline {
    id: 1
    text: Render without a network connection
    risk: low
    verifymethod: test
    }
    element renderer {
    type: module
    }
    renderer - satisfies -> offline
```

## Lists, Quotes and Callouts

1. Ordered lists
2. With nested items
   - Bullet inside
   - [x] A finished task
   - [ ] An open task
3. And they keep counting

> A plain block quote, for when someone else said it better.

> [!NOTE]
> Callouts use GitHub's `> [!NOTE]` syntax.

> [!TIP]
> Open a whole folder with **+** to follow links between files.

> [!WARNING]
> Unsupported Mermaid diagram types fall back to showing their source.

```mermaid
quadrantChart
    title Not drawn natively yet
    x-axis Low --> High
    Idea A: [0.3, 0.6]
```

## Links to the Web

Markdown on the web opens right here in the reader, and its own links keep working:

- [The Swift README on GitHub](https://github.com/swiftlang/swift/blob/main/README.md): a GitHub file page
- [Swift Evolution](https://github.com/swiftlang/swift-evolution): a repository opens its README

Everything else opens in the built-in web viewer:

- [swift.org](https://www.swift.org): a web page
- [A sample PDF](https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf)
- [A short video](https://developer.mozilla.org/shared-assets/videos/flower.mp4)

> [!TIP]
> To open any Markdown URL, tap **+** › **Open URL…** in the library. Documents you've read from the web are listed under *From the Web* and stay readable offline.

## HTML in Markdown

GitHub READMEs lean on HTML. Centered logos, badge rows, collapsible sections and HTML tables all render natively:

<p align="center">
  <img src="https://github.com/swiftlang.png?size=160" width="80" alt="Swift logo">
</p>

<p align="center">
  <a href="https://www.swift.org"><img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6"></a>
  <a href="https://developer.apple.com/ios/"><img src="https://img.shields.io/badge/iOS-18%2B-blue" alt="iOS 18+"></a>
  <a href="#footnotes"><img src="https://img.shields.io/badge/footnotes-supported-brightgreen" alt="Footnotes supported"></a>
</p>

<details>
<summary>Click to expand a <b>collapsible section</b></summary>

Markdown inside `<details>` still works:

- **Lists**, `code` and [links](#feature-tour)
- Even another code block:

```swift
print("Hello from inside <details>")
```

</details>

<table>
  <tr><th>HTML</th><th>Renders as</th></tr>
  <tr><td><code>&lt;details&gt;</code></td><td>A collapsible section</td></tr>
  <tr><td><code>&lt;p align="center"&gt;</code></td><td>Centered content</td></tr>
  <tr><td><code>&lt;picture&gt;</code></td><td>The image for the current light or dark appearance</td></tr>
</table>

## Math and Emoji

Inline math goes between dollar signs: the roots of $ax^2 + bx + c = 0$ are $x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$, and $`e^{i\pi} + 1 = 0`$ works too. A price like $5 is left alone.

Display math goes between `$$` lines or in a `math` code block:

$$
\sum_{n=1}^{\infty} \frac{1}{n^2} = \frac{\pi^2}{6}
$$

```math
\begin{pmatrix} \cos\theta & -\sin\theta \\ \sin\theta & \cos\theta \end{pmatrix}
```

Display formulas are typeset: fractions stack, roots and brackets grow, and big operators take their limits above and below.

$$
\begin{aligned}
f(x) &= \int_{-\infty}^{\infty} \hat{f}(\xi)\, e^{2\pi i \xi x} \, d\xi \\
|x| &= \begin{cases} x & x \ge 0 \\ -x & x < 0 \end{cases}
\end{aligned}
$$

GitHub emoji shortcodes become emoji :sparkles: :rocket: :+1:. Long-press a formula to copy its LaTeX. To copy text that spans several blocks, choose Select Text from the AA menu.

## Definitions and Entities {#definitions}

A heading can set its own link target with `{#id}`, like this one. Definition lists put each term on its own line and each definition after a colon:

Term
: Its definition, which can run on and hold *inline* markup.
: A second definition of the same term.

Markdown Viewer
: Reads Markdown natively.

    An indented paragraph continues the definition.

All HTML named entities decode: &hearts; &frac34; &check; &rArr; &Sigma; &CounterClockwiseContourIntegral;

## Wiki Links, Image Sizes and More

- Wiki links: [[#Tables]] jumps within this file, and `[[Other Page]]` opens *Other Page.md* next to it. `[[Page|label]]` sets the text.
- Image sizes: `{width=…}` and `{height=…}` after an image set its size. This one is 40 points wide:

  ![Swift](https://github.com/swiftlang.png?size=80){width=40}

- SVG images are drawn natively, gradients and text included:

  ![Native SVG badge](data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxODAiIGhlaWdodD0iNjAiIHZpZXdCb3g9IjAgMCAxODAgNjAiPjxkZWZzPjxsaW5lYXJHcmFkaWVudCBpZD0iZyIgeDI9IjEiIHkyPSIxIj48c3RvcCBvZmZzZXQ9IjAiIHN0b3AtY29sb3I9IiNmMDUxMzgiLz48c3RvcCBvZmZzZXQ9IjEiIHN0b3AtY29sb3I9IiNmOGExM2YiLz48L2xpbmVhckdyYWRpZW50PjwvZGVmcz48cmVjdCB3aWR0aD0iMTgwIiBoZWlnaHQ9IjYwIiByeD0iMTIiIGZpbGw9InVybCgjZykiLz48Y2lyY2xlIGN4PSIzMCIgY3k9IjMwIiByPSIxNCIgZmlsbD0ibm9uZSIgc3Ryb2tlPSIjZmZmIiBzdHJva2Utd2lkdGg9IjQiLz48cGF0aCBkPSJNMjQgMzAgbDUgNSBsOSAtMTAiIGZpbGw9Im5vbmUiIHN0cm9rZT0iI2ZmZiIgc3Ryb2tlLXdpZHRoPSI0IiBzdHJva2UtbGluZWNhcD0icm91bmQiIHN0cm9rZS1saW5lam9pbj0icm91bmQiLz48dGV4dCB4PSIxMDgiIHk9IjM3IiBmb250LWZhbWlseT0ic2Fucy1zZXJpZiIgZm9udC1zaXplPSIxOCIgZm9udC13ZWlnaHQ9ImJvbGQiIGZpbGw9IiNmZmYiIHRleHQtYW5jaG9yPSJtaWRkbGUiPk5hdGl2ZSBTVkc8L3RleHQ+PC9zdmc+)

- Smart punctuation (Settings ▸ Text) turns "straight quotes", -- and ... into curly quotes, dashes and ellipses.
- Code in C#, PHP, Dart, Lua, Haskell, Scala, Elixir, R, PowerShell, Zig, Julia, Perl, Groovy, GraphQL and Protocol Buffers is highlighted too:

```csharp
public record Point(int X, int Y);   // C# record
var origin = new Point(0, 0);
```

## Admonitions, Tabs and Marks

Text can be ==highlighted==, ++inserted++ or raised like 2^10^. Abbreviations are defined once at the end of the file; tap a dotted word such as MkDocs or HTML to see what it stands for.

!!! tip "MkDocs admonitions"
    `!!! type "Title"` followed by indented content. Types include note, tip, warning, danger, example and quote.

??? example "A collapsible one"
    `???` starts closed and `???+` starts open. Tap the title to toggle it.

:::warning[Docusaurus style]
`:::type[Title]` … `:::` works too, with no indenting needed.
:::

=== "Swift"
    ```swift
    print("Hello")
    ```

=== "Python"
    ```python
    print("Hello")
    ```

=== "Shell"
    ```bash
    echo Hello
    ```

*[HTML]: HyperText Markup Language
*[MkDocs]: A static site generator for project documentation

[^native]: Diagrams, tables and code are drawn with SwiftUI. Only links to web pages, PDFs and media use WebKit.
[^order]: Definitions can sit anywhere in the file, in any order. Ones nothing refers to are left out, as on GitHub.
[^back]: A footnote can have several paragraphs.

    Indent the extra ones by four spaces, like this.
