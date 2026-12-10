# Theming

Change fonts, colors and spacing for every Markdown view in a hierarchy.

## Overview

Set a ``MarkdownTheme`` with `markdownTheme(_:)`. Start from ``MarkdownTheme/default`` or
``MarkdownTheme/serif`` and change only what you need:

```swift
var theme = MarkdownTheme.default
theme.bodyFontDesign = .serif
theme.accentColor = .teal
theme.syntaxColors[.keyword] = .pink
theme.calloutColors[.note] = .indigo

MarkdownDocumentView(document)
    .markdownTheme(theme)
```

Text sizes follow Dynamic Type, so a theme chooses font designs and weights rather than point
sizes. Colors left as `nil` follow the system's label colors and the app's tint, so they adapt to
light and dark appearance.

Syntax colors not set in ``MarkdownTheme/syntaxColors`` keep the Xcode-like defaults from
``CodeTheme``.
