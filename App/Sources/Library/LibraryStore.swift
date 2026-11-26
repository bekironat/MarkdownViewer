import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct DocumentRef: Hashable {
    var url: URL
    var fragment: String?
}

enum Route: Hashable {
    case document(DocumentRef)
    case folder(URL)
    case web(URL)
}

/// A Markdown document opened from the web.
struct RemoteRecent: Codable, Identifiable, Hashable {
    var url: URL
    var title: String
    var lastOpened: Date
    var id: URL { url }
}

struct RecentItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var bookmark: Data
    var isFolder: Bool
    var lastOpened: Date
}

extension UTType {
    static let markdown = UTType("net.daringfireball.markdown") ?? UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
}

/// Files the app knows about: bundled samples, the app's Documents folder (visible in the Files app),
/// and security-scoped bookmarks to files and folders opened from elsewhere.
@MainActor
@Observable
final class LibraryStore {
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdx", "txt", "text"]

    private(set) var samples: [URL] = []
    private(set) var localFiles: [URL] = []
    private(set) var recents: [RecentItem] = []
    private(set) var remoteRecents: [RemoteRecent] = []

    private let defaults = UserDefaults.standard
    private var accessedFolders: [URL] = []

    init() {
        samples = (Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "Samples") ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if let data = defaults.data(forKey: "recents"), let items = try? JSONDecoder().decode([RecentItem].self, from: data) {
            recents = items
        }
        if let data = defaults.data(forKey: "remoteRecents"),
           let items = try? JSONDecoder().decode([RemoteRecent].self, from: data) {
            remoteRecents = items
        }
        reloadLocalFiles()
    }

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func reloadLocalFiles() {
        localFiles = Self.markdownFiles(in: Self.documentsDirectory)
    }

    static func markdownFiles(in folder: URL, limit: Int = 2000) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            guard markdownExtensions.contains(url.pathExtension.lowercased()) else { continue }
            files.append(url)
            if files.count >= limit { break }
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    // MARK: Recents

    func noteOpened(_ url: URL, isFolder: Bool = false) {
        // Files inside the app container or bundle don't need bookmarks.
        if url.path.hasPrefix(Self.documentsDirectory.path) || url.path.hasPrefix(Bundle.main.bundlePath) { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing && !isFolder { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        recents.removeAll { item in
            item.isFolder == isFolder && (try? resolve(item, startAccess: false))?.standardizedFileURL.path == url.standardizedFileURL.path
        }
        recents.insert(RecentItem(name: url.lastPathComponent, bookmark: bookmark, isFolder: isFolder, lastOpened: .now), at: 0)
        if recents.count > 30 { recents.removeLast(recents.count - 30) }
        if isFolder { accessedFolders.append(url) }
        save()
    }

    func noteOpenedRemote(_ url: URL, title: String) {
        remoteRecents.removeAll { $0.url == url }
        remoteRecents.insert(RemoteRecent(url: url, title: title, lastOpened: .now), at: 0)
        if remoteRecents.count > 30 { remoteRecents.removeLast(remoteRecents.count - 30) }
        if let data = try? JSONEncoder().encode(remoteRecents) { defaults.set(data, forKey: "remoteRecents") }
    }

    func remove(_ item: RemoteRecent) {
        remoteRecents.removeAll { $0.id == item.id }
        if let data = try? JSONEncoder().encode(remoteRecents) { defaults.set(data, forKey: "remoteRecents") }
    }

    func remove(_ item: RecentItem) {
        recents.removeAll { $0.id == item.id }
        save()
    }

    /// Resolves a bookmark. Folders keep their security scope open for the app's lifetime so
    /// files inside them (and relative links between them) can be read.
    func resolve(_ item: RecentItem, startAccess: Bool = true) throws -> URL {
        var stale = false
        let url = try URL(resolvingBookmarkData: item.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if startAccess, item.isFolder, !accessedFolders.contains(url) {
            if url.startAccessingSecurityScopedResource() { accessedFolders.append(url) }
        }
        if stale, startAccess, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil),
           let i = recents.firstIndex(where: { $0.id == item.id }) {
            recents[i].bookmark = fresh
            save()
        }
        return url
    }

    private func save() {
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: "recents") }
    }

    /// Reads a document, using its security scope (or an open folder scope) if needed.
    nonisolated static func readText(at url: URL) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        var coordinatorError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinatorError { throw coordinatorError }
        let data = try result.get()
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf16) { return text }
        return String(decoding: data, as: UTF8.self)
    }
}

@MainActor
@Observable
final class Router {
    var path = NavigationPath()

    func open(_ ref: DocumentRef) {
        path.append(Route.document(ref))
    }

    func openWeb(_ url: URL) {
        path.append(Route.web(url))
    }

    func openFolder(_ url: URL) {
        path.append(Route.folder(url))
    }

    func reset(to route: Route) {
        path = NavigationPath()
        path.append(route)
    }
}
