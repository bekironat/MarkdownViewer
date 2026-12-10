/// Typographic punctuation: curly quotes, en and em dashes, and ellipses, as in CommonMark's
/// "smart" option. Code, math and HTML are left alone.
enum SmartPunctuation {
    static func apply(_ inlines: [MarkdownInline]) -> [MarkdownInline] {
        var previous: Character = " "
        return apply(inlines, previous: &previous)
    }

    private static func apply(_ inlines: [MarkdownInline], previous: inout Character) -> [MarkdownInline] {
        inlines.map { inline in
            switch inline {
            case .text(let text): return .text(convert(text, previous: &previous))
            case .emphasis(let c): return .emphasis(apply(c, previous: &previous))
            case .strong(let c): return .strong(apply(c, previous: &previous))
            case .strikethrough(let c): return .strikethrough(apply(c, previous: &previous))
            case .mark(let kind, let c): return .mark(kind, apply(c, previous: &previous))
            case .link(let destination, let title, let c):
                return .link(destination: destination, title: title, content: apply(c, previous: &previous))
            case .softBreak, .lineBreak:
                previous = " "
                return inline
            case .code(let code):
                previous = code.last ?? previous
                return inline
            default:
                previous = "x"
                return inline
            }
        }
    }

    /// Characters after which a quote opens rather than closes.
    private static func opensAfter(_ c: Character) -> Bool {
        c.isWhitespace || "([{<—–-/".contains(c)
    }

    static func convert(_ text: String, previous: inout Character) -> String {
        guard text.contains(where: { "\"'-.".contains($0) }) else {
            if let last = text.last { previous = last }
            return text
        }
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(text.utf8.count)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            var emitted: Character = c
            switch c {
            case "\"":
                emitted = opensAfter(previous) ? "“" : "”"
            case "'":
                // An apostrophe in a word ("don't", "Swift's") or after one ("1990s'") closes.
                emitted = opensAfter(previous) && !(i + 1 < chars.count && chars[i + 1].isNumber) ? "‘" : "’"
            case "-" where i + 1 < chars.count && chars[i + 1] == "-":
                var run = 0
                while i + run < chars.count, chars[i + run] == "-" { run += 1 }
                // CommonMark: em dashes where possible, en dashes for the rest of the run.
                let (ems, ens): (Int, Int) = run % 3 == 0 ? (run / 3, 0)
                    : run % 2 == 0 ? (0, run / 2)
                    : run % 3 == 2 ? ((run - 2) / 3, 1) : ((run - 4) / 3, 2)
                out += String(repeating: "—", count: ems) + String(repeating: "–", count: ens)
                i += run
                previous = ens > 0 ? "–" : "—"
                continue
            case "." where i + 2 < chars.count && chars[i + 1] == "." && chars[i + 2] == ".":
                out.append("…")
                i += 3
                previous = "…"
                continue
            default:
                break
            }
            out.append(emitted)
            previous = c == "\"" || c == "'" ? emitted : c
            i += 1
        }
        return out
    }
}
