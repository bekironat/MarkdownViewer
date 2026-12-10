import MarkdownCore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router
    @State private var importing = false
    @State private var showSettings = false
    @State private var errorMessage: String?
    @State private var enteringURL = false
    @State private var urlText = ""
    @Environment(\.scenePhase) private var scenePhase

    private var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    var body: some View {
        List {
            if !library.recents.isEmpty {
                Section("Recent") {
                    ForEach(library.recents) { item in
                        Button { open(item) } label: {
                            FileRow(name: item.name, subtitle: item.lastOpened.formatted(.relative(presentation: .named)),
                                    systemImage: item.isFolder ? "folder.fill" : "doc.richtext")
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Remove", role: .destructive) { library.remove(item) }
                        }
                    }
                }
            }

            if !library.remoteRecents.isEmpty {
                Section("From the Web") {
                    ForEach(library.remoteRecents) { item in
                        NavigationLink(value: Route.document(DocumentRef(url: item.url))) {
                            FileRow(name: item.title, subtitle: webSubtitle(item), systemImage: "globe")
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { library.remove(item) }
                        }
                    }
                }
            }

            Section {
                if library.localFiles.isEmpty {
                    Text("Put Markdown files in **Files › On My \(deviceName) › Markdown Viewer**, or tap **+** to open files and folders from anywhere.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(library.localFiles, id: \.self) { url in
                        NavigationLink(value: Route.document(DocumentRef(url: url))) {
                            FileRow(name: url.deletingPathExtension().lastPathComponent,
                                    subtitle: relativeFolder(of: url), systemImage: "doc.text")
                        }
                    }
                }
            } header: {
                Text("On This Device")
            }

            if !library.samples.isEmpty {
                Section("Samples") {
                    ForEach(library.samples, id: \.self) { url in
                        NavigationLink(value: Route.document(DocumentRef(url: url))) {
                            FileRow(name: url.deletingPathExtension().lastPathComponent, subtitle: "Feature tour",
                                    systemImage: "sparkles.rectangle.stack")
                        }
                    }
                    #if DEBUG
                    if let tour = library.samples.first {
                        NavigationLink {
                            StreamingDemoView(url: tour)
                        } label: {
                            FileRow(name: "Streaming Demo", subtitle: "Debug builds only",
                                    systemImage: "text.append")
                        }
                    }
                    #endif
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Markdown")
        .refreshable { library.reloadLocalFiles() }
        // Pick up files added through the Files app while we were in the background.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.reloadLocalFiles() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { importing = true } label: { Label("Open File or Folder…", systemImage: "folder") }
                    Button { urlText = ""; enteringURL = true } label: { Label("Open URL…", systemImage: "globe") }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Open")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.markdown, .plainText, .text, .folder],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if url.hasDirectoryPath {
                    library.noteOpened(url, isFolder: true)
                    router.openFolder(url)
                } else {
                    library.noteOpened(url)
                    router.open(DocumentRef(url: url))
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert("Open URL", isPresented: $enteringURL) {
            TextField("https://github.com/owner/repo", text: $urlText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Open") { openURLText() }
        } message: {
            Text("A Markdown file, or a GitHub repository, folder or file page.")
        }
        .alert("Couldn't Open", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear { library.reloadLocalFiles() }
    }

    private func open(_ item: RecentItem) {
        do {
            let url = try library.resolve(item)
            if item.isFolder {
                router.openFolder(url)
            } else {
                library.noteOpened(url)
                router.open(DocumentRef(url: url))
            }
        } catch {
            errorMessage = "“\(item.name)” is no longer available. \(error.localizedDescription)"
        }
    }

    private func openURLText() {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), RemoteMarkdown.isRemote(url), url.host != nil else {
            errorMessage = "“\(urlText)” isn't a web address."
            return
        }
        // Known Markdown (and GitHub/GitLab pages for it) opens directly; any other URL is tried as
        // Markdown too — the reader offers the web view if it turns out to be an HTML page.
        let document = RemoteMarkdown.documentURL(for: url) ?? url
        router.open(DocumentRef(url: document, fragment: url.fragment.flatMap { $0.isEmpty ? nil : $0 }))
    }

    private func webSubtitle(_ item: RemoteRecent) -> String {
        let host = item.url.host == "raw.githubusercontent.com" ? "GitHub" : (item.url.host ?? "")
        return host + " · " + item.lastOpened.formatted(.relative(presentation: .named))
    }

    private func relativeFolder(of url: URL) -> String {
        let base = LibraryStore.documentsDirectory.standardizedFileURL.path
        let folder = url.deletingLastPathComponent().standardizedFileURL.path
        let relative = folder.hasPrefix(base) ? String(folder.dropFirst(base.count)) : folder
        return relative.isEmpty || relative == "/" ? "Markdown Viewer" : relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

struct FileRow: View {
    let name: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(.primary).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Color.accentColor)
        }
        .contentShape(Rectangle())
    }
}

struct FolderView: View {
    let url: URL
    @Environment(Router.self) private var router
    @State private var files: [URL] = []
    @State private var query = ""

    var body: some View {
        List(filtered, id: \.self) { file in
            NavigationLink(value: Route.document(DocumentRef(url: file))) {
                FileRow(name: file.deletingPathExtension().lastPathComponent, subtitle: relativePath(file), systemImage: "doc.text")
            }
        }
        .overlay {
            if files.isEmpty {
                ContentUnavailableView("No Markdown Files", systemImage: "doc.questionmark",
                                       description: Text("This folder doesn't contain .md files."))
            }
        }
        .searchable(text: $query, prompt: "Filter files")
        .navigationTitle(url.lastPathComponent)
        .task { files = LibraryStore.markdownFiles(in: url) }
    }

    private var filtered: [URL] {
        query.isEmpty ? files : files.filter { SearchText.matches($0.lastPathComponent, query) }
    }

    private func relativePath(_ file: URL) -> String {
        let base = url.standardizedFileURL.path
        let folder = file.deletingLastPathComponent().standardizedFileURL.path
        let rel = folder.hasPrefix(base) ? String(folder.dropFirst(base.count)) : folder
        return rel.isEmpty ? url.lastPathComponent : url.lastPathComponent + rel
    }
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Font", selection: $settings.readingFont) {
                        ForEach(AppSettings.ReadingFont.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        Text("Text Size")
                        HStack {
                            Image(systemName: "textformat.size.smaller")
                            Slider(value: Binding(get: { Double(settings.textSizeIndex) },
                                                  set: { settings.textSizeIndex = Int($0.rounded()) }),
                                   in: 0...Double(AppSettings.textSizes.count - 1), step: 1)
                            Image(systemName: "textformat.size.larger")
                        }
                        Text("The quick brown fox jumps over the lazy dog.")
                            .font(.system(.body, design: settings.readingFont.theme.bodyFontDesign))
                            .dynamicTypeSize(settings.dynamicTypeSize)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("Smart Punctuation", isOn: $settings.smartPunctuation)
                } header: {
                    Text("Text")
                } footer: {
                    Text("Shows straight quotes as curly ones, -- and --- as dashes and ... as an ellipsis. GitHub shows them as typed.")
                }
                Section("Code Blocks") {
                    Toggle("Wrap Long Lines", isOn: $settings.wrapCode)
                    Toggle("Line Numbers", isOn: $settings.showLineNumbers)
                }
                Section("Outline") {
                    Picker("Show Headings", selection: $settings.outlineDepth) {
                        Text("Level 1–2").tag(2)
                        Text("Level 1–3").tag(3)
                        Text("Level 1–4").tag(4)
                        Text("All").tag(6)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
