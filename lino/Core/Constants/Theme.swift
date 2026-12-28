import AppKit
import SwiftUI

enum ThemePreset: String, CaseIterable, Identifiable {
    case `default` = "default"
    case ocean = "ocean"
    case teal = "teal"
    case sage = "sage"
    case amber = "amber"
    case coral = "coral"
    case rose = "rose"
    case lavender = "lavender"
    case slate = "slate"
    case custom = "custom"

    static let builtInPresets: [ThemePreset] = [
        .default, .ocean, .teal, .sage, .amber, .coral, .rose, .lavender, .slate
    ]

    var id: String { rawValue }

    var seedHex: String? {
        switch self {
        case .default, .custom: return nil
        case .ocean: return "#3B74D8"
        case .teal: return "#1F8A8A"
        case .sage: return "#3B8754"
        case .amber: return "#C87D24"
        case .coral: return "#D45B47"
        case .rose: return "#C94B7C"
        case .lavender: return "#7B5BC7"
        case .slate: return "#5A6573"
        }
    }

    var displayName: String {
        switch self {
        case .default: return L10n.string("Default")
        case .ocean: return L10n.string("Ocean")
        case .teal: return L10n.string("Teal")
        case .sage: return L10n.string("Sage")
        case .amber: return L10n.string("Amber")
        case .coral: return L10n.string("Coral")
        case .rose: return L10n.string("Rose")
        case .lavender: return L10n.string("Lavender")
        case .slate: return L10n.string("Slate")
        case .custom: return L10n.string("Custom color")
        }
    }
}

// swiftlint:disable identifier_name
struct Theme: Equatable {
    static let defaultCustomHex = "#4A6FA5"
    static let light = Theme(precomputed: .light)
    static let dark = Theme(precomputed: .dark)

    let themeKey: String
    let colorScheme: ColorScheme
    let primary: Color
    let primaryDark: Color
    let accent: Color
    let background: Color
    let foreground: Color
    let subtleWindowBackgroundColor: Color
    let solidWindowBackgroundColor: Color
    let invertedSolidWindowBackgroundColor: Color
    let windowTintNSColor: NSColor
    let activeTabBackground: Color
    let mutedBackground: Color
    let popoverBackground: Color
    let popoverMutedBackground: Color
    let mutedForeground: Color
    let disabledBackground: Color
    let disabledForeground: Color
    let launcherMainBackground: Color
    let placeholder: Color
    let border: Color
    let destructive: Color
    let success: Color
    let warning: Color
    let info: Color

    /// Search engine colors
    let grok: Color
    let claude: Color
    let openai: Color
    let t3chat: Color
    let perplexity: Color
    let reddit: Color
    let x: Color
    let google: Color
    let youtube: Color
    let github: Color

    init(colorScheme: ColorScheme) {
        self = (colorScheme == .dark) ? Self.dark : Self.light
    }

    static func make(colorScheme: ColorScheme, preset: ThemePreset, customHex: String) -> Theme {
        switch preset {
        case .default:
            return colorScheme == .dark ? Self.dark : Self.light
        case .custom:
            let hex = normalizedHex(customHex)
            return Theme(colorScheme: colorScheme, themeKey: "custom:\(hex)", seedHex: hex)
        default:
            let hex = preset.seedHex ?? defaultCustomHex
            return Theme(colorScheme: colorScheme, themeKey: preset.rawValue, seedHex: hex)
        }
    }

    static func swatchColors(
        for preset: ThemePreset,
        customHex: String = defaultCustomHex,
        colorScheme: ColorScheme
    ) -> (frame: Color, accent: Color) {
        let resolved = make(colorScheme: colorScheme, preset: preset, customHex: customHex)
        let frame = colorScheme == .dark
            ? (preset == .default ? Color(hex: "#262626") : resolved.solidWindowBackgroundColor)
            : resolved.solidWindowBackgroundColor
        return (frame, resolved.accent)
    }

    static func normalizedHex(_ raw: String, fallback: String = defaultCustomHex) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 3 || cleaned.count == 6,
              cleaned.utf8.allSatisfy({ b in
                  (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102)
              })
        else {
            return fallback
        }
        if cleaned.count == 3 {
            let expanded = cleaned.map { "\($0)\($0)" }.joined().uppercased()
            return "#\(expanded)"
        }
        return "#\(cleaned.uppercased())"
    }

    static func relativeLuminance(of nsColor: NSColor) -> CGFloat {
        let rgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        func linearize(_ channel: CGFloat) -> CGFloat {
            channel <= 0.03928 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(rgb.redComponent)
            + 0.7152 * linearize(rgb.greenComponent)
            + 0.0722 * linearize(rgb.blueComponent)
    }

    private static func contrastSafeAccentNSColor(
        hue: CGFloat,
        saturation: CGFloat,
        initialBrightness: CGFloat,
        maxLuminance: CGFloat
    ) -> NSColor {
        var brightness = initialBrightness
        var candidate = NSColor(calibratedHue: hue, saturation: saturation, brightness: brightness, alpha: 1)
            .usingColorSpace(.sRGB) ?? .controlAccentColor
        for _ in 0 ..< 8 {
            if relativeLuminance(of: candidate) <= maxLuminance || brightness <= 0.24 {
                break
            }
            brightness = max(0.24, brightness * 0.88)
            candidate = NSColor(calibratedHue: hue, saturation: saturation, brightness: brightness, alpha: 1)
                .usingColorSpace(.sRGB) ?? candidate
        }
        return candidate
    }

    private init(precomputed colorScheme: ColorScheme) {
        let isDark = (colorScheme == .dark)
        let primary = Color(hex: "#f3e5d6")
        let primaryDark = Color(hex: "#141414")
        let popoverBg = isDark ? Color(hex: "#242424") : .white
        let windowTint = isDark
            ? NSColor(srgbRed: 20.0 / 255.0, green: 20.0 / 255.0, blue: 20.0 / 255.0, alpha: 0.3)
            : NSColor(srgbRed: 243.0 / 255.0, green: 229.0 / 255.0, blue: 214.0 / 255.0, alpha: 0.3)

        self.themeKey = ThemePreset.default.rawValue
        self.colorScheme = colorScheme
        self.primary = primary
        self.primaryDark = primaryDark
        self.accent = isDark ? Color(hex: "#6289BF") : Color(hex: "#4A6FA5")
        self.background = isDark ? Color(hex: "#0F0E0E") : .white
        self.foreground = isDark ? .white : .black
        self.subtleWindowBackgroundColor = isDark ? primaryDark.opacity(0.3) : primary.opacity(0.3)
        self.solidWindowBackgroundColor = isDark ? primaryDark : primary
        self.invertedSolidWindowBackgroundColor = isDark ? primary : primaryDark
        self.windowTintNSColor = windowTint
        self.activeTabBackground = isDark ? .white.opacity(0.15) : primaryDark.opacity(0.8)
        self.mutedBackground = isDark ? .white.opacity(0.17) : primaryDark.opacity(0.1)
        self.popoverBackground = popoverBg
        self.popoverMutedBackground = isDark ? Color(hex: "#1d1d1d") : primaryDark.opacity(0.1)
        self.mutedForeground = .secondary
        self.disabledBackground = isDark ? .white.opacity(0.20) : primaryDark.opacity(0.16)
        self.disabledForeground = isDark ? .white.opacity(0.3) : Color(.disabledControlTextColor)
        self.launcherMainBackground = isDark ? popoverBg.opacity(0.75) : .white.opacity(0.8)
        self.placeholder = Color(.placeholderTextColor)
        self.border = Color(.separatorColor)
        self.destructive = Color(hex: "#FF6969")
        self.success = Color(hex: "#93DA97")
        self.warning = Color(hex: "#FFBF78")
        self.info = Color(hex: "#799EFF")
        self.grok = isDark ? .white : .black
        self.claude = Color(hex: "#d97757")
        self.openai = isDark ? .white : .black
        self.t3chat = Color(hex: "#960971")
        self.perplexity = Color(hex: "#20808D")
        self.reddit = Color(hex: "#FF4500")
        self.x = isDark ? .white : .black
        self.google = .blue
        self.youtube = Color(hex: "#FC0D1B")
        self.github = isDark ? .white : Color(hex: "#181717")
    }

    private struct DerivedPalette {
        let primary: Color
        let primaryDark: Color
        let accent: Color
        let windowTint: NSColor
        let popoverBackground: Color
        let popoverMutedBackground: Color
    }

    private static func derivePalette(seedHex: String, isDark: Bool) -> DerivedPalette {
        let seedNS = NSColor(Color(hex: seedHex)).usingColorSpace(.sRGB)
            ?? NSColor(srgbRed: 74.0 / 255.0, green: 111.0 / 255.0, blue: 165.0 / 255.0, alpha: 1)

        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 0
        seedNS.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)

        let isNeutral = sat < 0.08
        let lightFrameSat: CGFloat = isNeutral ? sat * 0.45 : min(max(sat * 0.34, 0.14), 0.36)
        let lightFrameBri: CGFloat = isNeutral ? 0.91 : 0.94
        let darkFrameSat: CGFloat = isNeutral ? sat * 0.55 : min(max(sat * 0.50, 0.20), 0.48)
        let darkFrameBri: CGFloat = isNeutral ? 0.15 : 0.17

        let primaryNS = NSColor(calibratedHue: hue, saturation: lightFrameSat, brightness: lightFrameBri, alpha: 1)
            .usingColorSpace(.sRGB) ?? seedNS
        let primaryDarkNS = NSColor(calibratedHue: hue, saturation: darkFrameSat, brightness: darkFrameBri, alpha: 1)
            .usingColorSpace(.sRGB) ?? seedNS

        let accentSat: CGFloat = isNeutral
            ? min(sat, 0.14)
            : (isDark ? min(max(sat * 0.85, 0.36), 0.68) : min(max(sat, 0.44), 0.78))
        let accentInitialBri: CGFloat = isNeutral
            ? (isDark ? 0.52 : 0.38)
            : (isDark ? min(max(bri, 0.56), 0.76) : min(max(bri, 0.44), 0.66))
        let accentNS = contrastSafeAccentNSColor(
            hue: hue,
            saturation: accentSat,
            initialBrightness: accentInitialBri,
            maxLuminance: isDark ? 0.25 : 0.21
        )

        let windowTint = isDark
            ? primaryDarkNS.withAlphaComponent(0.74)
            : primaryNS.withAlphaComponent(0.66)
        let popoverSat = isNeutral ? sat * 0.25 : min(sat * 0.28, 0.24)
        let popoverDarkNS = NSColor(calibratedHue: hue, saturation: popoverSat, brightness: 0.15, alpha: 1)
            .usingColorSpace(.sRGB) ?? primaryDarkNS
        let popoverMutedDarkNS = NSColor(calibratedHue: hue, saturation: popoverSat, brightness: 0.12, alpha: 1)
            .usingColorSpace(.sRGB) ?? primaryDarkNS

        let primaryDark = Color(nsColor: primaryDarkNS)
        return DerivedPalette(
            primary: Color(nsColor: primaryNS),
            primaryDark: primaryDark,
            accent: Color(nsColor: accentNS),
            windowTint: windowTint,
            popoverBackground: isDark ? Color(nsColor: popoverDarkNS) : .white,
            popoverMutedBackground: isDark ? Color(nsColor: popoverMutedDarkNS) : primaryDark.opacity(0.09)
        )
    }

    private init(colorScheme: ColorScheme, themeKey: String, seedHex: String) {
        let isDark = (colorScheme == .dark)
        let palette = Self.derivePalette(seedHex: seedHex, isDark: isDark)

        self.themeKey = themeKey
        self.colorScheme = colorScheme
        self.primary = palette.primary
        self.primaryDark = palette.primaryDark
        self.accent = palette.accent
        self.background = isDark ? Color(hex: "#0F0E0E") : .white
        self.foreground = isDark ? .white : .black
        self.subtleWindowBackgroundColor = Color(nsColor: palette.windowTint)
        self.solidWindowBackgroundColor = isDark ? palette.primaryDark : palette.primary
        self.invertedSolidWindowBackgroundColor = isDark ? palette.primary : palette.primaryDark
        self.windowTintNSColor = palette.windowTint
        self.activeTabBackground = isDark ? palette.accent.opacity(0.32) : palette.accent.opacity(0.92)
        self.mutedBackground = isDark ? palette.primary.opacity(0.14) : palette.primaryDark.opacity(0.09)
        self.popoverBackground = palette.popoverBackground
        self.popoverMutedBackground = palette.popoverMutedBackground
        self.mutedForeground = .secondary
        self.disabledBackground = isDark ? palette.primary.opacity(0.18) : palette.primaryDark.opacity(0.14)
        self.disabledForeground = isDark ? .white.opacity(0.3) : Color(.disabledControlTextColor)
        self.launcherMainBackground = isDark ? palette.popoverBackground.opacity(0.78) : .white.opacity(0.84)
        self.placeholder = Color(.placeholderTextColor)
        self.border = Color(.separatorColor)
        self.destructive = Color(hex: "#FF6969")
        self.success = Color(hex: "#93DA97")
        self.warning = Color(hex: "#FFBF78")
        self.info = Color(hex: "#799EFF")
        self.grok = isDark ? .white : .black
        self.claude = Color(hex: "#d97757")
        self.openai = isDark ? .white : .black
        self.t3chat = Color(hex: "#960971")
        self.perplexity = Color(hex: "#20808D")
        self.reddit = Color(hex: "#FF4500")
        self.x = isDark ? .white : .black
        self.google = .blue
        self.youtube = Color(hex: "#FC0D1B")
        self.github = isDark ? .white : Color(hex: "#181717")
    }

    static func == (lhs: Theme, rhs: Theme) -> Bool {
        lhs.colorScheme == rhs.colorScheme && lhs.themeKey == rhs.themeKey
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.light
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

struct ThemeProvider: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var appearanceManager = AppearanceManager.shared

    func body(content: Content) -> some View {
        content.environment(
            \.theme,
            colorScheme == .dark ? appearanceManager.darkTheme : appearanceManager.lightTheme
        )
    }
}
