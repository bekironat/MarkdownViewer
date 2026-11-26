import MarkdownCore
import SwiftUI

struct ImageBlockView: View {
    let source: String
    let alt: String
    @Environment(\.renderContext) private var context

    var body: some View {
        Group {
            if let url = remoteURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure: placeholder(icon: "photo.badge.exclamationmark")
                    default: ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                    }
                }
            } else if let image = localImage {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: image.size.width)
            } else {
                placeholder(icon: "photo")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityLabel(alt.isEmpty ? "Image" : alt)
    }

    /// Absolute web images, and relative images inside a document that came from the web.
    private var remoteURL: URL? {
        RemoteMarkdown.imageURL(source, base: context.baseURL)
    }

    private var localImage: PlatformImage? {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","),
           let data = Data(base64Encoded: String(source[source.index(after: comma)...])) {
            return PlatformImage(data: data)
        }
        let path = source.removingPercentEncoding ?? source
        guard let base = context.baseURL, base.isFileURL else { return nil }
        let url = URL(fileURLWithPath: path, relativeTo: base.deletingLastPathComponent()).standardizedFileURL
        return PlatformImage(contentsOfFile: url.path)
    }

    private func placeholder(icon: String) -> some View {
        Label(alt.isEmpty ? source : alt, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.codeBackground, in: RoundedRectangle(cornerRadius: 6))
    }
}
