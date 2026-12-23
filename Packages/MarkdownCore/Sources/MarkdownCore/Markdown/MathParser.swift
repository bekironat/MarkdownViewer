import Foundation

/// A LaTeX formula as a tree, ready to typeset: fractions, roots, scripts, delimiters, accents
/// and matrices keep their structure. Parse one with ``MathParser/parse(_:)``.
public indirect enum MathNode: Sendable, Equatable {
    /// A letter, digit, symbol or operator name, with the class that decides its spacing.
    case atom(String, MathAtomKind)
    /// `\text{…}`: upright text with its spaces kept.
    case text(String)
    /// Nodes side by side.
    case row([MathNode])
    /// A base with a superscript, a subscript or both. Big operators in display style put them
    /// above and below.
    case scripts(MathNode, sup: MathNode?, sub: MathNode?)
    /// `\frac{a}{b}`; `\binom{n}{k}` has no rule and is wrapped in parentheses.
    case fraction(MathNode, MathNode, hasRule: Bool)
    /// `\sqrt{x}` or `\sqrt[n]{x}`.
    case root(MathNode, index: MathNode?)
    /// `\left( … \right)`: delimiters that grow to the content's height. An empty string is `.`.
    case fenced(open: String, MathNode, close: String)
    /// `\big(`, `\Big]`…: a delimiter at a fixed larger size, 1 (big) to 4 (Bigg).
    case delimiter(String, size: Int)
    /// A mark over or under its content, such as `\hat{x}` or `\overline{AB}`.
    case accent(MathAccent, MathNode)
    /// Content in another style or weight, such as `\mathbf` or `\displaystyle`.
    case styled(MathStyleChange, MathNode)
    /// A matrix, `cases`, or aligned equations.
    case array(MathArray)
    /// Horizontal space in ems; negative for `\!`.
    case space(Double)
}

/// The TeX class of an atom, which sets the space around it.
public enum MathAtomKind: Sendable, Equatable {
    /// A single italic letter, such as `x`.
    case variable
    /// Digits and other symbols.
    case ordinary
    /// `∑`, `∫` and similar. `limits` puts scripts above and below in display style.
    case largeOperator(limits: Bool)
    /// An operator name such as `sin` or `lim`, set upright.
    case function(limits: Bool)
    /// `+`, `−`, `×`…
    case binary
    /// `=`, `<`, `→`…
    case relation
    /// `(`, `[`…
    case open
    /// `)`, `]`…
    case close
    /// `,` and `;`.
    case punctuation
}

/// Marks placed over or under content.
public enum MathAccent: Sendable, Equatable {
    case hat, wideHat, bar, overline, vector, dot, doubleDot, tilde, wideTilde, underline, overbrace, underbrace
}

/// Style or font changes.
public enum MathStyleChange: Sendable, Equatable {
    case display, text, script, bold, upright, italic
}

/// Rows and columns of a matrix or environment.
public struct MathArray: Sendable, Equatable {
    public enum Alignment: Sendable, Equatable { case left, center, right }
    /// Cells, row by row. Rows may have fewer cells than there are columns.
    public var rows: [[MathNode]]
    /// One per column; columns past the end are centered.
    public var alignments: [Alignment]
    /// Delimiters around the whole array; empty for none.
    public var open: String
    public var close: String
    /// Space between columns, in ems. Aligned equations use 0 between each `&` pair.
    public var columnSpacing: Double
    /// Aligned equations: columns alternate right and left, pairs separated by `pairSpacing`.
    public var isAligned: Bool
    /// Whether cells are set in display style (aligned equations, `dcases`).
    public var displayStyle: Bool

    public init(rows: [[MathNode]], alignments: [Alignment], open: String = "", close: String = "",
                columnSpacing: Double = 1, isAligned: Bool = false, displayStyle: Bool = false) {
        self.rows = rows
        self.alignments = alignments
        self.open = open
        self.close = close
        self.columnSpacing = columnSpacing
        self.isAligned = isAligned
        self.displayStyle = displayStyle
    }
}

/// Parses LaTeX math (the inside of `$$ … $$`) into a ``MathNode`` tree.
///
/// Covers what formulas in documentation use: fractions, binomials, roots, scripts and limits,
/// `\left…\right`, `\big` sizes, accents, font commands, `\text`, matrices, `cases` and
/// `aligned`. Unknown commands show their name. Groups nested more than 24 deep become text, so
/// hostile input can't exhaust the stack.
public enum MathParser {
    public static func parse(_ latex: String) -> MathNode {
        var parser = Parser(chars: Array(latex))
        let rows = parser.parseRows(stops: [])
        if rows.count == 1, rows[0].count == 1 { return rows[0][0] }
        // Top-level `\\` lines, as in `gather`; `&` aligns them.
        let aligned = rows.contains { $0.count > 1 }
        return .array(MathArray(rows: rows, alignments: aligned ? [] : [.center], isAligned: aligned, displayStyle: true))
    }

    private enum Stop: Hashable { case brace, bracket, right, cell, row, end }

    private struct Parser {
        let chars: [Character]
        var pos = 0
        var depth = 0
        static let maxDepth = 24

        init(chars: [Character]) { self.chars = chars }

        func peek(_ offset: Int = 0) -> Character? { pos + offset < chars.count ? chars[pos + offset] : nil }

        func peekCommand() -> String? {
            guard peek() == "\\", let next = peek(1) else { return nil }
            if !next.isLetter { return String(next) }
            var k = pos + 1
            var name = ""
            while k < chars.count, chars[k].isLetter { name.append(chars[k]); k += 1 }
            return name
        }

        mutating func skipSpaces() { while let c = peek(), c.isWhitespace { pos += 1 } }

        /// Cells separated by `&`, rows by `\\`, until `\end`, a `}` or the end of the input.
        mutating func parseRows(stops: Set<Stop>) -> [[MathNode]] {
            var rows: [[MathNode]] = []
            var row: [MathNode] = []
            while true {
                let cell = parseList(stops: stops.union([.cell, .row]))
                row.append(Self.row(cell))
                if peek() == "&" { pos += 1; continue }
                if peekCommand() == "\\" {
                    pos += 2
                    // An optional `[2pt]` after `\\` is spacing; skip it.
                    skipSpaces()
                    if peek() == "[", let close = chars[pos...].firstIndex(of: "]") { pos = close + 1 }
                    rows.append(row)
                    row = []
                    continue
                }
                break
            }
            rows.append(row)
            // Drop a trailing empty row left by a final `\\`.
            if rows.count > 1, rows.last?.allSatisfy({ $0 == .row([]) }) == true { rows.removeLast() }
            return rows
        }

        static func row(_ nodes: [MathNode]) -> MathNode { nodes.count == 1 ? nodes[0] : .row(nodes) }

        mutating func parseList(stops: Set<Stop>) -> [MathNode] {
            var out: [MathNode] = []
            while let c = peek() {
                switch c {
                case "}":
                    if stops.contains(.brace) { pos += 1; return out }
                    pos += 1
                case "]" where stops.contains(.bracket):
                    pos += 1
                    return out
                case "&":
                    if stops.contains(.cell) { return out }
                    pos += 1
                case "{":
                    pos += 1
                    out.append(parseGroup())
                case "^", "_":
                    pos += 1
                    let argument = parseArgument()
                    attach(argument, superscript: c == "^", to: &out)
                case "'":
                    var primes = 0
                    while let c = peek(), c == "'" || (c.isWhitespace && primes > 0) {
                        if c == "'" { primes += 1 }
                        pos += 1
                    }
                    let prime = MathNode.atom("′", .ordinary)
                    attach(primes == 1 ? prime : .row(Array(repeating: prime, count: primes)), superscript: true, to: &out, appending: true)
                case "~":
                    pos += 1
                    out.append(.space(0.33))
                case "\\":
                    let name = peekCommand() ?? ""
                    if name == "\\" { if stops.contains(.row) { return out }; pos += 2; continue }
                    if name == "right" && stops.contains(.right) { return out }
                    if name == "end" && stops.contains(.end) { return out }
                    if let node = parseCommand(stops: stops) { out.append(node) }
                case _ where c.isWhitespace:
                    pos += 1
                default:
                    pos += 1
                    out.append(Self.atom(for: c))
                }
            }
            return out
        }

        /// After `{`: the group up to its `}`.
        mutating func parseGroup() -> MathNode {
            guard depth < Self.maxDepth else { return .text(rawGroup()) }
            depth += 1
            defer { depth -= 1 }
            return Self.row(parseList(stops: [.brace]))
        }

        /// The rest of a group as source text, for groups nested too deep.
        mutating func rawGroup() -> String {
            var nesting = 0
            var text = ""
            while let c = peek() {
                pos += 1
                if c == "{" { nesting += 1 } else if c == "}" {
                    if nesting == 0 { break }
                    nesting -= 1
                }
                text.append(c)
            }
            return text
        }

        /// One argument: a `{group}`, a command or a single character.
        mutating func parseArgument() -> MathNode {
            skipSpaces()
            guard let c = peek() else { return .row([]) }
            if c == "{" { pos += 1; return parseGroup() }
            if c == "\\" {
                guard depth < Self.maxDepth else { pos += 1; return .text(String(c)) }
                depth += 1
                defer { depth -= 1 }
                return parseCommand(stops: []) ?? .row([])
            }
            pos += 1
            return Self.atom(for: c)
        }

        /// A `{…}` argument as plain text, for `\text` and environment names.
        mutating func parseTextArgument() -> String {
            skipSpaces()
            guard peek() == "{" else {
                if let c = peek() { pos += 1; return String(c) }
                return ""
            }
            pos += 1
            var nesting = 0
            var text = ""
            while let c = peek() {
                pos += 1
                if c == "\\", let next = peek() {
                    pos += 1
                    text.append(next == "\\" ? " " : next)
                    continue
                }
                if c == "{" { nesting += 1; continue }
                if c == "}" {
                    if nesting == 0 { break }
                    nesting -= 1
                    continue
                }
                text.append(c)
            }
            return text
        }

        mutating func attach(_ script: MathNode, superscript: Bool, to out: inout [MathNode], appending: Bool = false) {
            var base = out.popLast() ?? .row([])
            if case .scripts(let inner, var sup, var sub) = base {
                if superscript {
                    if sup == nil || appending {
                        // Primes extend one row; nesting a row per prime would make a tree deep
                        // enough to exhaust the stack.
                        if case .row(let items)? = sup { sup = .row(items + [script]) } else { sup = sup.map { .row([$0, script]) } ?? script }
                        out.append(.scripts(inner, sup: sup, sub: sub))
                        return
                    }
                } else if sub == nil {
                    sub = script
                    out.append(.scripts(inner, sup: sup, sub: sub))
                    return
                }
                // `a^b^c` isn't valid TeX. The extra script gets an empty base of its own: wrapping
                // the whole expression each time would make a tree deep enough to exhaust the stack.
                out.append(base)
                base = .row([])
            }
            out.append(.scripts(base, sup: superscript ? script : nil, sub: superscript ? nil : script))
        }

        // MARK: Commands

        mutating func parseCommand(stops: Set<Stop>) -> MathNode? {
            pos += 1   // the backslash
            guard let first = peek() else { return .atom("\\", .ordinary) }
            if !first.isLetter {
                pos += 1
                switch first {
                case ",": return .space(3.0 / 18)
                case ":", ">": return .space(4.0 / 18)
                case ";": return .space(5.0 / 18)
                case "!": return .space(-3.0 / 18)
                case " ": return .space(6.0 / 18)
                case "|": return .atom("‖", .ordinary)
                case "{": return .atom("{", .open)
                case "}": return .atom("}", .close)
                default: return .atom(String(first), .ordinary)
                }
            }
            var name = ""
            while let c = peek(), c.isLetter { name.append(c); pos += 1 }

            switch name {
            case "quad": return .space(1)
            case "qquad": return .space(2)
            case "frac", "cfrac": return .fraction(parseArgument(), parseArgument(), hasRule: true)
            case "dfrac": return .styled(.display, .fraction(parseArgument(), parseArgument(), hasRule: true))
            case "tfrac": return .styled(.text, .fraction(parseArgument(), parseArgument(), hasRule: true))
            case "binom", "dbinom", "tbinom":
                let binom = MathNode.fenced(open: "(", .fraction(parseArgument(), parseArgument(), hasRule: false), close: ")")
                return name == "dbinom" ? .styled(.display, binom) : name == "tbinom" ? .styled(.text, binom) : binom
            case "sqrt":
                skipSpaces()
                var index: MathNode?
                if peek() == "[", depth < Self.maxDepth {
                    pos += 1
                    depth += 1
                    index = Self.row(parseList(stops: [.bracket]))
                    depth -= 1
                }
                return .root(parseArgument(), index: index)

            case "text", "textrm", "textnormal", "mbox", "textit", "emph", "textsf", "texttt", "textup", "hbox":
                return .text(parseTextArgument())
            case "textbf": return .styled(.bold, .text(parseTextArgument()))
            case "operatorname":
                let text = parseTextArgument()
                return .atom(text, .function(limits: false))
            case "mathrm", "mathsf", "mathtt", "mathup", "rm": return .styled(.upright, parseArgument())
            case "mathbf", "boldsymbol", "bm", "mathbfit": return .styled(.bold, parseArgument())
            case "mathit", "mathnormal": return .styled(.italic, parseArgument())
            case "mathbb", "mathcal", "mathfrak", "mathscr":
                return Self.lettered(parseArgument(), style: name)
            case "displaystyle": return .styled(.display, Self.row(parseList(stops: stops.subtracting([.bracket]))))
            case "textstyle": return .styled(.text, Self.row(parseList(stops: stops.subtracting([.bracket]))))
            case "scriptstyle", "scriptscriptstyle": return .styled(.script, Self.row(parseList(stops: stops.subtracting([.bracket]))))
            case "limits", "nolimits":
                return nil   // handled by the operator's own default

            case "left":
                let open = readDelimiter()
                guard depth < Self.maxDepth else { return .atom(open, .open) }
                depth += 1
                let body = Self.row(parseList(stops: [.right]))
                depth -= 1
                var close = ""
                if peekCommand() == "right" {
                    pos += 6
                    close = readDelimiter()
                }
                return .fenced(open: open, body, close: close)
            case "right", "middle":
                let delimiter = readDelimiter()
                return delimiter.isEmpty ? nil : .atom(delimiter, .ordinary)
            case "big", "bigl", "bigr", "bigm": return .delimiter(readDelimiter(), size: 1)
            case "Big", "Bigl", "Bigr", "Bigm": return .delimiter(readDelimiter(), size: 2)
            case "bigg", "biggl", "biggr", "biggm": return .delimiter(readDelimiter(), size: 3)
            case "Bigg", "Biggl", "Biggr", "Biggm": return .delimiter(readDelimiter(), size: 4)

            case "hat": return .accent(.hat, parseArgument())
            case "widehat": return .accent(.wideHat, parseArgument())
            case "bar": return .accent(.bar, parseArgument())
            case "overline": return .accent(.overline, parseArgument())
            case "vec", "overrightarrow": return .accent(.vector, parseArgument())
            case "dot": return .accent(.dot, parseArgument())
            case "ddot": return .accent(.doubleDot, parseArgument())
            case "tilde": return .accent(.tilde, parseArgument())
            case "widetilde": return .accent(.wideTilde, parseArgument())
            case "underline": return .accent(.underline, parseArgument())
            case "overbrace": return .accent(.overbrace, parseArgument())
            case "underbrace": return .accent(.underbrace, parseArgument())
            case "not":
                let inner = parseArgument()
                if case .atom(let text, _) = inner { return .atom(text + "\u{0338}", .relation) }
                return .row([.atom("/", .ordinary), inner])

            case "begin":
                let environment = parseTextArgument()
                return parseEnvironment(environment)
            case "end":
                _ = parseTextArgument()
                return nil

            default:
                if let symbol = LaTeXText.Parser.symbols[name] { return .atom(symbol, Self.kind(of: symbol)) }
                if LaTeXText.Parser.operatorNames.contains(name) {
                    return .atom(name, .function(limits: Self.limitFunctions.contains(name)))
                }
                return .text(name)
            }
        }

        static let limitFunctions: Set<String> = ["lim", "limsup", "liminf", "max", "min", "sup", "inf", "det", "gcd", "Pr"]

        /// A delimiter after `\left`, `\right` or `\big`: a character or a command. `.` is none.
        mutating func readDelimiter() -> String {
            skipSpaces()
            guard let c = peek() else { return "" }
            if c == "." { pos += 1; return "" }
            if c == "\\" {
                pos += 1
                guard let first = peek() else { return "" }
                if !first.isLetter {
                    pos += 1
                    return first == "|" ? "‖" : String(first)
                }
                var name = ""
                while let c = peek(), c.isLetter { name.append(c); pos += 1 }
                return LaTeXText.Parser.symbols[name] ?? ""
            }
            pos += 1
            return String(c)
        }

        /// After `\begin{name}`: the body up to `\end{name}`.
        mutating func parseEnvironment(_ name: String) -> MathNode {
            var alignments: [MathArray.Alignment] = []
            if name == "array" || name == "subarray" {
                // Column spec, such as {lcr} or {c|c}.
                let spec = parseTextArgument()
                alignments = spec.compactMap { c in
                    switch c {
                    case "l": .left
                    case "r": .right
                    case "c": .center
                    default: nil
                    }
                }
            }
            guard depth < Self.maxDepth else { return .text(name) }
            depth += 1
            let rows = parseRows(stops: [.end])
            depth -= 1
            if peekCommand() == "end" {
                pos += 4
                _ = parseTextArgument()
            }
            let base = name.replacingOccurrences(of: "*", with: "")
            switch base {
            case "matrix", "smallmatrix", "array", "subarray":
                return .array(MathArray(rows: rows, alignments: alignments))
            case "pmatrix": return .array(MathArray(rows: rows, alignments: [], open: "(", close: ")"))
            case "bmatrix": return .array(MathArray(rows: rows, alignments: [], open: "[", close: "]"))
            case "Bmatrix": return .array(MathArray(rows: rows, alignments: [], open: "{", close: "}"))
            case "vmatrix": return .array(MathArray(rows: rows, alignments: [], open: "|", close: "|"))
            case "Vmatrix": return .array(MathArray(rows: rows, alignments: [], open: "‖", close: "‖"))
            case "cases", "dcases":
                return .array(MathArray(rows: rows, alignments: [.left, .left], open: "{", columnSpacing: 1,
                                        displayStyle: base == "dcases"))
            case "rcases":
                return .array(MathArray(rows: rows, alignments: [.left, .left], close: "}", columnSpacing: 1))
            case "aligned", "align", "alignat", "alignedat", "split", "eqnarray", "flalign":
                return .array(MathArray(rows: rows, alignments: [], columnSpacing: 0, isAligned: true, displayStyle: true))
            default:   // gather, gathered, multline, equation and unknown environments
                return .array(MathArray(rows: rows, alignments: [.center], displayStyle: true))
            }
        }

        // MARK: Atoms

        static func atom(for c: Character) -> MathNode {
            switch c {
            case "-": return .atom("−", .binary)
            case "*": return .atom("∗", .binary)
            case _ where c.isASCII && c.isLetter: return .atom(String(c), .variable)
            default:
                let text = String(c)
                return .atom(text, kind(of: text))
            }
        }

        static let relations = Set("=<>≤≥≠≈≡∼≃≅∝≪≫∈∉∋⊂⊃⊆⊇⊊∣∥⊥⊢⊨≺≻⪯⪰≐≍⩽⩾≔≜→←↔⇒⇐⇔⟹⟸⟺↦⟶⟵⟼↑↓↕⇑⇓↗↘↪⇀⇝:")
        static let binaries = Set("+−×÷·∗⋆∘∙⊕⊖⊗⊙∪∩∖∧∨⊔⊓†‡±∓")
        static let largeOperators: [Character: Bool] = [
            "∑": true, "∏": true, "∐": true, "⋃": true, "⋂": true, "⨁": true, "⨂": true, "⋁": true, "⋀": true,
            "∫": false, "∬": false, "∭": false, "∮": false,
        ]

        static func kind(of symbol: String) -> MathAtomKind {
            guard symbol.count == 1, let c = symbol.first else { return .ordinary }
            if let limits = largeOperators[c] { return .largeOperator(limits: limits) }
            if relations.contains(c) { return .relation }
            if binaries.contains(c) { return .binary }
            if "([{⟨⌈⌊".contains(c) { return .open }
            if ")]}⟩⌉⌋".contains(c) { return .close }
            if ",;".contains(c) { return .punctuation }
            return .ordinary
        }

        /// `\mathbb{R}` and friends: the letters become their Unicode math alphabet.
        static func lettered(_ node: MathNode, style: String) -> MathNode {
            switch node {
            case .atom(let text, let kind):
                let styled = LaTeXText.Parser.styledLetters(text, style: style)
                return .atom(styled, kind == .variable ? .ordinary : kind)
            case .row(let nodes): return .row(nodes.map { lettered($0, style: style) })
            default: return node
            }
        }
    }
}
