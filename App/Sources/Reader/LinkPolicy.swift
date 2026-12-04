import SwiftUI

/// What the app does with a link, by scheme. Documents can come from anywhere, so links to
/// other apps are confirmed and links that would run or show arbitrary content are refused.
enum LinkPolicy {
    enum Action: Equatable {
        /// Opens in the app: Markdown in the reader, anything else in the web viewer.
        case web
        /// Handed to the system, which asks itself where it matters (calls, FaceTime).
        case system
        /// Another app's link: ask first, showing where it goes.
        case confirm
        /// Never opened.
        case blocked
        /// A local file: treated like a relative path.
        case file
    }

    static func classify(scheme: String, inRemoteDocument: Bool) -> Action {
        switch scheme.lowercased() {
        case "http", "https": .web
        case "mailto", "tel", "sms", "facetime", "facetime-audio": .system
        case "file": inRemoteDocument ? .blocked : .file
        case "javascript", "data", "blob", "about", "vbscript": .blocked
        default: .confirm
        }
    }
}

extension View {
    /// Asks before a link opens another app, showing the full link.
    func externalLinkConfirmation(_ url: Binding<URL?>) -> some View {
        modifier(ExternalLinkConfirmation(url: url))
    }
}

private struct ExternalLinkConfirmation: ViewModifier {
    @Binding var url: URL?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert("Open Another App?", isPresented: Binding(get: { url != nil }, set: { if !$0 { url = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Open") { if let url { openURL(url) } }
        } message: {
            Text("This link leaves Markdown Viewer:\n\(url?.absoluteString ?? "")")
        }
    }
}
