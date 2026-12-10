import MarkdownCore
import SwiftUI

#if canImport(UIKit)
import UIKit
/// `UIColor` on iOS, `NSColor` on macOS.
public typealias PlatformColor = UIColor
/// `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = UIImage
typealias PlatformFont = UIFont
#elseif canImport(AppKit)
import AppKit
/// `UIColor` on iOS, `NSColor` on macOS.
public typealias PlatformColor = NSColor
/// `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = NSImage
typealias PlatformFont = NSFont
#endif

extension PlatformColor {
    /// An opaque color from a `0xRRGGBB` value.
    public convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    /// A color that adapts between light and dark appearance.
    public static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
        #endif
    }

    /// Default code block background.
    public static let codeBackground = adaptive(light: 0xF6F8FA, dark: 0x1C1D21)
    /// Default code block header bar.
    public static let codeHeader = adaptive(light: 0xEEF1F4, dark: 0x25262B)
    /// Default table header row.
    public static let tableHeader = adaptive(light: 0xF1F3F5, dark: 0x26272C)
    /// Default alternate table row.
    public static let tableStripe = adaptive(light: 0xFAFBFC, dark: 0x1A1B1F)
    /// Default search match highlight.
    public static let searchHighlight = adaptive(light: 0xFFE58F, dark: 0x8A6D00)

    #if canImport(UIKit)
    /// Default inline code background.
    public static let inlineCodeBackground = Color(uiColor: .tertiarySystemFill)
    /// Thin rules and borders.
    public static let hairline = Color(uiColor: .separator)
    /// Search fields and similar wells.
    public static let fieldBackground = Color(uiColor: .tertiarySystemFill)
    /// The page behind the document.
    public static let pageBackground = Color(uiColor: .systemBackground)
    #else
    /// Default inline code background.
    public static let inlineCodeBackground = Color(nsColor: .quaternarySystemFill)
    /// Thin rules and borders.
    public static let hairline = Color(nsColor: .separatorColor)
    /// Search fields and similar wells.
    public static let fieldBackground = Color(nsColor: .quaternarySystemFill)
    /// The page behind the document.
    public static let pageBackground = Color(nsColor: .textBackgroundColor)
    #endif

    static let diagramNodeFill = adaptive(light: 0xEEF0FF, dark: 0x2A2D45)
    static let diagramNodeStroke = adaptive(light: 0x8C83D9, dark: 0x8F88E0)
    static let diagramEdge = adaptive(light: 0x5B5F6B, dark: 0xB4B8C4)
    static let diagramClusterFill = adaptive(light: 0xFFFBE6, dark: 0x2B2A1E)
    static let diagramClusterStroke = adaptive(light: 0xD9C77A, dark: 0x6E6638)
    static let diagramNoteFill = adaptive(light: 0xFFF5AD, dark: 0x4A4420)
    static let diagramNoteStroke = adaptive(light: 0xD6C04A, dark: 0x8F8240)
    static let diagramLabelBackground = adaptive(light: 0xFFFFFF, dark: 0x16171A)
}

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}

/// Copies plain text to the system pasteboard.
public enum Clipboard {
    /// Puts `string` on the pasteboard.
    @MainActor
    public static func copy(_ string: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = string
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}

/// Xcode-inspired syntax colors (Default Light / Default Dark).
public enum CodeTheme {
    /// The default color for `kind`, or nil for plain text.
    public static func color(for kind: TokenKind) -> Color? {
        switch kind {
        case .plain: return nil
        case .keyword: return keyword
        case .type: return type
        case .string: return string
        case .number: return number
        case .comment: return comment
        case .attribute: return attribute
        case .function: return function
        case .macro: return macro
        case .preprocessor: return preprocessor
        case .property: return property
        case .variable: return variable
        case .lifetime: return attribute
        case .inserted: return inserted
        case .deleted: return deleted
        case .meta: return comment
        case .tag: return keyword
        }
    }

    static let keyword = Color.adaptive(light: 0xAD3DA4, dark: 0xFF7AB2)
    static let type = Color.adaptive(light: 0x703DAA, dark: 0xDABAFF)
    static let string = Color.adaptive(light: 0xD12F1B, dark: 0xFF8170)
    static let number = Color.adaptive(light: 0x272AD8, dark: 0xD9C97C)
    static let comment = Color.adaptive(light: 0x707F8C, dark: 0x7F8C98)
    static let attribute = Color.adaptive(light: 0x947100, dark: 0xCC9768)
    static let function = Color.adaptive(light: 0x326D74, dark: 0x67B7A4)
    static let macro = Color.adaptive(light: 0x78492A, dark: 0xFFA14F)
    static let preprocessor = Color.adaptive(light: 0x78492A, dark: 0xFFA14F)
    static let property = Color.adaptive(light: 0x3E8087, dark: 0x6BDFFF)
    static let variable = Color.adaptive(light: 0x0F68A0, dark: 0x4EB0CC)
    static let inserted = Color.adaptive(light: 0x1A7F37, dark: 0x7EE787)
    static let deleted = Color.adaptive(light: 0xCF222E, dark: 0xFF7B72)
}

/// Per-document rendering options passed down the block tree.
public struct RenderContext: Sendable {
    /// Where relative links and images resolve from: the document's file or web address.
    public var baseURL: URL?
    /// Text to highlight, and to open collapsed sections and tabs for. Empty for none.
    public var searchTerm: String
    /// Wrap long code lines instead of scrolling sideways.
    public var wrapCode: Bool
    /// Number the lines of code blocks.
    public var showLineNumbers: Bool

    /// Creates a context. The defaults suit a document with no location.
    public init(baseURL: URL? = nil, searchTerm: String = "", wrapCode: Bool = false, showLineNumbers: Bool = false) {
        self.baseURL = baseURL
        self.searchTerm = searchTerm
        self.wrapCode = wrapCode
        self.showLineNumbers = showLineNumbers
    }
}

extension EnvironmentValues {
    /// Per-document options for Markdown views below.
    @Entry public var renderContext = RenderContext()
}
