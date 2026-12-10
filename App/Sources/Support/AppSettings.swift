import MarkdownCore
import MarkdownRendering
import SwiftUI

@MainActor
@Observable
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    enum ReadingFont: String, CaseIterable, Identifiable {
        case system, serif
        var id: String { rawValue }
        var title: String { self == .serif ? "Serif" : "Sans Serif" }
        var theme: MarkdownTheme { self == .serif ? .serif : .default }
    }

    static let textSizes: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2]

    private let defaults = UserDefaults.standard

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var textSizeIndex: Int { didSet { defaults.set(textSizeIndex, forKey: "textSizeIndex") } }
    var wrapCode: Bool { didSet { defaults.set(wrapCode, forKey: "wrapCode") } }
    var showLineNumbers: Bool { didSet { defaults.set(showLineNumbers, forKey: "showLineNumbers") } }
    var outlineDepth: Int { didSet { defaults.set(outlineDepth, forKey: "outlineDepth") } }
    var smartPunctuation: Bool { didSet { defaults.set(smartPunctuation, forKey: "smartPunctuation") } }
    var readingFont: ReadingFont { didSet { defaults.set(readingFont.rawValue, forKey: "readingFont") } }

    init() {
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        textSizeIndex = defaults.object(forKey: "textSizeIndex") as? Int ?? 3
        wrapCode = defaults.bool(forKey: "wrapCode")
        showLineNumbers = defaults.object(forKey: "showLineNumbers") as? Bool ?? false
        outlineDepth = defaults.object(forKey: "outlineDepth") as? Int ?? 3
        smartPunctuation = defaults.bool(forKey: "smartPunctuation")
        readingFont = ReadingFont(rawValue: defaults.string(forKey: "readingFont") ?? "") ?? .system
    }

    var parseOptions: MarkdownParser.Options {
        smartPunctuation ? [.smartPunctuation] : []
    }

    var dynamicTypeSize: DynamicTypeSize {
        Self.textSizes[min(max(textSizeIndex, 0), Self.textSizes.count - 1)]
    }

    func increaseText() { textSizeIndex = min(textSizeIndex + 1, Self.textSizes.count - 1) }
    func decreaseText() { textSizeIndex = max(textSizeIndex - 1, 0) }
}
