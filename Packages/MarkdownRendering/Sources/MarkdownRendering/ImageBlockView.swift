import ImageIO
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
    @Environment(\.markdownTheme) private var theme
    let source: String
    let alt: String
    var width: Double?
    var height: Double?
    @Environment(\.renderContext) private var context
    @State private var image: LoadedImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                let size = displaySize(for: image.naturalSize)
                Image(decorative: image.cgImage, scale: 1)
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
            .background(theme.codeBackground, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(theme.ruleColor.opacity(0.6)))
    }

    private func load() async {
        failed = false
        guard let request = ImageRequest(source: source, base: context.baseURL) else {
            failed = true
            return
        }
        if let cached = ImageCache.shared.object(forKey: request.cacheKey as NSString) {
            image = cached
            return
        }
        // Reading, downloading and decoding all happen off the main thread.
        let work = Task.detached(priority: .utility) { try await request.load() }
        do {
            let loaded = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            ImageCache.shared.setObject(loaded, forKey: request.cacheKey as NSString, cost: loaded.cost)
            image = loaded
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

/// Where an image comes from: inline `data:`, a file next to a local document, or the web.
struct ImageRequest: Sendable {
    enum Origin: Sendable {
        case inline(String)
        case file(URL)
        case remote(URL)
    }

    let origin: Origin

    /// Images larger than this aren't downloaded.
    static let maxDownloadBytes = 15 * 1024 * 1024

    init?(source: String, base: URL?) {
        if source.hasPrefix("data:") {
            origin = .inline(source)
        } else if let base, base.isFileURL, !source.contains("://") {
            var path = source.removingPercentEncoding ?? source
            if let hash = path.firstIndex(of: "#") { path = String(path[..<hash]) }
            origin = .file(URL(fileURLWithPath: path, relativeTo: base.deletingLastPathComponent()).standardizedFileURL)
        } else if var url = RemoteMarkdown.imageURL(source, base: base) {
            // shields.io badges are SVG; its raster mirror serves the same badge as PNG.
            if url.host?.lowercased() == "img.shields.io", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.host = "raster.shields.io"
                url = parts.url ?? url
            }
            origin = .remote(url)
        } else {
            return nil
        }
    }

    var cacheKey: String {
        switch origin {
        case .inline(let source): source
        case .file(let url): url.path
        case .remote(let url): url.absoluteString
        }
    }

    func load() async throws -> LoadedImage {
        let data: Data
        switch origin {
        case .inline(let source):
            guard let comma = source.firstIndex(of: ","),
                  let decoded = Data(base64Encoded: String(source[source.index(after: comma)...])) else {
                throw URLError(.cannotDecodeContentData)
            }
            data = decoded
        case .file(let url):
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Self.maxDownloadBytes else { throw LimitedDownload.TooLarge(limit: Self.maxDownloadBytes) }
            data = try Data(contentsOf: url)
        case .remote(let url):
            let (body, response) = try await LimitedDownload.data(for: URLRequest(url: url), maxBytes: Self.maxDownloadBytes)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
            data = body
        }
        try Task.checkCancellation()
        guard let image = LoadedImage.decode(data) else { throw URLError(.cannotDecodeContentData) }
        return image
    }
}

/// A decoded image, scaled down so a huge source can't exhaust memory.
final class LoadedImage: @unchecked Sendable {
    let cgImage: CGImage
    /// The source's full size in pixels, which the reader draws as points.
    let naturalSize: CGSize

    /// Longest side kept after decoding: sharper than the reader ever draws an image.
    static let maxPixelSize = 2048
    /// Sources beyond this many pixels aren't decoded at all.
    static let maxSourcePixels = 100_000_000

    private init(cgImage: CGImage, naturalSize: CGSize) {
        self.cgImage = cgImage
        self.naturalSize = naturalSize
    }

    var cost: Int { cgImage.bytesPerRow * cgImage.height }

    static func decode(_ data: Data) -> LoadedImage? {
        if SVGRenderer.isSVG(data) {
            guard let (image, size) = SVGRenderer.rasterize(data, maxPixelSize: maxPixelSize) else { return nil }
            return LoadedImage(cgImage: image, naturalSize: size)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, height <= maxSourcePixels / width else { return nil }   // dividing can't overflow
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // honors EXIF orientation
            kCGImageSourceShouldCacheImmediately: true,          // decode now, off the main thread
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), maxPixelSize),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width > 0, image.height > 0 else { return nil }
        let scale = CGFloat(max(width, height)) / CGFloat(max(image.width, image.height))
        return LoadedImage(cgImage: image, naturalSize: CGSize(width: CGFloat(image.width) * scale,
                                                                height: CGFloat(image.height) * scale))
    }
}

@MainActor
enum ImageCache {
    /// Bounded by decoded bytes, not just by count.
    static let shared: NSCache<NSString, LoadedImage> = {
        let cache = NSCache<NSString, LoadedImage>()
        cache.totalCostLimit = 96 * 1024 * 1024
        cache.countLimit = 300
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
            // A narrower width needs a matching height: with none, an image keeps its full ideal
            // height and leaves a tall gap under the scaled-down picture.
            let size = width < ideal.width && ideal.width > 0
                ? subview.sizeThatFits(ProposedViewSize(width: width, height: width * ideal.height / ideal.width))
                : ideal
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
    @Environment(\.markdownTheme) private var theme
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
                    Text(InlineRenderer.render(summary, style: InlineStyle(weight: .semibold), theme: theme, searchTerm: context.searchTerm))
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
                Rectangle().fill(theme.ruleColor.opacity(0.6)).frame(height: 1)
                BlockStack(blocks: blocks, depth: depth + 1, spacing: 10)
                    .padding(14)
                    .transition(.opacity)
            }
        }
        .background(theme.codeBackground.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.ruleColor.opacity(0.7)))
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
