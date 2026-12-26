import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var next: AppTheme {
        let themes = Self.allCases
        let index = themes.firstIndex(of: self) ?? 0
        return themes[(index + 1) % themes.count]
    }
}

enum AppTextSize: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.86
        case .medium: return 1.0
        case .large: return 1.18
        }
    }

    var next: AppTextSize {
        let sizes = Self.allCases
        let index = sizes.firstIndex(of: self) ?? 0
        return sizes[(index + 1) % sizes.count]
    }
}

final class AppearanceStore: ObservableObject {
    static let themeDefaultsKey = "KanbugTheme"
    static let textSizeDefaultsKey = "KanbugTextSize"

    @Published var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Self.themeDefaultsKey) }
    }

    @Published var textSize: AppTextSize {
        didSet { defaults.set(textSize.rawValue, forKey: Self.textSizeDefaultsKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = AppTheme(rawValue: defaults.string(forKey: Self.themeDefaultsKey) ?? "") ?? .system
        textSize = AppTextSize(rawValue: defaults.string(forKey: Self.textSizeDefaultsKey) ?? "") ?? .medium
    }

    func cycleTextSize() {
        textSize = textSize.next
    }

    func cycleTheme() {
        theme = theme.next
    }
}

private struct KanbugFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var kanbugFontScale: CGFloat {
        get { self[KanbugFontScaleKey.self] }
        set { self[KanbugFontScaleKey.self] = newValue }
    }
}

private struct KanbugFontModifier: ViewModifier {
    @Environment(\.kanbugFontScale) private var scale
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight, design: design))
    }
}

extension View {
    func kanbugFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> some View {
        modifier(KanbugFontModifier(size: size, weight: weight, design: design))
    }
}
