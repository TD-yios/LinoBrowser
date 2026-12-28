import AppKit
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .system: return L10n.string("System")
        case .light: return L10n.string("Light")
        case .dark: return L10n.string("Dark")
        }
    }
}

class AppearanceManager: ObservableObject {
    static let shared = AppearanceManager()
    static let themePresetDefaultsKey = "ui.app.themePreset"
    static let customThemeHexDefaultsKey = "ui.app.customThemeHex"

    private let userDefaults: UserDefaults

    @AppStorage("ui.app.appearance") var appearance: AppAppearance = .system {
        didSet {
            updateAppearance()
        }
    }

    @Published private(set) var themePreset: ThemePreset
    @Published private(set) var customThemeHex: String
    @Published private(set) var lightTheme: Theme
    @Published private(set) var darkTheme: Theme

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        let savedPreset = userDefaults.string(forKey: Self.themePresetDefaultsKey)
            .flatMap(ThemePreset.init(rawValue:)) ?? .default
        let savedHex = Theme.normalizedHex(
            userDefaults.string(forKey: Self.customThemeHexDefaultsKey) ?? Theme.defaultCustomHex
        )
        self.themePreset = savedPreset
        self.customThemeHex = savedHex
        self.lightTheme = Theme.make(colorScheme: .light, preset: savedPreset, customHex: savedHex)
        self.darkTheme = Theme.make(colorScheme: .dark, preset: savedPreset, customHex: savedHex)
    }

    func theme(for colorScheme: ColorScheme) -> Theme {
        colorScheme == .dark ? darkTheme : lightTheme
    }

    func selectThemePreset(_ preset: ThemePreset) {
        guard themePreset != preset else { return }
        themePreset = preset
        userDefaults.set(preset.rawValue, forKey: Self.themePresetDefaultsKey)
        rebuildThemes()
    }

    func setCustomThemeHex(_ hex: String) {
        let normalized = Theme.normalizedHex(hex, fallback: customThemeHex)
        guard themePreset != .custom || customThemeHex != normalized else { return }
        customThemeHex = normalized
        themePreset = .custom
        userDefaults.set(normalized, forKey: Self.customThemeHexDefaultsKey)
        userDefaults.set(ThemePreset.custom.rawValue, forKey: Self.themePresetDefaultsKey)
        rebuildThemes()
    }

    func setCustomThemeColor(_ nsColor: NSColor) {
        guard let srgb = nsColor.usingColorSpace(.sRGB) else { return }
        let red = Int((min(max(srgb.redComponent, 0), 1) * 255).rounded())
        let green = Int((min(max(srgb.greenComponent, 0), 1) * 255).rounded())
        let blue = Int((min(max(srgb.blueComponent, 0), 1) * 255).rounded())
        setCustomThemeHex(String(format: "#%02X%02X%02X", red, green, blue))
    }

    func resetThemeToDefault() {
        selectThemePreset(.default)
    }

    private func rebuildThemes() {
        lightTheme = Theme.make(colorScheme: .light, preset: themePreset, customHex: customThemeHex)
        darkTheme = Theme.make(colorScheme: .dark, preset: themePreset, customHex: customThemeHex)
    }

    func updateAppearance() {
        guard NSApp != nil else {
            print("NSApp is nil, skipping appearance update")
            return
        }
        switch appearance {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
