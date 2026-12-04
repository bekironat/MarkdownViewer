import MarkdownCore
import SwiftUI

/// A paragraph made only of images (a logo, a row of badges), each optionally linked.
struct StandaloneImage: Hashable {
    var source: String
    var alt: String
    var width: Double?
    var height: Double?
    var link: String?
}

/// Images in a paragraph flow side by side and wrap, like GitHub shows badge rows.
struct ImageRow: View {
    let images: [StandaloneImage]
    @Environment(\.blockAlignment) private var alignment

    var body: some View {
        FlowLayout(alignment: alignment, spacing: 6) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                let view = ImageBlockView(source: image.source, alt: image.alt, width: image.width, height: image.height)
                if let link = image.link, let url = InternalLink.url(for: link) {
                    Link(destination: url) { view }
                } else {
                    view
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
    }
}

struct ImageBlockView: View {
    let source: String
    let alt: String
    var width: Double?
    var height: Double?
    @Environment(\.renderContext) private var context
    @State private var image: PlatformImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                let size = displaySize(for: image.size)
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    // The ideal size is what the layout aims for; it shrinks to fit narrower space.
                    .frame(idealWidth: size.width, idealHeight: size.height)
                    .frame(maxWidth: size.width)
                    .clipShape(RoundedRectangle(cornerRadius: size.width < 120 ? 2 : 6))
            } else if failed {
                placeholder
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: width ?? (height.map { $0 * 3 } ?? 44), height: height ?? width.map { $0 * 0.5 } ?? 24)
            }
        }
        .accessibilityLabel(alt.isEmpty ? "Image" : alt)
        .task(id: source) { await load() }
    }

    /// HTML `width`/`height` win; otherwise the image's own size (CSS pixels are points here).
    private func displaySize(for natural: CGSize) -> CGSize {
        guard natural.width > 0, natural.height > 0 else { return CGSize(width: 1, height: 1) }
        let ratio = natural.height / natural.width
        switch (width, height) {
        case let (w?, h?): return CGSize(width: w, height: h)
        case let (w?, nil): return CGSize(width: w, height: w * ratio)
        case let (nil, h?): return CGSize(width: h / ratio, height: h)
        default: return natural
        }
    }

    private var placeholder: some View {
        Label(alt.isEmpty ? (URL(string: source)?.lastPathComponent ?? source) : alt, systemImage: "photo")
            .font(.caption)
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.codeBackground, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.hairline.opacity(0.6)))
    }

    private func load() async {
        failed = false
        if let local = localImage {
            image = local
            return
        }
        guard let url = remoteURL else {
            failed = true
            return
        }
        if let cached = ImageCache.shared.object(forKey: url as NSURL) {
            image = cached
            return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
            // SVG (most badges outside shields.io) can't be decoded natively: show the alt text instead.
            guard let decoded = PlatformImage(data: data) else { throw URLError(.cannotDecodeContentData) }
            ImageCache.shared.setObject(decoded, forKey: url as NSURL)
            image = decoded
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    /// Absolute web images, and relative images inside a document that came from the web.
    /// shields.io badges are SVG; its raster mirror serves the same badge as PNG.
    private var remoteURL: URL? {
        guard let url = RemoteMarkdown.imageURL(source, base: context.baseURL) else { return nil }
        if url.host?.lowercased() == "img.shields.io", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.host = "raster.shields.io"
            return parts.url ?? url
        }
        return url
    }

    private var localImage: PlatformImage? {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","),
           let data = Data(base64Encoded: String(source[source.index(after: comma)...])) {
            return PlatformImage(data: data)
        }
        var path = source.removingPercentEncoding ?? source
        if let hash = path.firstIndex(of: "#") { path = String(path[..<hash]) }
        guard let base = context.baseURL, base.isFileURL else { return nil }
        let url = URL(fileURLWithPath: path, relativeTo: base.deletingLastPathComponent()).standardizedFileURL
        return PlatformImage(contentsOfFile: url.path)
    }
}

@MainActor
enum ImageCache {
    static let shared: NSCache<NSURL, PlatformImage> = {
        let cache = NSCache<NSURL, PlatformImage>()
        cache.countLimit = 200
        return cache
    }()
}

/// Lays children out left to right, wrapping to new rows; rows follow the block alignment.
struct FlowLayout: Layout {
    var alignment: BlockAlignment = .leading
    var spacing: CGFloat = 6

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func measure(_ subviews: Subviews, maxWidth: CGFloat) -> (sizes: [CGSize], rows: [Row]) {
        var sizes: [CGSize] = []
        var rows: [Row] = [Row()]
        for (index, subview) in subviews.enumerated() {
            let ideal = subview.sizeThatFits(.unspecified)
            let width = min(ideal.width, maxWidth)
            let size = width < ideal.width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            sizes.append(size)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : spacing + size.width
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + extra > maxWidth {
                rows.append(Row())
            }
            let isFirst = rows[rows.count - 1].indices.isEmpty
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += isFirst ? size.width : spacing + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return (sizes, rows)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let (_, rows) = measure(subviews, maxWidth: maxWidth)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (sizes, rows) = measure(subviews, maxWidth: bounds.width)
        var y = bounds.minY
        for row in rows {
            var x: CGFloat
            switch alignment {
            case .leading: x = bounds.minX
            case .center: x = bounds.minX + (bounds.width - row.width) / 2
            case .trailing: x = bounds.maxX - row.width
            }
            for index in row.indices {
                let size = sizes[index]
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}

/// `<details>`: the summary toggles the content. Opens on its own when the search term is inside.
struct DetailsView: View {
    let summary: [MarkdownInline]
    let blocks: [MarkdownBlock]
    let depth: Int
    @State private var expanded: Bool
    @Environment(\.renderContext) private var context

    init(summary: [MarkdownInline], blocks: [MarkdownBlock], isOpen: Bool, depth: Int) {
        self.summary = summary
        self.blocks = blocks
        self.depth = depth
        _expanded = State(initialValue: isOpen)
    }

    private var showsContent: Bool {
        if expanded { return true }
        let term = context.searchTerm
        return !term.isEmpty && blocks.contains { $0.plainText.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { expanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showsContent ? 90 : 0))
                    Text(InlineRenderer.render(summary, style: InlineStyle(weight: .semibold), searchTerm: context.searchTerm))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showsContent ? "Collapses the section" : "Expands the section")

            if showsContent {
                Rectangle().fill(Color.hairline.opacity(0.6)).frame(height: 1)
                BlockStack(blocks: blocks, depth: depth + 1, spacing: 10)
                    .padding(14)
                    .transition(.opacity)
            }
        }
        .background(Color.codeBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.hairline.opacity(0.7)))
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension EnvironmentValues {
    /// Alignment from HTML (`<p align="center">`, `<div align="right">`) for paragraphs, headings and images.
    @Entry var blockAlignment: BlockAlignment = .leading
}

extension BlockAlignment {
    var frameAlignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}
