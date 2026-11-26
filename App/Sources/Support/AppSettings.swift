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

    static let textSizes: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2]

    private let defaults = UserDefaults.standard

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var textSizeIndex: Int { didSet { defaults.set(textSizeIndex, forKey: "textSizeIndex") } }
    var wrapCode: Bool { didSet { defaults.set(wrapCode, forKey: "wrapCode") } }
    var showLineNumbers: Bool { didSet { defaults.set(showLineNumbers, forKey: "showLineNumbers") } }
    var outlineDepth: Int { didSet { defaults.set(outlineDepth, forKey: "outlineDepth") } }

    init() {
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        textSizeIndex = defaults.object(forKey: "textSizeIndex") as? Int ?? 3
        wrapCode = defaults.bool(forKey: "wrapCode")
        showLineNumbers = defaults.object(forKey: "showLineNumbers") as? Bool ?? false
        outlineDepth = defaults.object(forKey: "outlineDepth") as? Int ?? 3
    }

    var dynamicTypeSize: DynamicTypeSize {
        Self.textSizes[min(max(textSizeIndex, 0), Self.textSizes.count - 1)]
    }

    func increaseText() { textSizeIndex = min(textSizeIndex + 1, Self.textSizes.count - 1) }
    func decreaseText() { textSizeIndex = max(textSizeIndex - 1, 0) }
}

extension DynamicTypeSize {
    var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
}

/// Per-document rendering options passed down the block tree.
struct RenderContext {
    var baseURL: URL?
    var searchTerm: String = ""
    var wrapCode = false
    var showLineNumbers = false
}

extension EnvironmentValues {
    @Entry var renderContext = RenderContext()
}
