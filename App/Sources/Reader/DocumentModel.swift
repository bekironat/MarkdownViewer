import Foundation
import MarkdownCore
import Observation

@MainActor
@Observable
final class DocumentModel {
    enum State {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var document = MarkdownDocument(blocks: [], anchors: [:], outline: [])
    private(set) var title = ""
    /// Lower-cased searchable text per top-level block.
    private var searchTexts: [String] = []

    func load(_ url: URL) async {
        title = url.deletingPathExtension().lastPathComponent
        do {
            let result = try await Task.detached(priority: .userInitiated) { () throws -> (MarkdownDocument, [String]) in
                let text = try LibraryStore.readText(at: url)
                let doc = MarkdownParser.parse(text)
                return (doc, doc.blocks.map { SearchText.fold($0.plainText) })
            }.value
            document = result.0
            searchTexts = result.1
            if let docTitle = document.title, !docTitle.isEmpty { title = docTitle }
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Indexes of blocks containing `query`, in document order.
    func search(_ query: String) -> [Int] {
        let q = SearchText.fold(query.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        return searchTexts.indices.filter { searchTexts[$0].contains(q) }
    }

    func blockIndex(forAnchor anchor: String) -> Int? {
        let decoded = anchor.removingPercentEncoding ?? anchor
        if let i = document.anchors[decoded] { return i }
        if let i = document.anchors[decoded.lowercased()] { return i }
        return document.anchors[Slugger.baseSlug(decoded)]
    }

    /// The outline item whose section contains `block`.
    func currentOutlineItem(at block: Int?) -> OutlineItem? {
        guard let block else { return nil }
        return document.outline.last(where: { $0.blockIndex <= block })
    }
}

/// Remembers the reading position per file.
enum ReadingPositions {
    static func key(_ url: URL) -> String { "position:" + url.standardizedFileURL.path }
    static func load(_ url: URL) -> Int? { UserDefaults.standard.object(forKey: key(url)) as? Int }
    static func save(_ block: Int?, for url: URL) {
        if let block, block > 0 { UserDefaults.standard.set(block, forKey: key(url)) }
        else { UserDefaults.standard.removeObject(forKey: key(url)) }
    }
}

/// Case-, diacritic- and width-insensitive matching that also treats Turkish dotless ı as i,
/// so a query typed on any keyboard finds the text.
enum SearchText {
    nonisolated static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "ı", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    nonisolated static func matches(_ text: String, _ query: String) -> Bool {
        fold(text).contains(fold(query))
    }
}
