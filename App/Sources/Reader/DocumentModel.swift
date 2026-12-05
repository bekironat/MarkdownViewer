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

    /// The source last loaded, so a parse option can change without fetching it again.
    private var source: String?
    private var options: MarkdownParser.Options = []

    func load(_ url: URL, reload: Bool = false, options: MarkdownParser.Options = []) async {
        self.options = options
        if document.blocks.isEmpty { title = url.deletingPathExtension().lastPathComponent }
        do {
            let text = RemoteMarkdown.isRemote(url)
                ? try await RemoteLoader.text(at: url, reload: reload)
                : try await Task.detached(priority: .userInitiated) { try LibraryStore.readText(at: url) }.value
            source = text
            try await parse(text, options: options)
        } catch is CancellationError {
            return
        } catch {
            // A failed reload keeps the document that's already on screen.
            if case .loaded = state, reload { return }
            state = .failed(error.localizedDescription)
        }
    }

    /// Parses the loaded source again with new options.
    func reparse(options: MarkdownParser.Options) async {
        guard let source, options != self.options else { return }
        self.options = options
        try? await parse(source, options: options)
    }

    private func parse(_ text: String, options: MarkdownParser.Options) async throws {
        let parse = Task.detached(priority: .userInitiated) { () -> (MarkdownDocument, [String]) in
            let doc = MarkdownParser.parse(text, options: options)
            return (doc, doc.blocks.map { SearchText.fold($0.plainText) })
        }
        // Leaving the reader cancels this task; pass that on so a long parse stops too.
        let result = await withTaskCancellationHandler { await parse.value } onCancel: { parse.cancel() }
        try Task.checkCancellation()
        document = result.0
        searchTexts = result.1
        if let docTitle = document.title, !docTitle.isEmpty { title = docTitle }
        state = .loaded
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
    static func key(_ url: URL) -> String {
        RemoteMarkdown.isRemote(url) ? "position:" + url.absoluteString : "position:" + url.standardizedFileURL.path
    }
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

/// Downloads Markdown from the web. Uses the shared URL cache, so a document read once
/// stays readable offline.
enum RemoteLoader {
    static let maxBytes = 10 * 1024 * 1024

    struct LoadError: LocalizedError {
        let errorDescription: String?
    }

    static func text(at url: URL, reload: Bool = false) async throws -> String {
        var request = URLRequest(url: url, cachePolicy: reload ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                                 timeoutInterval: 20)
        request.setValue("text/markdown, text/plain;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            // Stops reading once the body passes the limit instead of buffering all of it.
            (data, response) = try await LimitedDownload.data(for: request, maxBytes: maxBytes)
        } catch is LimitedDownload.TooLarge {
            throw LoadError(errorDescription: "This document is larger than 10 MB.")
        } catch let error as URLError where !reload && [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                                         .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(error.code) {
            // Offline: fall back to a cached copy if we have one.
            request.cachePolicy = .returnCacheDataDontLoad
            guard let cached = try? await URLSession.shared.data(for: request) else { throw error }
            (data, response) = cached
        }
        if let http = response as? HTTPURLResponse {
            switch http.statusCode {
            case 200..<300: break
            case 404: throw LoadError(errorDescription: "The server couldn't find this document (404).")
            case 401, 403: throw LoadError(errorDescription: "This document isn't public (\(http.statusCode)).")
            default: throw LoadError(errorDescription: "The server returned an error (\(http.statusCode)).")
            }
            if let type = http.mimeType?.lowercased(), type == "text/html" || type == "application/xhtml+xml" {
                throw LoadError(errorDescription: "This link opens a web page, not a Markdown file.")
            }
        }
        guard data.count <= maxBytes else { throw LoadError(errorDescription: "This document is larger than 10 MB.") }
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(decoding: data, as: UTF8.self)
    }
}
