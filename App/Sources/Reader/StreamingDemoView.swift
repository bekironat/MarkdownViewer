#if DEBUG
import MarkdownCore
import MarkdownRendering
import SwiftUI

/// Debug-only: plays a document in a few characters at a time, like a reply streaming from a
/// server, to check `StreamingMarkdownView` by eye.
struct StreamingDemoView: View {
    let url: URL
    @State private var source = ""
    @State private var shown = ""
    @State private var run = 0

    var body: some View {
        ScrollView {
            StreamingMarkdownView(text: shown)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle("Streaming Demo")
        .toolbar {
            Button("Replay", systemImage: "arrow.counterclockwise") { run += 1 }
        }
        .task(id: run) {
            if source.isEmpty { source = (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
            shown = ""
            var rest = Substring(source)
            while !rest.isEmpty, !Task.isCancelled {
                let size = Int.random(in: 4...24)
                shown += rest.prefix(size)
                rest = rest.dropFirst(size)
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }
}
#endif
