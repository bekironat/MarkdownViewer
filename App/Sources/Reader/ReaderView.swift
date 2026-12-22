import MarkdownRendering
import MarkdownCore
import SwiftUI

struct ScrollRequest: Equatable {
    let block: Int
    let animated: Bool
    let token = UUID()
}

struct ReaderView: View {
    let ref: DocumentRef

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var systemOpenURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var model = DocumentModel()
    @State private var scrollRequest: ScrollRequest?
    /// Reference type so scroll updates don't re-render the whole reader; only the outline observes it.
    @State private var position = ScrollPositionTracker()
    @State private var backStack: [Int] = []
    @State private var showOutline = false
    @State private var findVisible = false
    @State private var findQuery = ""
    @State private var activeSearchTerm = ""
    @State private var matches: [Int] = []
    @State private var matchIndex = 0
    @State private var linkError: String?
    /// A link to another app, waiting for the reader to confirm it.
    @State private var pendingExternalURL: URL?
    /// False until the saved position has been restored, so leaving early doesn't overwrite it.
    @State private var positionRestored = false
    /// The whole document as one text, for selections that span several blocks.
    @State private var showSelectableText = false

    var body: some View {
        content
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .inspector(isPresented: $showOutline) {
                if showOutline {
                    OutlineView(items: model.document.outline, position: position,
                                onSelect: { item in
                                    jump(to: item.blockIndex, recordHistory: true)
                                    if sizeClass == .compact { showOutline = false }
                                },
                                onClose: sizeClass == .compact ? { showOutline = false } : nil)
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 420)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if findVisible {
                    FindBar(query: $findQuery, matchCount: matches.count, matchIndex: matchIndex,
                            onSubmit: runSearch, onPrevious: { stepMatch(-1) }, onNext: { stepMatch(1) },
                            onClose: closeFind)
                }
            }
            .overlay(alignment: .bottomLeading) { backButton }
            .task(id: ref) { await load() }
            .onChange(of: settings.smartPunctuation) { Task { await model.reparse(options: settings.parseOptions) } }
            .onDisappear { savePosition() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { savePosition() }
            }
            .onChange(of: findQuery) { _, newValue in
                if newValue.isEmpty { matches = []; activeSearchTerm = "" }
            }
            .alert("Can't Open Link", isPresented: Binding(get: { linkError != nil }, set: { if !$0 { linkError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(linkError ?? "")
            }
            .sheet(isPresented: $showSelectableText) {
                NavigationStack {
                    SelectableMarkdownView(model.document)
                        .navigationTitle("Select Text")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { showSelectableText = false } }
                        }
                }
                .presentationSizing(.page)
            }
            .externalLinkConfirmation($pendingExternalURL)
            .environment(\.openURL, OpenURLAction(handler: handleLink))
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Loading…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            if RemoteMarkdown.isRemote(ref.url) {
                ContentUnavailableView {
                    Label("Couldn't Load Document", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message + "\n\n" + ref.url.absoluteString)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                    // Not every URL is Markdown; let the user see it as a page instead.
                    Button("View as Web Page") { router.openWeb(RemoteMarkdown.browserURL(for: ref.url)) }
                }
            } else {
                ContentUnavailableView("Couldn't Open File", systemImage: "exclamationmark.triangle", description: Text(message))
            }
        case .loaded:
            documentScroll
        }
    }

    private var documentScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: settings.readingFont.theme.blockSpacing) {
                    ForEach(Array(model.document.blocks.enumerated()), id: \.offset) { index, block in
                        BlockView(block: block)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.vertical, 16)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.01) { visible in
                if let first = visible.min(), first != position.topBlock { position.topBlock = first }
            }
            // Rotation or opening the outline column reflows every block; the lazy stack keeps the
            // old pixel offset, which lands somewhere else entirely. Re-anchor on the block we were reading.
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { old, new in
                guard abs(old - new) > 1, positionRestored, let top = position.topBlock, top > 0 else { return }
                scrollRequest = ScrollRequest(block: top, animated: false)
            }
            .environment(\.renderContext, RenderContext(
                baseURL: ref.url,
                searchTerm: activeSearchTerm,
                wrapCode: settings.wrapCode,
                showLineNumbers: settings.showLineNumbers))
            .dynamicTypeSize(settings.dynamicTypeSize)
            .markdownTheme(settings.readingFont.theme)
            .onChange(of: scrollRequest) { _, request in
                guard let request else { return }
                if request.animated {
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(request.block, anchor: .top) }
                } else {
                    proxy.scrollTo(request.block, anchor: .top)
                    // Lazy stacks estimate heights for unrendered rows; settle on the target once laid out.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        proxy.scrollTo(request.block, anchor: .top)
                    }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                findVisible.toggle()
                if !findVisible { closeFind() }
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .accessibilityLabel("Find in document")
            .keyboardShortcut("f", modifiers: .command)

            Menu {
                Button { settings.decreaseText() } label: { Label("Smaller Text", systemImage: "textformat.size.smaller") }
                Button { settings.increaseText() } label: { Label("Larger Text", systemImage: "textformat.size.larger") }
                codeToggles
                Divider()
                Button { jump(to: 0, recordHistory: true) } label: { Label("Go to Top", systemImage: "arrow.up.to.line") }
                Button { showSelectableText = true } label: { Label("Select Text", systemImage: "selection.pin.in.out") }
                if RemoteMarkdown.isRemote(ref.url) {
                    Button { Task { await model.load(ref.url, reload: true, options: settings.parseOptions) } } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    Button { systemOpenURL(RemoteMarkdown.browserURL(for: ref.url)) } label: {
                        Label("Open in Browser", systemImage: "safari")
                    }
                    ShareLink(item: RemoteMarkdown.browserURL(for: ref.url)) { Label("Share Link", systemImage: "square.and.arrow.up") }
                } else {
                    ShareLink(item: ref.url) { Label("Share File", systemImage: "square.and.arrow.up") }
                }
                if case .loaded = model.state {
                    ShareLink(item: HTMLShare(document: model.document, title: model.title, url: ref.url),
                              preview: SharePreview(model.title)) {
                        Label("Share as HTML", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
            } label: {
                Image(systemName: "textformat.size")
            }
            .accessibilityLabel("Display options")

            Button { showOutline.toggle() } label: {
                Image(systemName: "list.bullet.indent")
            }
            .accessibilityLabel("Table of contents")
            .disabled(model.document.outline.isEmpty)
        }
    }

    /// Separate from the menu because Xcode 26 rejects a `@Bindable` declared partway through it.
    @ViewBuilder
    private var codeToggles: some View {
        @Bindable var settings = settings
        Toggle(isOn: $settings.wrapCode) { Label("Wrap Code", systemImage: "text.word.spacing") }
        Toggle(isOn: $settings.showLineNumbers) { Label("Line Numbers", systemImage: "list.number") }
    }

    @ViewBuilder
    private var backButton: some View {
        if let last = backStack.last {
            Button {
                backStack.removeLast()
                jump(to: last, recordHistory: false)
            } label: {
                Label("Back", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.hairline))
            }
            .buttonStyle(.plain)
            .padding(.leading, 16)
            .padding(.bottom, findVisible ? 64 : 16)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel("Back to previous position")
        }
    }

    // MARK: Actions

    private func load() async {
        await model.load(ref.url, options: settings.parseOptions)
        guard case .loaded = model.state else { return }
        if RemoteMarkdown.isRemote(ref.url) { library.noteOpenedRemote(ref.url, title: model.title) }
        if let fragment = ref.fragment, let index = model.blockIndex(forAnchor: fragment) {
            jump(to: index, recordHistory: false)
        } else if let saved = ReadingPositions.load(ref.url), saved < model.document.blocks.count {
            jump(to: saved, recordHistory: false)
        }
        // Let the restore jump (and its settle pass) land before tracking counts as a position.
        try? await Task.sleep(for: .milliseconds(300))
        positionRestored = true
    }

    private func savePosition() {
        guard positionRestored else { return }
        ReadingPositions.save(position.topBlock, for: ref.url)
    }

    private func jump(to block: Int, recordHistory: Bool) {
        if recordHistory, let top = position.topBlock, top != block {
            backStack.append(top)
            if backStack.count > 50 { backStack.removeFirst() }
        }
        scrollRequest = ScrollRequest(block: block, animated: false)
    }

    private func handleLink(_ url: URL) -> OpenURLAction.Result {
        guard let destination = InternalLink.destination(from: url) else {
            // Absolute web link: Markdown opens in the reader, anything else in the web viewer.
            // mailto/tel/sms/facetime go to the system, which asks before calling.
            if RemoteMarkdown.isRemote(url) { return openRemote(url) }
            return .systemAction(url)
        }
        // A link with a scheme of its own (`zoommtg://…`, `data:…`) isn't a path or an anchor.
        if !destination.hasPrefix("#"), let absolute = URL(string: destination), let scheme = absolute.scheme?.lowercased(),
           scheme.count > 1 {   // one letter is a Windows drive, i.e. a path
            return openAbsolute(absolute, scheme: scheme)
        }
        // Same-document anchor.
        if destination.hasPrefix("#") {
            let anchor = String(destination.dropFirst())
            if let index = model.blockIndex(forAnchor: anchor) {
                withAnimation(.snappy) { jump(to: index, recordHistory: true) }
            } else {
                linkError = "There's no section named “\(anchor)” in this document."
            }
            return .handled
        }
        // Relative link inside a document that came from the web.
        if RemoteMarkdown.isRemote(ref.url) {
            guard let target = RemoteMarkdown.resolve(destination, against: ref.url) else {
                linkError = "Couldn't understand the link “\(destination)”."
                return .handled
            }
            return openRemote(target)
        }
        // Relative file link, optionally with a fragment.
        var path = destination
        var fragment: String?
        if let hash = destination.firstIndex(of: "#") {
            fragment = String(destination[destination.index(after: hash)...])
            path = String(destination[..<hash])
        }
        let decoded = path.removingPercentEncoding ?? path
        let target = URL(fileURLWithPath: decoded, relativeTo: ref.url.deletingLastPathComponent()).standardizedFileURL
        if target.standardizedFileURL.path == ref.url.standardizedFileURL.path {
            if let fragment, let index = model.blockIndex(forAnchor: fragment) { jump(to: index, recordHistory: true) }
            return .handled
        }
        if LibraryStore.markdownExtensions.contains(target.pathExtension.lowercased()) {
            if FileManager.default.isReadableFile(atPath: target.path) {
                router.open(DocumentRef(url: target, fragment: fragment))
            } else {
                linkError = "“\(target.lastPathComponent)” isn't accessible. Open its folder with + in the library to follow links between files."
            }
            return .handled
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory) {
            // A linked folder lists its Markdown files; HTML, PDFs and media open in the web viewer.
            if isDirectory.boolValue { router.openFolder(target) } else { router.openWeb(target) }
            return .handled
        }
        linkError = "Couldn't find “\(decoded)”."
        return .handled
    }

    /// A link with an explicit scheme found in the document.
    private func openAbsolute(_ url: URL, scheme: String) -> OpenURLAction.Result {
        switch LinkPolicy.classify(scheme: scheme, inRemoteDocument: RemoteMarkdown.isRemote(ref.url)) {
        case .web:
            return openRemote(url)
        case .system:
            return .systemAction(url)
        case .confirm:
            pendingExternalURL = url
            return .handled
        case .blocked:
            linkError = "Links of this kind (\(scheme):) can't be opened from a document."
            return .handled
        case .file:
            // An explicit file: URL in a local document behaves like a path.
            return handleLink(InternalLink.url(for: url.path + (url.fragment.map { "#" + $0 } ?? "")) ?? url)
        }
    }

    /// Opens a web URL: Markdown documents in the reader (including GitHub/GitLab pages that
    /// show a .md file), anything else in the in-app web viewer.
    private func openRemote(_ url: URL) -> OpenURLAction.Result {
        guard let document = RemoteMarkdown.documentURL(for: url) else {
            // Web pages, PDFs, images, audio and video open in the in-app WebKit viewer.
            router.openWeb(RemoteMarkdown.browserURL(for: url))
            return .handled
        }
        let fragment = url.fragment.flatMap { $0.isEmpty ? nil : $0 }
        if document == ref.url {
            // A full URL pointing back into this same document.
            if let fragment, let index = model.blockIndex(forAnchor: fragment) {
                withAnimation(.snappy) { jump(to: index, recordHistory: true) }
            }
            return .handled
        }
        router.open(DocumentRef(url: document, fragment: fragment))
        return .handled
    }

    private func runSearch() {
        matches = model.search(findQuery)
        activeSearchTerm = matches.isEmpty ? "" : SearchText.fold(findQuery.trimmingCharacters(in: .whitespaces))
        guard !matches.isEmpty else { return }
        let start = position.topBlock ?? 0
        matchIndex = matches.firstIndex(where: { $0 >= start }) ?? 0
        jump(to: matches[matchIndex], recordHistory: false)
    }

    private func stepMatch(_ delta: Int) {
        if matches.isEmpty || activeSearchTerm != SearchText.fold(findQuery.trimmingCharacters(in: .whitespaces)) { runSearch(); return }
        matchIndex = (matchIndex + delta + matches.count) % matches.count
        jump(to: matches[matchIndex], recordHistory: false)
    }

    private func closeFind() {
        findVisible = false
        findQuery = ""
        matches = []
        activeSearchTerm = ""
    }
}

struct FindBar: View {
    @Binding var query: String
    let matchCount: Int
    let matchIndex: Int
    let onSubmit: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find in document", text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(onSubmit)
                if !query.isEmpty {
                    Text(matchCount == 0 ? "0" : "\(matchIndex + 1)/\(matchCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))

            Button(action: onPrevious) { Image(systemName: "chevron.up") }
                .disabled(query.isEmpty)
                .accessibilityLabel("Previous match")
            Button(action: onNext) { Image(systemName: "chevron.down") }
                .disabled(query.isEmpty)
                .accessibilityLabel("Next match")
            Button("Done", action: onClose)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .onAppear { focused = true }
    }
}

@MainActor
@Observable
final class ScrollPositionTracker {
    var topBlock: Int?
}
