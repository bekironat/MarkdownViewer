import CoreGraphics
import CoreText
import Foundation

/// Measures and word-wraps diagram labels with the system UI font, so the layout
/// matches what SwiftUI draws with `.system(size:)`.
public struct TextMeasurer: Sendable {
    /// The font size labels are measured at.
    public let fontSize: CGFloat
    /// Labels wider than this wrap.
    public let maxLineWidth: CGFloat

    /// Creates a measurer for labels at `fontSize` that wrap at `maxLineWidth`.
    public init(fontSize: CGFloat = 14, maxLineWidth: CGFloat = 200) {
        self.fontSize = fontSize
        self.maxLineWidth = maxLineWidth
    }

    /// The height of one line of a label.
    public var lineHeight: CGFloat { (fontSize * 1.25).rounded(.up) }

    /// The width of `text` on one line.
    public func width(of text: String) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributed = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)).rounded(.up) + 1
    }

    /// Wraps on explicit newlines and then on word boundaries to `maxLineWidth`.
    public func wrap(_ text: String, maxWidth: CGFloat? = nil) -> [String] {
        let limit = maxWidth ?? maxLineWidth
        var lines: [String] = []
        for paragraph in text.components(separatedBy: "\n") {
            var current = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: true) {
                let candidate = current.isEmpty ? String(word) : current + " " + word
                if !current.isEmpty, width(of: candidate) > limit {
                    lines.append(current)
                    current = String(word)
                } else {
                    current = candidate
                }
            }
            lines.append(current)
        }
        return lines
    }

    /// The size of a label made of `lines`.
    public func size(of lines: [String]) -> CGSize {
        guard !(lines.count == 1 && lines[0].isEmpty) else { return .zero }
        let w = lines.map(width(of:)).max() ?? 0
        return CGSize(width: w, height: CGFloat(lines.count) * lineHeight)
    }
}
