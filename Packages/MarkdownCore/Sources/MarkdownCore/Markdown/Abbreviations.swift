import Foundation

/// `*[HTML]: Hyper Text Markup Language` definitions (PHP Markdown Extra), and marking the
/// defined words in text.
struct Abbreviations: Sendable, Equatable {
    /// Word → expansion; the first definition wins.
    private(set) var titles: [String: String] = [:]

    /// A hostile document can't make every text run scan thousands of words.
    static let maxCount = 500
    static let maxLength = 50

    var isEmpty: Bool { titles.isEmpty }

    /// Parses a definition line; returns false when the line isn't one.
    mutating func define(from trimmed: Substring) -> Bool {
        guard trimmed.hasPrefix("*["), let close = trimmed.firstIndex(of: "]") else { return false }
        let word = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<close]
        let afterClose = trimmed.index(after: close)
        guard afterClose < trimmed.endIndex, trimmed[afterClose] == ":",
              !word.isEmpty, word.count <= Self.maxLength,
              !word.contains(where: { $0 == "[" || $0 == "\n" }),
              word.first?.isWhitespace == false, word.last?.isWhitespace == false else { return false }
        let title = trimmed[trimmed.index(after: afterClose)...].trimmingCharacters(in: .whitespaces)
        if titles[String(word)] == nil, titles.count < Self.maxCount { titles[String(word)] = title }
        return true
    }

    mutating func merge(_ other: Abbreviations) {
        for (word, title) in other.titles where titles[word] == nil && titles.count < Self.maxCount {
            titles[word] = title
        }
    }

    /// Matches any defined word that isn't part of a longer word.
    func matcher() -> NSRegularExpression? {
        guard !titles.isEmpty else { return nil }
        let words = titles.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        let pattern = "(?<![\\p{L}\\p{N}_])(?:" + words.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            + ")(?![\\p{L}\\p{N}_])"
        return try? NSRegularExpression(pattern: pattern)
    }

    /// Splits text runs so each defined word becomes an `.abbreviation`. Code, math, HTML and
    /// link destinations are left alone.
    func mark(_ inlines: [MarkdownInline], with regex: NSRegularExpression) -> [MarkdownInline] {
        var out: [MarkdownInline] = []
        for inline in inlines {
            switch inline {
            case .text(let text):
                let ns = text as NSString
                var last = 0
                for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    let range = match.range
                    if range.location > last { out.append(.text(ns.substring(with: NSRange(location: last, length: range.location - last)))) }
                    let word = ns.substring(with: range)
                    out.append(.abbreviation(text: word, title: titles[word] ?? ""))
                    last = range.location + range.length
                }
                if last == 0 { out.append(inline) } else if last < ns.length { out.append(.text(ns.substring(from: last))) }
            case .emphasis(let c): out.append(.emphasis(mark(c, with: regex)))
            case .strong(let c): out.append(.strong(mark(c, with: regex)))
            case .strikethrough(let c): out.append(.strikethrough(mark(c, with: regex)))
            case .mark(let kind, let c): out.append(.mark(kind, mark(c, with: regex)))
            case .link(let destination, let title, let c):
                out.append(.link(destination: destination, title: title, content: mark(c, with: regex)))
            default: out.append(inline)
            }
        }
        return out
    }
}

extension MarkdownBlock {
    /// Whether any inline content in the block is a defined abbreviation.
    public var hasAbbreviations: Bool {
        var found = false
        _ = mappingInlines { inlines in
            if !found, inlines.containsAbbreviation { found = true }
            return inlines
        }
        return found
    }
}

extension Array where Element == MarkdownInline {
    var containsAbbreviation: Bool {
        contains { inline in
            switch inline {
            case .abbreviation: true
            case .emphasis(let c), .strong(let c), .strikethrough(let c), .mark(_, let c), .link(_, _, let c): c.containsAbbreviation
            default: false
            }
        }
    }
}
