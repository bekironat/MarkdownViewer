import Foundation

/// Turns LaTeX math into readable text: commands become their Unicode symbols, `^`/`_` become
/// runs drawn raised or lowered, `\frac{a}{b}` becomes `a/b`, matrices and `aligned` become lines.
/// It doesn't typeset (no stacked fractions or big operators); it makes the formula legible.
public enum LaTeXText {
    /// A piece of formula text at one height.
    public struct Run: Sendable, Equatable {
        /// The text, with LaTeX commands already turned into symbols.
        public var text: String
        /// 0 on the baseline, +1 per superscript level, −1 per subscript level.
        public var level: Int

        /// Creates a run of `text` at `level`.
        public init(_ text: String, level: Int = 0) {
            self.text = text
            self.level = level
        }
    }

    /// Runs with the same level are merged; leading and trailing space is trimmed.
    public static func runs(_ latex: String) -> [Run] {
        var parser = Parser(chars: Array(latex))
        var output = parser.parseSequence(level: 0, depth: 0, stopAtBrace: false)
        output = merged(output)
        if let first = output.first { output[0].text = String(first.text.drop(while: { $0 == " " })) }
        if let last = output.last { output[output.count - 1].text = String(last.text.reversed().drop(while: { $0 == " " }).reversed()) }
        return output.filter { !$0.text.isEmpty }
    }

    /// The formula as one string, e.g. for search. Raised and lowered runs aren't marked.
    public static func plainText(_ latex: String) -> String {
        runs(latex).map(\.text).joined()
    }

    static func merged(_ runs: [Run]) -> [Run] {
        var out: [Run] = []
        for run in runs where !run.text.isEmpty {
            if out.last?.level == run.level {
                out[out.count - 1].text += run.text
            } else {
                out.append(run)
            }
        }
        // Collapse runs of spaces left by ignored commands.
        for i in out.indices {
            while out[i].text.contains("  ") {
                out[i].text = out[i].text.replacingOccurrences(of: "  ", with: " ")
            }
        }
        return out
    }

    // MARK: - Parser

    struct Parser {
        let chars: [Character]
        var pos = 0
        /// Deeper groups are copied as source: keeps hostile input from exhausting the stack.
        static let maxDepth = 24

        init(chars: [Character]) { self.chars = chars }

        func peek(_ offset: Int = 0) -> Character? {
            pos + offset < chars.count ? chars[pos + offset] : nil
        }

        /// Parses until the end, or until the `}` closing the current group (consumed).
        mutating func parseSequence(level: Int, depth: Int, stopAtBrace: Bool, textMode: Bool = false) -> [Run] {
            var out: [Run] = []
            if depth > Self.maxDepth {
                // Copy the rest of this group verbatim.
                var nesting = 0
                var raw = ""
                while let c = peek() {
                    pos += 1
                    if c == "{" { nesting += 1 } else if c == "}" {
                        if nesting == 0 && stopAtBrace { break }
                        nesting -= 1
                    }
                    raw.append(c)
                }
                return [Run(raw, level: level)]
            }
            while let c = peek() {
                switch c {
                case "}":
                    pos += 1
                    if stopAtBrace { return out }
                case "{":
                    pos += 1
                    out += parseSequence(level: level, depth: depth + 1, stopAtBrace: true, textMode: textMode)
                case "\\":
                    out += parseCommand(level: level, depth: depth, textMode: textMode)
                case "^", "_":
                    pos += 1
                    if textMode { out.append(Run(String(c), level: level)); continue }
                    let inner = level + (c == "^" ? 1 : -1)
                    out += parseArgument(level: inner, depth: depth)
                case "&":
                    pos += 1
                    out.append(Run(textMode ? "&" : Parser.cellMark, level: level))
                case "~":
                    pos += 1
                    out.append(Run("\u{00A0}", level: level))
                case "'":
                    pos += 1
                    out.append(Run(textMode ? "'" : "′", level: level))
                case "-":
                    pos += 1
                    out.append(Run(textMode ? "-" : "−", level: level))
                case "\n", "\t", "\r":
                    pos += 1
                    out.append(Run(" ", level: level))
                default:
                    pos += 1
                    out.append(Run(String(c), level: level))
                }
            }
            return out
        }

        static let cellMark = "\u{1}"

        /// One argument: a `{group}`, a command, or a single character.
        mutating func parseArgument(level: Int, depth: Int, textMode: Bool = false) -> [Run] {
            while peek() == " " { pos += 1 }
            guard let c = peek() else { return [] }
            if c == "{" {
                pos += 1
                return parseSequence(level: level, depth: depth + 1, stopAtBrace: true, textMode: textMode)
            }
            if c == "\\" {
                // Commands nest without braces too: `\hat\hat\hat…`.
                guard depth < Self.maxDepth else { pos += 1; return [Run("\\", level: level)] }
                return parseCommand(level: level, depth: depth + 1, textMode: textMode)
            }
            pos += 1
            if c == "'" { return [Run("′", level: level)] }
            return [Run(String(c), level: level)]
        }

        /// `[optional]` argument, as plain text.
        mutating func parseOptional(level: Int, depth: Int) -> [Run]? {
            guard peek() == "[" else { return nil }
            pos += 1
            var inner: [Run] = []
            while let c = peek(), c != "]" {
                if c == "{" || c == "\\" { inner += parseArgument(level: level, depth: depth) } else {
                    inner.append(Run(String(c), level: level))
                    pos += 1
                }
            }
            if peek() == "]" { pos += 1 }
            return inner
        }

        mutating func readName() -> String {
            var name = ""
            while let c = peek(), c.isLetter { name.append(c); pos += 1 }
            if name.isEmpty, let c = peek() { name = String(c); pos += 1 }   // \{, \\, \, …
            return name
        }

        /// The `{name}` after `\begin` / `\end`.
        mutating func readEnvironmentName() -> String {
            while peek() == " " { pos += 1 }
            guard peek() == "{" else { return "" }
            pos += 1
            var name = ""
            while let c = peek(), c != "}" { name.append(c); pos += 1 }
            if peek() == "}" { pos += 1 }
            return name
        }

        mutating func parseCommand(level: Int, depth: Int, textMode: Bool) -> [Run] {
            pos += 1   // the backslash
            let name = readName()
            switch name {
            case "\\": return [Run("\n", level: level)]
            case ",", ":", ";", " ": return [Run(" ", level: level)]
            case "!", "/": return []
            case "{", "}", "$", "%", "&", "_", "#": return [Run(name, level: level)]
            case "|": return [Run("‖", level: level)]
            case "quad": return [Run("\u{2003}", level: level)]
            case "qquad": return [Run("\u{2003}\u{2003}", level: level)]

            case "frac", "dfrac", "tfrac", "cfrac":
                let numerator = parseArgument(level: level, depth: depth)
                let denominator = parseArgument(level: level, depth: depth)
                return Self.wrapped(numerator) + [Run("/", level: level)] + Self.wrapped(denominator)
            case "binom", "dbinom", "tbinom":
                let n = parseArgument(level: level, depth: depth)
                let k = parseArgument(level: level, depth: depth)
                return [Run("(", level: level)] + n + [Run(" choose ", level: level)] + k + [Run(")", level: level)]
            case "sqrt":
                let index = parseOptional(level: level + 1, depth: depth)
                let radicand = parseArgument(level: level, depth: depth)
                return (index ?? []) + [Run("√", level: level)] + Self.wrapped(radicand)

            case "text", "textrm", "textit", "textbf", "texttt", "textsf", "mbox", "emph", "textnormal":
                return parseArgument(level: level, depth: depth, textMode: true)
            case "mathrm", "mathbf", "mathit", "mathsf", "mathtt", "boldsymbol", "bm", "operatorname", "mathnormal",
                 "displaystyle", "textstyle", "scriptstyle", "limits", "nolimits":
                if ["displaystyle", "textstyle", "scriptstyle", "limits", "nolimits"].contains(name) { return [] }
                return parseArgument(level: level, depth: depth)
            case "mathbb", "mathcal", "mathfrak", "mathscr":
                let inner = parseArgument(level: level, depth: depth)
                return inner.map { Run(Self.styledLetters($0.text, style: name), level: $0.level) }

            case "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "biggl", "biggr", "middle":
                while peek() == " " { pos += 1 }
                if peek() == "." { pos += 1; return [] }
                return parseArgument(level: level, depth: depth)

            case "hat", "widehat", "bar", "overline", "vec", "overrightarrow", "dot", "ddot", "tilde", "widetilde", "underline":
                let inner = parseArgument(level: level, depth: depth)
                let mark: String = switch name {
                case "hat", "widehat": "\u{0302}"
                case "bar", "overline": "\u{0305}"
                case "vec", "overrightarrow": "\u{20D7}"
                case "dot": "\u{0307}"
                case "ddot": "\u{0308}"
                case "tilde", "widetilde": "\u{0303}"
                default: "\u{0332}"
                }
                // A combining mark only reads right on a single character.
                let text = inner.map(\.text).joined()
                if text.count == 1 { return [Run(text + mark, level: level)] }
                return inner.map { run in Run(run.text.map { String($0) + mark }.joined(), level: run.level) }
            case "not":
                let inner = parseArgument(level: level, depth: depth)
                return inner.map { Run($0.text + "\u{0338}", level: $0.level) }

            case "begin":
                let environment = readEnvironmentName()
                let body = parseEnvironmentBody(environment, level: level, depth: depth)
                return Self.layout(body, environment: environment, level: level)
            case "end":
                _ = readEnvironmentName()
                return []

            default:
                if let symbol = Self.symbols[name] { return [Run(symbol, level: level)] }
                if Self.operatorNames.contains(name) { return [Run(name, level: level)] }
                return [Run(name, level: level)]   // unknown: its name reads better than nothing
            }
        }

        /// Everything up to the matching `\end{environment}`.
        mutating func parseEnvironmentBody(_ environment: String, level: Int, depth: Int) -> [Run] {
            let start = pos
            let closing = Array("\\end{" + environment + "}")
            var k = pos
            var nesting = 0
            let opening = Array("\\begin{" + environment + "}")
            while k < chars.count {
                if chars[k] == "\\" {
                    if k + opening.count <= chars.count, Array(chars[k..<(k + opening.count)]) == opening { nesting += 1 }
                    if k + closing.count <= chars.count, Array(chars[k..<(k + closing.count)]) == closing {
                        if nesting == 0 { break }
                        nesting -= 1
                    }
                }
                k += 1
            }
            var inner = Parser(chars: Array(chars[start..<k]))
            let runs = inner.parseSequence(level: level, depth: depth + 1, stopAtBrace: false)
            pos = min(chars.count, k + closing.count)
            return runs
        }

        /// Rows on their own lines, cells spaced apart, with the environment's brackets.
        static func layout(_ body: [Run], environment: String, level: Int) -> [Run] {
            let (open, close): (String, String) = switch environment {
            case "pmatrix", "pmatrix*": ("(", ")")
            case "bmatrix", "bmatrix*": ("[", "]")
            case "Bmatrix": ("{", "}")
            case "vmatrix": ("|", "|")
            case "Vmatrix": ("‖", "‖")
            case "cases", "dcases": ("{ ", "")
            default: ("", "")
            }
            let isMatrix = environment.hasSuffix("matrix") || environment.hasSuffix("matrix*") || environment == "array"
            let cellSeparator = isMatrix ? "\u{2003}" : (environment.hasPrefix("cases") || environment == "dcases" ? "\u{2003}" : "")
            var rows: [[Run]] = [[]]
            for run in body {
                let parts = run.text.components(separatedBy: "\n")
                for (index, part) in parts.enumerated() {
                    if index > 0 { rows.append([]) }
                    let cells = part.replacingOccurrences(of: cellMark, with: cellSeparator)
                    if !cells.isEmpty { rows[rows.count - 1].append(Run(cells, level: run.level)) }
                }
            }
            rows = rows.filter { !$0.map(\.text).joined().trimmingCharacters(in: .whitespaces).isEmpty }
            var out: [Run] = []
            for (index, row) in rows.enumerated() {
                if index > 0 { out.append(Run("\n", level: level)) }
                if !open.isEmpty { out.append(Run(open, level: level)) }
                out += row
                if !close.isEmpty { out.append(Run(close, level: level)) }
            }
            return out
        }

        /// `a` stays `a`; `a+b` becomes `(a+b)` so `/` and `√` group correctly.
        static func wrapped(_ runs: [Run]) -> [Run] {
            let text = runs.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            let simple = text.count <= 1 || text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." }
                || (text.first == "(" && text.last == ")")
            guard !simple, let level = runs.first?.level else { return runs }
            return [Run("(", level: level)] + runs + [Run(")", level: level)]
        }

        static func styledLetters(_ text: String, style: String) -> String {
            String(text.map { c -> Character in
                guard let ascii = c.asciiValue, c.isLetter || (style == "mathbb" && c.isNumber) else { return c }
                switch style {
                case "mathbb":
                    let special: [Character: Character] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"]
                    if let s = special[c] { return s }
                    if c.isNumber { return Character(Unicode.Scalar(0x1D7D8 + UInt32(ascii - 48))!) }
                    if c.isUppercase { return Character(Unicode.Scalar(0x1D538 + UInt32(ascii - 65))!) }
                    return Character(Unicode.Scalar(0x1D552 + UInt32(ascii - 97))!)
                case "mathcal", "mathscr":
                    let special: [Character: Character] = ["B": "ℬ", "E": "ℰ", "F": "ℱ", "H": "ℋ", "I": "ℐ", "L": "ℒ",
                                                            "M": "ℳ", "R": "ℛ", "e": "ℯ", "g": "ℊ", "o": "ℴ"]
                    if let s = special[c] { return s }
                    let base: UInt32 = c.isUppercase ? 0x1D49C + UInt32(ascii - 65) : 0x1D4B6 + UInt32(ascii - 97)
                    return Unicode.Scalar(base).map(Character.init) ?? c
                default:   // mathfrak
                    let special: [Character: Character] = ["C": "ℭ", "H": "ℌ", "I": "ℑ", "R": "ℜ", "Z": "ℨ"]
                    if let s = special[c] { return s }
                    let base: UInt32 = c.isUppercase ? 0x1D504 + UInt32(ascii - 65) : 0x1D51E + UInt32(ascii - 97)
                    return Unicode.Scalar(base).map(Character.init) ?? c
                }
            })
        }

        static let operatorNames: Set<String> = [
            "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "coth",
            "log", "ln", "lg", "exp", "lim", "limsup", "liminf", "max", "min", "sup", "inf", "det", "dim", "ker",
            "deg", "gcd", "lcm", "arg", "Pr", "mod", "bmod", "hom", "tr", "rank", "sgn",
        ]

        static let symbols: [String: String] = [
            // Greek
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε", "zeta": "ζ",
            "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν",
            "xi": "ξ", "omicron": "ο", "pi": "π", "varpi": "ϖ", "rho": "ρ", "varrho": "ϱ", "sigma": "σ", "varsigma": "ς",
            "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
            "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ",
            "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
            // Big operators
            "sum": "∑", "prod": "∏", "coprod": "∐", "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮",
            "bigcup": "⋃", "bigcap": "⋂", "bigoplus": "⨁", "bigotimes": "⨂", "bigvee": "⋁", "bigwedge": "⋀",
            // Binary operators
            "pm": "±", "mp": "∓", "times": "×", "div": "÷", "cdot": "·", "ast": "∗", "star": "⋆", "circ": "∘",
            "bullet": "∙", "oplus": "⊕", "ominus": "⊖", "otimes": "⊗", "odot": "⊙", "cup": "∪", "cap": "∩",
            "setminus": "∖", "wedge": "∧", "land": "∧", "vee": "∨", "lor": "∨", "sqcup": "⊔", "sqcap": "⊓",
            "dagger": "†", "ddagger": "‡",
            // Relations
            "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥", "neq": "≠", "ne": "≠", "approx": "≈", "equiv": "≡",
            "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝", "ll": "≪", "gg": "≫", "in": "∈", "notin": "∉",
            "ni": "∋", "subset": "⊂", "supset": "⊃", "subseteq": "⊆", "supseteq": "⊇", "subsetneq": "⊊",
            "mid": "∣", "parallel": "∥", "perp": "⊥", "vdash": "⊢", "models": "⊨", "prec": "≺", "succ": "≻",
            "preceq": "⪯", "succeq": "⪰", "doteq": "≐", "asymp": "≍", "leqslant": "⩽", "geqslant": "⩾",
            "coloneqq": "≔", "triangleq": "≜",
            // Arrows
            "to": "→", "rightarrow": "→", "leftarrow": "←", "gets": "←", "leftrightarrow": "↔", "Rightarrow": "⇒",
            "Leftarrow": "⇐", "Leftrightarrow": "⇔", "implies": "⟹", "impliedby": "⟸", "iff": "⟺", "mapsto": "↦",
            "longrightarrow": "⟶", "longleftarrow": "⟵", "longmapsto": "⟼", "uparrow": "↑", "downarrow": "↓",
            "updownarrow": "↕", "Uparrow": "⇑", "Downarrow": "⇓", "nearrow": "↗", "searrow": "↘",
            "hookrightarrow": "↪", "rightharpoonup": "⇀", "leadsto": "⇝",
            // Delimiters
            "langle": "⟨", "rangle": "⟩", "lceil": "⌈", "rceil": "⌉", "lfloor": "⌊", "rfloor": "⌋",
            "lvert": "|", "rvert": "|", "vert": "|", "lVert": "‖", "rVert": "‖", "Vert": "‖", "lbrace": "{", "rbrace": "}",
            "backslash": "\\",
            // Misc
            "infty": "∞", "partial": "∂", "nabla": "∇", "forall": "∀", "exists": "∃", "nexists": "∄", "neg": "¬",
            "lnot": "¬", "emptyset": "∅", "varnothing": "∅", "angle": "∠", "triangle": "△", "degree": "°",
            "prime": "′", "hbar": "ℏ", "ell": "ℓ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ", "wp": "℘", "top": "⊤",
            "bot": "⊥", "therefore": "∴", "because": "∵", "checkmark": "✓", "square": "□", "blacksquare": "■",
            "Box": "□", "diamond": "⋄", "clubsuit": "♣", "heartsuit": "♡", "spadesuit": "♠",
            "ldots": "…", "dots": "…", "dotsc": "…", "dotsb": "⋯", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
            "colon": ":", "S": "§", "P": "¶", "copyright": "©", "pounds": "£", "euro": "€",
            "imath": "ı", "jmath": "ȷ", "circledR": "®", "complement": "∁",
        ]
    }
}
