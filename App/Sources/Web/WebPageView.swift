import MarkdownCore
import SwiftUI
import WebKit

/// In-app viewer for links that aren't Markdown: web pages, PDFs, images, audio and video,
/// remote or local. Markdown links tapped inside a page open back in the reader.
struct WebPageView: View {
    let url: URL

    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var model: WebPageModel?
    @State private var pendingExternalURL: URL?

    var body: some View {
        ZStack(alignment: .top) {
            if let model {
                WebViewContainer(webView: model.webView)
                    .ignoresSafeArea(edges: .bottom)
                if model.isLoading {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .frame(height: 2)
                }
                if let error = model.errorMessage {
                    ContentUnavailableView {
                        Label("Couldn't Load Page", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error + "\n\n" + (model.currentURL ?? url).absoluteString)
                    } actions: {
                        Button("Try Again") { model.reload() }.buttonStyle(.borderedProminent)
                    }
                    .background(Color(uiColor: .systemBackground))
                }
            }
        }
        .navigationTitle(model?.title.isEmpty == false ? model!.title : fallbackTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .externalLinkConfirmation($pendingExternalURL)
        .task {
            guard model == nil else { return }
            let page = WebPageModel(autoplay: WebPageModel.isMedia(url))
            page.onOpenMarkdown = { [router] document, fragment in router.open(DocumentRef(url: document, fragment: fragment)) }
            page.onOpenExternal = { url in
                switch LinkPolicy.classify(scheme: url.scheme ?? "", inRemoteDocument: true) {
                case .system: openURL(url)
                case .confirm: pendingExternalURL = url
                case .web, .blocked, .file: break
                }
            }
            page.load(url)
            model = page
        }
    }

    private var fallbackTitle: String {
        // PDFs and media have no page title; their file name says more than the host.
        url.isFileURL || !url.pathExtension.isEmpty ? url.lastPathComponent : (url.host ?? url.absoluteString)
    }

    private var pageURL: URL { model?.currentURL ?? url }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model?.reload() } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Reload")
            Menu {
                if !pageURL.isFileURL {
                    Button { openURL(pageURL) } label: { Label("Open in Safari", systemImage: "safari") }
                }
                ShareLink(item: pageURL) { Label("Share", systemImage: "square.and.arrow.up") }
                Button { UIPasteboard.general.url = pageURL } label: { Label("Copy Link", systemImage: "link") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button { model?.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                .disabled(model?.canGoBack != true)
                .accessibilityLabel("Previous page")
            Button { model?.webView.goForward() } label: { Image(systemName: "chevron.forward") }
                .disabled(model?.canGoForward != true)
                .accessibilityLabel("Next page")
            Spacer()
        }
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
@Observable
final class WebPageModel: NSObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    private(set) var title = ""
    private(set) var progress = 0.0
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var currentURL: URL?
    private(set) var errorMessage: String?

    /// Called for Markdown links tapped inside the page.
    var onOpenMarkdown: ((URL, String?) -> Void)?
    /// Called for schemes WebKit can't show (mailto:, tel:, App Store links…).
    var onOpenExternal: ((URL) -> Void)?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var initialURL: URL?

    static let mediaExtensions: Set<String> = ["mp4", "m4v", "mov", "webm", "mp3", "m4a", "aac", "wav", "ogg", "oga", "flac"]

    static func isMedia(_ url: URL) -> Bool { mediaExtensions.contains(url.pathExtension.lowercased()) }

    /// `autoplay`: the user tapped a link to a media file, so play it; pages still need a tap.
    init(autoplay: Bool) {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = autoplay ? [] : .all
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
        webView.isInspectable = true
        #endif
        // KVO fires on the main thread for WKWebView properties.
        observations = [
            webView.observe(\.title) { [weak self] web, _ in MainActor.assumeIsolated { self?.title = web.title ?? "" } },
            webView.observe(\.estimatedProgress) { [weak self] web, _ in MainActor.assumeIsolated { self?.progress = web.estimatedProgress } },
            webView.observe(\.isLoading) { [weak self] web, _ in MainActor.assumeIsolated { self?.isLoading = web.isLoading } },
            webView.observe(\.canGoBack) { [weak self] web, _ in MainActor.assumeIsolated { self?.canGoBack = web.canGoBack } },
            webView.observe(\.canGoForward) { [weak self] web, _ in MainActor.assumeIsolated { self?.canGoForward = web.canGoForward } },
            webView.observe(\.url) { [weak self] web, _ in MainActor.assumeIsolated { if let url = web.url { self?.currentURL = url } } },
        ]
    }

    func load(_ url: URL) {
        initialURL = url
        currentURL = url
        errorMessage = nil
        if url.isFileURL {
            // Allow the page to load sibling resources (stylesheets, images) from its folder.
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    func reload() {
        errorMessage = nil
        if webView.url != nil { webView.reload() } else if let initialURL { load(initialURL) }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        let scheme = url.scheme?.lowercased() ?? ""
        let mainFrame = navigationAction.targetFrame?.isMainFrame != false
        guard ["http", "https", "file", "about", "data", "blob"].contains(scheme) else {
            // Other apps open only from a tap, never from a script or redirect.
            if navigationAction.navigationType == .linkActivated { onOpenExternal?(url) }
            return .cancel
        }
        // A whole page made from a data:/blob: URL could pass itself off as any site.
        if mainFrame, scheme == "data" || scheme == "blob" { return .cancel }
        // A tapped link to Markdown goes to the reader, not to WebKit's plain-text view.
        if navigationAction.navigationType == .linkActivated, mainFrame {
            if let document = RemoteMarkdown.documentURL(for: url) {
                onOpenMarkdown?(document, url.fragment)
                return .cancel
            }
            if url.isFileURL, LibraryStore.markdownExtensions.contains(url.pathExtension.lowercased()) {
                onOpenMarkdown?(url, url.fragment)
                return .cancel
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        // Servers that label Markdown correctly get the reader even when the URL has no .md extension.
        if navigationResponse.isForMainFrame, let type = navigationResponse.response.mimeType?.lowercased(),
           type == "text/markdown" || type == "text/x-markdown", let url = navigationResponse.response.url,
           webView.backForwardList.currentItem != nil {
            onOpenMarkdown?(url, nil)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    private func record(_ error: Error) {
        let nsError = error as NSError
        // Cancelled loads, policy interruptions (we redirected a Markdown link) and media handed to
        // the player aren't failures.
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain", [102, 204].contains(nsError.code) { return }
        errorMessage = error.localizedDescription
    }

    // MARK: WKUIDelegate

    /// `target="_blank"` links open in this same view. Pop-ups a script opens on its own are dropped.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
