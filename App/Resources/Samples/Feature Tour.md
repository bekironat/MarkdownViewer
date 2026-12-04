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
- [Lists, quotes and callouts](#lists-quotes-and-callouts)
- [Links to the web](#links-to-the-web)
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
gantt
    title Not drawn natively yet
    section Example
    Task :a1, 2026-01-01, 3d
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

[^native]: Diagrams, tables and code are drawn with SwiftUI. Only links to web pages, PDFs and media use WebKit.
[^order]: Definitions can sit anywhere in the file, in any order. Ones nothing refers to are left out, as on GitHub.
[^back]: A footnote can have several paragraphs.

    Indent the extra ones by four spaces, like this.
