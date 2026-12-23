import Foundation

/// What a piece of highlighted code is, which decides its colour.
public enum TokenKind: Sendable, Hashable {
    case plain, keyword, type, string, number, comment, attribute, function, macro
    case preprocessor, property, variable, lifetime, inserted, deleted, meta, tag
}

/// A run of code that shares one ``TokenKind``.
public struct HighlightSegment: Sendable, Equatable {
    /// The code itself, newlines included.
    public var text: String
    /// What the code is.
    public var kind: TokenKind
}

/// A small, fast, table-driven tokenizer. Not a full grammar, but accurate enough to
/// colour keywords, types, strings, numbers, comments, attributes and macros the way
/// an editor would for the languages that show up in technical docs.
public enum SyntaxHighlighter {
    /// Splits `code` into coloured segments. `language` is a fence name such as `swift`, `py` or
    /// `ts`; an unknown or missing language gives one plain segment. Joining the segments' text
    /// always gives back `code`.
    public static func highlight(_ code: String, language: String?) -> [HighlightSegment] {
        guard let spec = LanguageSpec.spec(for: language) else {
            return [HighlightSegment(text: code, kind: .plain)]
        }
        if spec.lineBased == .diff { return highlightDiff(code) }
        var tokenizer = Tokenizer(scalars: Array(code.unicodeScalars), spec: spec)
        return tokenizer.run()
    }

    /// Display name for a fence info string, e.g. `rs` → `Rust`.
    public static func displayName(for language: String?) -> String? {
        guard let language, !language.isEmpty else { return nil }
        return LanguageSpec.spec(for: language)?.name ?? language
    }

    static func highlightDiff(_ code: String) -> [HighlightSegment] {
        var out: [HighlightSegment] = []
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
        for (n, line) in lines.enumerated() {
            let kind: TokenKind
            if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("@@") { kind = .meta }
            else if line.hasPrefix("+") { kind = .inserted }
            else if line.hasPrefix("-") { kind = .deleted }
            else { kind = .plain }
            out.append(HighlightSegment(text: String(line) + (n < lines.count - 1 ? "\n" : ""), kind: kind))
        }
        return out
    }
}

// MARK: - Tokenizer

private struct Tokenizer {
    let s: [Unicode.Scalar]
    let spec: LanguageSpec
    var i = 0
    var segments: [HighlightSegment] = []
    var plainStart = 0
    var lastSignificant: Unicode.Scalar?

    init(scalars: [Unicode.Scalar], spec: LanguageSpec) {
        s = scalars
        self.spec = spec
    }

    func at(_ k: Int) -> Unicode.Scalar? { k >= 0 && k < s.count ? s[k] : nil }

    func matches(_ str: String, at k: Int) -> Bool {
        var j = k
        for u in str.unicodeScalars {
            guard j < s.count, s[j] == u else { return false }
            j += 1
        }
        return true
    }

    mutating func emit(_ kind: TokenKind, from start: Int, to end: Int) {
        if plainStart < start { push(.plain, plainStart, start) }
        push(kind, start, end)
        plainStart = end
        i = end
    }

    mutating func push(_ kind: TokenKind, _ a: Int, _ b: Int) {
        guard a < b else { return }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s[a..<b])
        let text = String(view)
        if let last = segments.last, last.kind == kind {
            segments[segments.count - 1].text += text
        } else {
            segments.append(HighlightSegment(text: text, kind: kind))
        }
    }

    static func isIdentStart(_ c: Unicode.Scalar) -> Bool {
        c == "_" || c.properties.isAlphabetic
    }

    static func isIdent(_ c: Unicode.Scalar) -> Bool {
        c == "_" || c.properties.isAlphabetic || ("0"..."9").contains(c)
    }

    static func isDigit(_ c: Unicode.Scalar?) -> Bool {
        guard let c else { return false }
        return ("0"..."9").contains(c)
    }

    func isLineStart(_ k: Int) -> Bool {
        var j = k - 1
        while j >= 0, s[j] == " " || s[j] == "\t" { j -= 1 }
        return j < 0 || s[j] == "\n"
    }

    mutating func run() -> [HighlightSegment] {
        while i < s.count {
            let c = s[i]
            if c == " " || c == "\t" || c == "\n" { i += 1; continue }
            let start = i
            if scanComment() || scanString() || scanSpecial() || scanNumber() || scanWord() {
                lastSignificant = at(i - 1)
                _ = start
                continue
            }
            lastSignificant = c
            i += 1
        }
        if plainStart < s.count { push(.plain, plainStart, s.count) }
        return segments
    }

    // MARK: Comments

    mutating func scanComment() -> Bool {
        // Block first: `--[[` (Lua), `#=` (Julia) and `<#` (PowerShell) start with a line marker.
        if let (open, close) = spec.blockComment, matches(open, at: i) {
            var depth = 0
            var j = i
            while j < s.count {
                if matches(open, at: j) { depth += 1; j += open.unicodeScalars.count; continue }
                if matches(close, at: j) {
                    depth -= 1
                    j += close.unicodeScalars.count
                    if depth == 0 || !spec.nestedComments { break }
                    continue
                }
                j += 1
            }
            emit(.comment, from: i, to: min(j, s.count))
            return true
        }
        for marker in spec.lineComments where matches(marker, at: i) {
            if marker == "#" && spec.hashCommentNeedsBoundary,
               let prev = at(i - 1), !(prev == " " || prev == "\t" || prev == "\n" || prev == ";") {
                continue
            }
            var j = i
            while j < s.count, s[j] != "\n" { j += 1 }
            emit(.comment, from: i, to: j)
            return true
        }
        return false
    }

    // MARK: Strings

    mutating func scanString() -> Bool {
        let c = s[i]
        // Rust raw strings / byte strings: r"..", r#".."#, b"..", br#".."#
        if spec.rustStrings, c == "r" || c == "b" {
            var j = i
            if s[j] == "b" { j += 1 }
            if at(j) == "r" {
                j += 1
                var hashes = 0
                while at(j) == "#" { hashes += 1; j += 1 }
                if at(j) == "\"" {
                    let closing = "\"" + String(repeating: "#", count: hashes)
                    j += 1
                    while j < s.count, !matches(closing, at: j) { j += 1 }
                    emit(.string, from: i, to: min(s.count, j + closing.unicodeScalars.count))
                    return true
                }
            } else if j > i, at(j) == "\"" || at(j) == "'" {
                let q = s[j]
                let end = scanQuoted(from: j + 1, quote: q, multiline: false)
                emit(.string, from: i, to: end)
                return true
            }
        }
        // Swift raw strings: #"..."#
        if spec.swiftRawStrings, c == "#" {
            var j = i
            var hashes = 0
            while at(j) == "#" { hashes += 1; j += 1 }
            if at(j) == "\"" {
                let triple = matches("\"\"\"", at: j)
                let closing = (triple ? "\"\"\"" : "\"") + String(repeating: "#", count: hashes)
                j += triple ? 3 : 1
                while j < s.count, !matches(closing, at: j) { j += 1 }
                emit(.string, from: i, to: min(s.count, j + closing.unicodeScalars.count))
                return true
            }
        }
        // Python string prefixes: f"", r"", b"", rb""
        if spec.pythonPrefixes, "fFrRbBuU".unicodeScalars.contains(c) {
            var j = i
            while j < i + 2, let x = at(j), "fFrRbBuU".unicodeScalars.contains(x) { j += 1 }
            if let q = at(j), q == "\"" || q == "'", !(at(i - 1).map(Self.isIdent) ?? false) {
                let triple = matches(String(repeating: String(q), count: 3), at: j)
                let end = triple ? scanTriple(from: j + 3, quote: q) : scanQuoted(from: j + 1, quote: q, multiline: false)
                emit(.string, from: i, to: end)
                return true
            }
        }
        guard spec.stringQuotes.contains(c) else {
            if c == "'", spec.charLiterals { return scanCharOrLifetime() }
            return false
        }
        if spec.tripleQuotes, matches(String(repeating: String(c), count: 3), at: i) {
            emit(.string, from: i, to: scanTriple(from: i + 3, quote: c))
            return true
        }
        let end = scanQuoted(from: i + 1, quote: c, multiline: c == "`")
        // JSON / YAML / TOML keys: a string followed by ':' (or '=' in TOML) is a property.
        if spec.stringKeys {
            var j = end
            while at(j) == " " { j += 1 }
            if at(j) == ":" || (spec.name == "TOML" && at(j) == "=") {
                emit(.property, from: i, to: end)
                return true
            }
        }
        emit(.string, from: i, to: end)
        return true
    }

    func scanQuoted(from start: Int, quote: Unicode.Scalar, multiline: Bool) -> Int {
        var j = start
        while j < s.count {
            let x = s[j]
            if x == "\\" && spec.backslashEscapes { j += 2; continue }
            if x == quote { return j + 1 }
            if x == "\n" && !multiline { return j }
            j += 1
        }
        return s.count
    }

    func scanTriple(from start: Int, quote: Unicode.Scalar) -> Int {
        let closing = String(repeating: String(quote), count: 3)
        var j = start
        while j < s.count {
            if s[j] == "\\" { j += 2; continue }
            if matches(closing, at: j) { return j + 3 }
            j += 1
        }
        return s.count
    }

    /// Rust: `'a'`, `'\n'` are chars; `'a` (no closing quote) is a lifetime / label.
    mutating func scanCharOrLifetime() -> Bool {
        if at(i + 1) == "\\" {
            var j = i + 2
            while j < s.count, s[j] != "'", s[j] != "\n" { j += 1 }
            emit(.string, from: i, to: min(s.count, j + 1))
            return true
        }
        if let n = at(i + 1), at(i + 2) == "'", n != "'" {
            emit(.string, from: i, to: i + 3)
            return true
        }
        if spec.lifetimes, let n = at(i + 1), Self.isIdentStart(n) {
            var j = i + 1
            while j < s.count, Self.isIdent(s[j]) { j += 1 }
            emit(.lifetime, from: i, to: j)
            return true
        }
        return false
    }

    // MARK: Attributes, directives, variables

    mutating func scanSpecial() -> Bool {
        let c = s[i]
        if c == "@", let prefix = spec.attributePrefix, prefix == "@", let n = at(i + 1), Self.isIdentStart(n) {
            var j = i + 1
            while j < s.count, Self.isIdent(s[j]) || s[j] == "." { j += 1 }
            emit(.attribute, from: i, to: j)
            return true
        }
        if c == "#" {
            if spec.rustAttributes, at(i + 1) == "[" || (at(i + 1) == "!" && at(i + 2) == "[") {
                var depth = 0
                var j = i
                while j < s.count {
                    if s[j] == "[" { depth += 1 }
                    if s[j] == "]" { depth -= 1; if depth == 0 { j += 1; break } }
                    if s[j] == "\n" { break }
                    j += 1
                }
                emit(.attribute, from: i, to: j)
                return true
            }
            if spec.cPreprocessor, isLineStart(i) {
                var j = i
                while j < s.count, s[j] != "\n" {
                    if s[j] == "\\", at(j + 1) == "\n" { j += 2; continue }
                    if matches("//", at: j) { break }
                    j += 1
                }
                // Keep `#include <x>` together as one directive.
                emit(.preprocessor, from: i, to: j)
                return true
            }
            if spec.hashDirectives, let n = at(i + 1), Self.isIdentStart(n) {
                var j = i + 1
                while j < s.count, Self.isIdent(s[j]) { j += 1 }
                emit(.preprocessor, from: i, to: j)
                return true
            }
        }
        if c == "$", spec.dollarVariables {
            var j = i + 1
            if at(j) == "{" {
                while j < s.count, s[j] != "}", s[j] != "\n" { j += 1 }
                emit(.variable, from: i, to: min(s.count, j + 1))
                return true
            }
            if let n = at(j), Self.isIdent(n) || "@#?*!$0123456789".unicodeScalars.contains(n) {
                j += 1
                if Self.isIdentStart(n) { while j < s.count, Self.isIdent(s[j]) { j += 1 } }
                emit(.variable, from: i, to: j)
                return true
            }
        }
        if spec.name == "TOML" || spec.name == "INI", c == "[", isLineStart(i) {
            var j = i
            while j < s.count, s[j] != "\n" { j += 1; if s[j - 1] == "]" && (at(j) != "]") { break } }
            emit(.type, from: i, to: j)
            return true
        }
        if spec.markupTags, c == "<", let n = at(i + 1), Self.isIdentStart(n) || n == "/" || n == "!" || n == "?" {
            var j = i + 1
            while j < s.count, s[j] != ">", s[j] != " ", s[j] != "\n" { j += 1 }
            emit(.tag, from: i, to: j)
            return true
        }
        return false
    }

    // MARK: Numbers

    mutating func scanNumber() -> Bool {
        let c = s[i]
        let startsWithDot = c == "." && Self.isDigit(at(i + 1)) && !(at(i - 1).map(Self.isIdent) ?? false) && at(i - 1) != "."
        guard Self.isDigit(c) || startsWithDot else { return false }
        if let prev = at(i - 1), Self.isIdent(prev) { return false }
        var j = i
        if c == "0", let x = at(i + 1), "xXbBoO".unicodeScalars.contains(x) {
            j += 2
            while j < s.count, Self.isIdent(s[j]) { j += 1 }
        } else {
            while j < s.count {
                let x = s[j]
                if Self.isIdent(x) {
                    j += 1
                } else if x == ".", Self.isDigit(at(j + 1)) {
                    j += 1
                } else if (x == "+" || x == "-"), let p = at(j - 1), p == "e" || p == "E", !isHexLike(i) {
                    j += 1
                } else {
                    break
                }
            }
        }
        emit(.number, from: i, to: j)
        return true
    }

    private func isHexLike(_ start: Int) -> Bool {
        at(start) == "0" && (at(start + 1) == "x" || at(start + 1) == "X")
    }

    // MARK: Words

    mutating func scanWord() -> Bool {
        let c = s[i]
        guard Self.isIdentStart(c) || (spec.name == "Bash" && c == "-" && at(i - 1) == " ") else { return false }
        var j = i + 1
        while j < s.count, Self.isIdent(s[j]) || (spec.dashInIdentifiers && s[j] == "-" && at(j + 1).map(Self.isIdent) == true) {
            j += 1
        }
        // Java's `non-sealed` is the one keyword with a dash.
        if spec.contextualKeywords.contains("non-sealed"), matches("non-sealed", at: i),
           !(at(i + 10).map(Self.isIdent) ?? false) {
            emit(.keyword, from: i, to: i + 10)
            return true
        }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s[i..<j])
        let word = String(view)
        let lookup = spec.caseInsensitive ? word.lowercased() : word
        let prev = previousNonSpace(before: i)

        if c == "-" {
            emit(.attribute, from: i, to: j)
            return true
        }
        if spec.macroBang, at(j) == "!", at(j + 1) != "=" {
            emit(.macro, from: i, to: j + 1)
            return true
        }
        if spec.macros.contains(word) {
            emit(.macro, from: i, to: j)
            return true
        }
        if spec.keyKeys, isKeyPosition(end: j) {
            emit(.property, from: i, to: j)
            return true
        }
        if spec.keywords.contains(lookup) {
            emit(.keyword, from: i, to: j)
            return true
        }
        if spec.contextualKeywords.contains(word), isContextualKeyword(word, end: j) {
            emit(.keyword, from: i, to: j)
            return true
        }
        if spec.literals.contains(lookup) {
            emit(.number, from: i, to: j)
            return true
        }
        if spec.types.contains(word) {
            emit(.type, from: i, to: j)
            return true
        }
        if prev == ".", spec.name != "Bash" {
            emit(nextNonSpace(after: j) == "(" ? .function : .property, from: i, to: j)
            return true
        }
        if spec.pascalCaseFunctions, prev != ":", prev != "<", prev != ",",
           nextNonSpace(after: j) == "(" || (at(j) == "<" && looksLikeTurbofish(j)),
           previousWord(before: i) != "new" {
            emit(.function, from: i, to: j)
            return true
        }
        if spec.capitalizedTypes, let f = word.unicodeScalars.first, f.properties.isUppercase,
           word.unicodeScalars.contains(where: { $0.properties.isLowercase }) || word.count == 1 {
            emit(.type, from: i, to: j)
            return true
        }
        if spec.name != "Bash", nextNonSpace(after: j) == "(" || (spec.genericCalls && at(j) == "<" && looksLikeTurbofish(j)) {
            emit(.function, from: i, to: j)
            return true
        }
        if spec.name == "Bash", isCommandPosition(i) {
            emit(.function, from: i, to: j)
            return true
        }
        emit(.plain, from: i, to: j)
        return true
    }

    /// Whether a word of `contextualKeywords` at `i` is used as a keyword: another name follows it
    /// (`permits Circle`), which is never the case for a variable or method. A guard may also start
    /// with something else, as in `case Circle c when (c.r() > 1)`; there, the pattern before it
    /// tells it apart from a call such as Mockito's `when(…)`.
    func isContextualKeyword(_ word: String, end: Int) -> Bool {
        let prev = previousNonSpace(before: i)
        guard prev != "." else { return false }
        var j = end
        while let c = at(j), c == " " || c == "\t" || c == "\n" { j += 1 }
        guard let next = at(j) else { return false }
        if Self.isIdentStart(next) {
            return !(matches("instanceof", at: j) && !(at(j + 10).map(Self.isIdent) ?? false))
        }
        guard word == "when", "(!\"'-".unicodeScalars.contains(next) || Self.isDigit(next) else { return false }
        if prev == ")" { return true }
        let before = previousWord(before: i)
        guard let first = before.unicodeScalars.first else { return false }
        return !first.properties.isUppercase && !spec.keywords.contains(before) && !spec.types.contains(before)
    }

    /// The identifier just before `k`, skipping spaces (`new` in `new Vector3(…)`).
    func previousWord(before k: Int) -> String {
        var j = k - 1
        while j >= 0, s[j] == " " || s[j] == "\t" { j -= 1 }
        var start = j
        while start >= 0, Self.isIdent(s[start]) { start -= 1 }
        guard start < j else { return "" }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s[(start + 1)...j])
        return String(view)
    }

    func previousNonSpace(before k: Int) -> Unicode.Scalar? {
        var j = k - 1
        while j >= 0, s[j] == " " || s[j] == "\t" { j -= 1 }
        return at(j)
    }

    func nextNonSpace(after k: Int) -> Unicode.Scalar? {
        var j = k
        while j < s.count, s[j] == " " { j += 1 }
        return at(j)
    }

    func looksLikeTurbofish(_ k: Int) -> Bool {
        var depth = 0
        var j = k
        while j < s.count, j < k + 64 {
            if s[j] == "<" { depth += 1 }
            if s[j] == ">" { depth -= 1; if depth == 0 { return at(j + 1) == "(" } }
            if s[j] == "\n" || s[j] == ";" { return false }
            j += 1
        }
        return false
    }

    /// YAML `key:` / TOML `key =` at the start of a line.
    func isKeyPosition(end: Int) -> Bool {
        guard isLineStart(i) || previousNonSpace(before: i) == "-" else { return false }
        var j = end
        while j < s.count, s[j] == " " || s[j] == "." || Self.isIdent(s[j]) || s[j] == "-" { j += 1 }
        if spec.name == "TOML" { return at(j) == "=" }
        return at(j) == ":" && (at(j + 1) == " " || at(j + 1) == "\n" || at(j + 1) == nil)
    }

    /// First word of a shell command (line start, after `|`, `&&`, `;`, or a `$ ` prompt).
    func isCommandPosition(_ k: Int) -> Bool {
        var j = k - 1
        while j >= 0, s[j] == " " || s[j] == "\t" { j -= 1 }
        guard j >= 0 else { return true }
        let p = s[j]
        if p == "\n" || p == "|" || p == ";" || p == "&" || p == "(" { return true }
        if p == "$" || p == "%" || p == ">", isLineStart(j) { return true }
        return false
    }
}
