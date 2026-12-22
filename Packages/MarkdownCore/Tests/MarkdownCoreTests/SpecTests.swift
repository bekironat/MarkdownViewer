import Foundation
import Testing
@testable import MarkdownCore

/// Runs the CommonMark 0.31.2 spec examples and the GFM 0.29 extension examples (tables, task
/// lists, strikethrough, autolinks) through the parser and compares the HTML with the spec's.
///
/// The parser adds extensions and draws HTML natively, so some examples are expected to differ.
/// Their numbers are listed in `Spec/*-known-failures.txt`. The test fails when an example that
/// passed starts failing (a regression), or when a listed example now passes (remove it from the
/// list). After an intended change, rewrite the lists and check the diff before committing:
///
///     SPEC_RECORD=1 swift test --filter SpecTests
@Suite("Spec conformance")
struct SpecTests {
    struct Example: Decodable {
        let example: Int
        let section: String
        let markdown: String
        let html: String
    }

    static let directory = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Spec")
    static let isRecording = ProcessInfo.processInfo.environment["SPEC_RECORD"] != nil

    @Test func commonMark() throws {
        try check(examples: "commonmark-0.31.2.json", knownFailures: "commonmark-known-failures.txt", name: "CommonMark 0.31.2")
    }

    /// With every extension off, only raw HTML (drawn natively) should still differ.
    @Test func commonMarkStrict() throws {
        try check(examples: "commonmark-0.31.2.json", knownFailures: "commonmark-strict-known-failures.txt",
                  name: "CommonMark 0.31.2 (strict)", options: .strictCommonMark)
    }

    @Test func gfmExtensions() throws {
        // Bare `www.` links get `https://`, not GitHub's `http://`, on purpose.
        try check(examples: "gfm-0.29-extensions.json", knownFailures: "gfm-known-failures.txt", name: "GFM 0.29 extensions") {
            $0.replacingOccurrences(of: "href=\"http://www.", with: "href=\"https://www.")
        }
    }

    /// `adjustExpected` changes the spec's HTML where the parser differs from it by design.
    private func check(examples file: String, knownFailures listFile: String, name: String,
                       options: MarkdownParser.Options = [], adjustExpected: (String) -> String = { $0 }) throws {
        let data = try Data(contentsOf: Self.directory.appending(path: file))
        let examples = try JSONDecoder().decode([Example].self, from: data)
        let listURL = Self.directory.appending(path: listFile)
        let known = Self.readList(listURL)

        var failing: [Example] = []
        for example in examples {
            let actual = Self.html(example.markdown, options: options)
            if normalizeSpecHTML(actual) != normalizeSpecHTML(adjustExpected(example.html)) { failing.append(example) }
        }
        let failingNumbers = Set(failing.map(\.example))
        let passed = examples.count - failing.count
        let percent = Double(passed) / Double(examples.count) * 100
        print("\(name): \(passed) of \(examples.count) examples pass (\(String(format: "%.1f", percent))%)")

        if Self.isRecording {
            try Self.writeList(failing, to: listURL, name: name)
            return
        }
        for example in failing where !known.contains(example.example) {
            let actual = Self.html(example.markdown, options: options)
            Issue.record("""
            \(name) example \(example.example) (\(example.section)) no longer passes.
            Markdown: \(example.markdown.debugDescription)
            Expected: \(example.html.debugDescription)
            Actual:   \(actual.debugDescription)
            """)
        }
        let fixed = known.subtracting(failingNumbers).sorted()
        if !fixed.isEmpty {
            Issue.record("\(name) examples \(fixed.map(String.init).joined(separator: ", ")) now pass: remove them from Spec/\(listFile), or run with SPEC_RECORD=1.")
        }
    }

    /// The public export, without what it adds to the specs' HTML (heading IDs, code colours, and
    /// leaving out raw HTML and unsafe links).
    static func html(_ markdown: String, options: MarkdownParser.Options) -> String {
        HTMLWriter.write(MarkdownParser.parse(markdown, options: options).blocks,
                         options: HTMLOptions(highlightsCode: false), mode: .spec)
    }

    /// Example numbers, one per line; text after `#` is a comment.
    static func readList(_ url: URL) -> Set<Int> {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Set(text.split(separator: "\n").compactMap { line in
            Int(line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespaces))
        })
    }

    static func writeList(_ failing: [Example], to url: URL, name: String) throws {
        var text = """
        # \(name) examples the parser is known not to match, with their spec section.
        # Rewrite with: SPEC_RECORD=1 swift test --filter SpecTests

        """
        for example in failing.sorted(by: { $0.example < $1.example }) {
            text += "\(example.example)  # \(example.section)\n"
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// Makes two HTML fragments comparable: line breaks between tags and around the output are
/// ignored, and `<br>`/`<hr>` match their self-closing forms. Everything else must match.
func normalizeSpecHTML(_ html: String) -> String {
    var text = html
    text = text.replacingOccurrences(of: #">\s*\n\s*<"#, with: "><", options: .regularExpression)
    text = text.replacingOccurrences(of: "<br>", with: "<br />")
    text = text.replacingOccurrences(of: "<hr>", with: "<hr />")
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}
