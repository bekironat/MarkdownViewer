import MarkdownCore
import SwiftUI
import UIKit

extension Color {
    /// A color that adapts between light and dark appearance.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let codeBackground = adaptive(light: 0xF6F8FA, dark: 0x1C1D21)
    static let codeHeader = adaptive(light: 0xEEF1F4, dark: 0x25262B)
    static let inlineCodeBackground = Color(uiColor: .tertiarySystemFill)
    static let hairline = Color(uiColor: .separator)
    static let tableHeader = adaptive(light: 0xF1F3F5, dark: 0x26272C)
    static let tableStripe = adaptive(light: 0xFAFBFC, dark: 0x1A1B1F)
    static let searchHighlight = adaptive(light: 0xFFE58F, dark: 0x8A6D00)

    static let diagramNodeFill = adaptive(light: 0xEEF0FF, dark: 0x2A2D45)
    static let diagramNodeStroke = adaptive(light: 0x8C83D9, dark: 0x8F88E0)
    static let diagramEdge = adaptive(light: 0x5B5F6B, dark: 0xB4B8C4)
    static let diagramClusterFill = adaptive(light: 0xFFFBE6, dark: 0x2B2A1E)
    static let diagramClusterStroke = adaptive(light: 0xD9C77A, dark: 0x6E6638)
    static let diagramNoteFill = adaptive(light: 0xFFF5AD, dark: 0x4A4420)
    static let diagramNoteStroke = adaptive(light: 0xD6C04A, dark: 0x8F8240)
    static let diagramLabelBackground = adaptive(light: 0xFFFFFF, dark: 0x16171A)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Xcode-inspired syntax colors (Default Light / Default Dark).
enum CodeTheme {
    static func color(for kind: TokenKind) -> Color? {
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
