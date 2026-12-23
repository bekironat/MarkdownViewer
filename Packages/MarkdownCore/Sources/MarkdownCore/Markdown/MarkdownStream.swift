import Foundation

/// Parses Markdown that arrives a piece at a time: a chat reply streaming in, a file being
/// downloaded, or text being typed at the end of an editor.
///
/// After every change `document` equals `MarkdownParser.parse(text, options:)`, but only the
/// unfinished end of the text is parsed again. Blocks that can no longer change are *committed*:
/// they keep their index and value, so a view showing them doesn't redraw them.
///
/// Appending text can only change the last two top-level blocks (a paragraph can become a
/// setext heading or a definition term that joins the list above it). Everything before them is
/// committed, except while an HTML container such as `<details>` is still open (a later closing
/// tag would gather the blocks in between) or while the document may still turn out to open
/// with front matter. A link reference or footnote defined later than the text that uses it
/// re-converts the committed blocks, without parsing their source again.
///
/// ```swift
/// var stream = MarkdownStream()
/// for await chunk in reply { stream.append(chunk); show(stream.document) }
/// ```
public struct MarkdownStream: Sendable {
    /// The options every parse uses.
    public let options: MarkdownParser.Options
    /// Everything received so far.
    public private(set) var text = ""
    /// The parse of `text`.
    public private(set) var document = MarkdownDocument(blocks: [], anchors: [:], outline: [])
    /// How many top-level blocks are final. `document.blocks[..<committedBlockCount]` won't change
    /// while text is only appended.
    public var committedBlockCount: Int { committed.blocks.count }

    /// UTF-8 offset in `text` where the uncommitted text starts.
    private var tailOffset = 0
    /// Length of `text` when blocks were last committed; edits after it keep the commits.
    private var lastCommitLength = 0
    private var frontMatterDecided = false
    private var frontMatter: (language: String, text: String, title: String?)?
    private var committed = Committed()
    /// Inline content of the uncommitted blocks, by source text. A long list or table stays
    /// uncommitted while it grows, and only its last item or row is new.
    private var tailInlines: [String: [MarkdownInline]] = [:]
    /// What `tailInlines` was parsed with.
    private var tailParser: InlineParser?

    /// The finished part of the document, plus what converting the rest needs to continue from.
    private struct Committed: Sendable {
        var raw: [RawBlock] = []
        var blocks: [MarkdownBlock] = []
        var anchors: [String: Int] = [:]
        var outline: [OutlineItem] = []
        var slugger = Slugger()
        /// Link references and footnotes defined in the committed text (the first definition wins).
        var references: [String: LinkReference] = [:]
        var footnotes: [String: [RawBlock]] = [:]
        var abbreviations = Abbreviations()
        /// What `blocks` were converted with; when the whole document's set differs, they're redone.
        var convertedReferences: [String: LinkReference] = [:]
        var convertedFootnotes: Set<String> = []
        var convertedAbbreviations = Abbreviations()
    }

    /// Creates an empty stream.
    public init(options: MarkdownParser.Options = []) {
        self.options = options
        // Without extended syntax there is no front matter to wait for.
        frontMatterDecided = options.contains(.noExtendedSyntax)
    }

    /// Creates a stream that has already received `text`.
    public init(_ text: String, options: MarkdownParser.Options = []) {
        self.init(options: options)
        append(text)
    }

    /// Adds text to the end and updates `document`.
    public mutating func append(_ more: String) {
        guard !more.isEmpty else { return }
        text += more
        refresh()
    }

    /// Replaces the text. Committed blocks are kept when the change comes after the text they were
    /// committed from (typing at the end of a document); otherwise the text is parsed afresh.
    public mutating func update(to newText: String) {
        let old = text.utf8, new = newText.utf8
        if new.count >= lastCommitLength, new.prefix(lastCommitLength).elementsEqual(old.prefix(lastCommitLength)) {
            guard new.count != old.count || !new.elementsEqual(old) else { return }
            text = newText
            refresh()
        } else {
            self = MarkdownStream(newText, options: options)
        }
    }

    // MARK: - Parsing

    private mutating func refresh() {
        let split = Self.splitLines(text.utf8.dropFirst(tailOffset), atDocumentStart: tailOffset == 0)
        let lines = split.lines

        if !frontMatterDecided {
            switch Self.frontMatterState(lines, complete: split.complete) {
            case .undecided:
                // The opening `---` may still become front matter: parse everything each time.
                document = MarkdownParser.parse(text, options: options)
                return
            case .absent:
                frontMatterDecided = true
            case .present(let found, let lineCount):
                frontMatterDecided = true
                frontMatter = found
                committed.blocks = [.frontMatter(language: found.language, text: found.text)]
                tailOffset += split.offsets[lineCount]
                lastCommitLength = text.utf8.count
                refresh()
                return
            }
        }

        var parser = BlockParser()
        parser.options = options
        parser.topLevelStarts = []
        var raws = parser.parseBlocks(lines[...])
        let starts = parser.topLevelStarts ?? []
        let references = committed.references.merging(parser.references) { first, _ in first }
        let footnotes = committed.footnotes.merging(parser.footnotes) { first, _ in first }
        var abbreviations = committed.abbreviations
        abbreviations.merge(parser.abbreviations)
        let inlineParser = InlineParser(references: references, footnotes: Set(footnotes.keys), abbreviations: abbreviations,
                                        options: options)
        if references != committed.convertedReferences || Set(footnotes.keys) != committed.convertedFootnotes
            || abbreviations != committed.convertedAbbreviations {
            reconvertCommitted(with: inlineParser)
        }

        if tailParser?.isEquivalent(to: inlineParser) != true { tailInlines = [:] }
        tailParser = inlineParser

        let count = commitCount(raws, starts: starts, complete: split.complete)
        if count > 0 {
            // Parse the committed lines on their own to learn which references and footnotes they
            // define; they must split into exactly the same blocks.
            var chunkParser = BlockParser()
            chunkParser.options = options
            if chunkParser.parseBlocks(lines[..<starts[count]]).count == count {
                committed.references.merge(chunkParser.references) { first, _ in first }
                committed.footnotes.merge(chunkParser.footnotes) { first, _ in first }
                committed.abbreviations.merge(chunkParser.abbreviations)
                let newRaws = Array(raws[..<count])
                var converter = BlockConverter(inlineParser: inlineParser, known: tailInlines)
                for block in converter.convertBlocks(newRaws, slugger: &committed.slugger) {
                    Self.append(block, to: &committed.blocks, anchors: &committed.anchors,
                                outline: &committed.outline, options: options)
                }
                committed.raw += newRaws
                raws.removeFirst(count)
                tailOffset += split.offsets[starts[count]]
                lastCommitLength = text.utf8.count
            }
        }

        var blocks = committed.blocks, anchors = committed.anchors, outline = committed.outline
        var slugger = committed.slugger
        var converter = BlockConverter(inlineParser: inlineParser, known: tailInlines)
        for block in converter.convertBlocks(raws, slugger: &slugger) {
            Self.append(block, to: &blocks, anchors: &anchors, outline: &outline, options: options)
        }
        let mainCount = blocks.count
        MarkdownParser.appendFootnotes(footnotes, to: &blocks, anchors: &anchors, outline: &outline,
                                       converter: &converter, slugger: &slugger)
        tailInlines = converter.used
        if let transform = MarkdownParser.inlineTransform(for: options) {
            for i in mainCount..<blocks.count { blocks[i] = blocks[i].mappingInlines(transform) }
        }
        document = MarkdownDocument(blocks: blocks, anchors: anchors, outline: outline, metadataTitle: frontMatter?.title)
    }

    /// How many leading blocks of the uncommitted text are final.
    private func commitCount(_ raws: [RawBlock], starts: [Int], complete: Int) -> Int {
        guard raws.count > 2, starts.count == raws.count else { return 0 }
        let balanced = BlockConverter.balancedPrefixes(in: raws)
        var k = raws.count - 2
        // The first block left uncommitted must start on a finished line.
        while k > 0, !(balanced[k] && starts[k] < complete) { k -= 1 }
        return k
    }

    /// Converts the committed blocks again: a link reference or footnote defined further down
    /// changes how their text reads.
    private mutating func reconvertCommitted(with inlineParser: InlineParser) {
        var blocks: [MarkdownBlock] = []
        var anchors: [String: Int] = [:], outline: [OutlineItem] = []
        if let frontMatter { blocks.append(.frontMatter(language: frontMatter.language, text: frontMatter.text)) }
        var slugger = Slugger()
        var converter = BlockConverter(inlineParser: inlineParser)
        for block in converter.convertBlocks(committed.raw, slugger: &slugger) {
            Self.append(block, to: &blocks, anchors: &anchors, outline: &outline, options: options)
        }
        committed.blocks = blocks
        committed.anchors = anchors
        committed.outline = outline
        committed.slugger = slugger
        committed.convertedReferences = inlineParser.references
        committed.convertedFootnotes = inlineParser.footnotes
        committed.convertedAbbreviations = inlineParser.abbreviations
    }

    /// Adds one converted top-level block the way `MarkdownParser.parse(_:options:)` would.
    private static func append(
        _ converted: MarkdownBlock, to blocks: inout [MarkdownBlock],
        anchors: inout [String: Int], outline: inout [OutlineItem], options: MarkdownParser.Options
    ) {
        var block = converted.limitingNesting(to: MarkdownParser.maxBlockNesting)
        let index = blocks.count
        let outlineCount = outline.count
        MarkdownParser.collectAnchors(in: block, index: index, anchors: &anchors, outline: &outline)
        if let transform = MarkdownParser.inlineTransform(for: options) {
            block = block.mappingInlines(transform)
            if case .heading(_, let content, _) = block {
                for i in outlineCount..<outline.count { outline[i].title = content.plainText }
            }
        }
        blocks.append(block)
    }

    // MARK: - Lines

    /// Splits text into lines like `MarkdownParser.normalizeLines`, with each line's UTF-8 offset.
    /// `complete` counts the lines whose end is known: the last line may still grow, and a
    /// trailing `\r` may turn out to be half of `\r\n`.
    static func splitLines(_ bytes: Substring.UTF8View, atDocumentStart: Bool) -> (lines: [String], offsets: [Int], complete: Int) {
        let bytes = Array(bytes)
        var lines: [String] = [], offsets: [Int] = []
        var start = 0, i = 0
        var trailingCR = false
        if atDocumentStart, bytes.starts(with: [0xEF, 0xBB, 0xBF]) { start = 3; i = 3 }
        func addLine(_ end: Int) {
            lines.append(MarkdownParser.expandLeadingTabs(String(decoding: bytes[start..<end], as: UTF8.self)))
            offsets.append(lines.count == 1 ? 0 : start)
        }
        while i < bytes.count {
            switch bytes[i] {
            case 0x0A:
                addLine(i); i += 1; start = i
            case 0x0D:
                addLine(i)
                if i + 1 == bytes.count { trailingCR = true }
                i += i + 1 < bytes.count && bytes[i + 1] == 0x0A ? 2 : 1
                start = i
            default:
                i += 1
            }
        }
        addLine(bytes.count)
        offsets.append(bytes.count)
        return (lines, offsets, lines.count - 1 - (trailingCR ? 1 : 0))
    }

    // MARK: - Front matter

    private enum FrontMatterState {
        case undecided, absent
        case present((language: String, text: String, title: String?), lineCount: Int)
    }

    private static func frontMatterState(_ lines: [String], complete: Int) -> FrontMatterState {
        guard complete > 0 else { return .undecided }
        let opener = lines[0].trimmingCharacters(in: .whitespaces)
        guard opener == "---" || opener == "+++" else { return .absent }
        var finished = Array(lines[..<complete])
        if let found = FrontMatter.extract(from: &finished) {
            return .present(found, lineCount: complete - finished.count)
        }
        if complete > 1, !FrontMatter.isKeyValue(lines[1], yaml: opener == "---") { return .absent }
        return .undecided
    }
}
