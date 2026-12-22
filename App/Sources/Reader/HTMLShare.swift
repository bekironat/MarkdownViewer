import CoreTransferable
import Foundation
import MarkdownCore
import UniformTypeIdentifiers

/// The document as a web page for the share sheet, written only once a destination is picked.
struct HTMLShare: Transferable {
    let document: MarkdownDocument
    let title: String
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .html) { share in
            let folder = FileManager.default.temporaryDirectory.appending(path: "HTMLShare/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: share.fileName)
            let page = share.document.htmlPage(title: share.title, options: HTMLOptions(baseURL: share.url))
            try Data(page.utf8).write(to: file)
            return SentTransferredFile(file)
        }
    }

    /// The title, without what a file name can't hold.
    private var fileName: String {
        var name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines))
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        // File names are limited to 255 bytes, not characters.
        while name.utf8.count > 200 { name.removeLast() }
        return (name.isEmpty ? "Document" : name) + ".html"
    }
}
