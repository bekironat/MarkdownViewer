import SwiftUI

@main
struct MarkdownViewerApp: App {
    @State private var settings = AppSettings()
    @State private var library = LibraryStore()
    @State private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(router)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
    }
}

struct RootView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            LibraryView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .document(let ref): ReaderView(ref: ref)
                    case .folder(let url): FolderView(url: url)
                    case .web(let url): WebPageView(url: url)
                    }
                }
        }
        .onOpenURL { url in
            // Files opened from the Files app / share sheet ("Open in Markdown Viewer").
            guard url.isFileURL else { return }
            library.noteOpened(url)
            router.reset(to: .document(DocumentRef(url: url)))
        }
    }
}
