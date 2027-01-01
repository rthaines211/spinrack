import Foundation

/// A colour as Dart's `Color` has it, so that this file needs no screen to be tested.
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    var hex: UInt32 {
        func part(_ v: Double) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return part(r) << 16 | part(g) << 8 | part(b)
    }

    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG 2.1 contrast ratio.
    func contrast(_ o: RGB) -> Double {
        let (a, b) = (luminance, o.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Moves the lightness by `step` until `ok`, as `ShopColors._walk` does.
    func walked(_ step: Double, until ok: (RGB) -> Bool) -> RGB {
        var (h, s, l) = hsl
        var c = self
        while !ok(c), l > 0, l < 1 {
            l = min(max(l + step, 0), 1)
            c = RGB(h: h, s: s, l: l)
        }
        return c
    }

    private var hsl: (h: Double, s: Double, l: Double) {
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        let l = (hi + lo) / 2
        guard d > 0 else { return (0, 0, l) }
        let s = min(max(d / (1 - abs(2 * l - 1)), 0), 1)
        var h: Double
        if hi == r {
            h = ((g - b) / d).truncatingRemainder(dividingBy: 6)
        } else if hi == g {
            h = (b - r) / d + 2
        } else {
            h = (r - g) / d + 4
        }
        if h < 0 { h += 6 }
        return (h * 60, s, l)
    }

    private init(h: Double, s: Double, l: Double) {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r, g, b): (Double, Double, Double)
        switch h {
        case ..<60: (r, g, b) = (c, x, 0)
        case ..<120: (r, g, b) = (x, c, 0)
        case ..<180: (r, g, b) = (0, c, x)
        case ..<240: (r, g, b) = (0, x, c)
        case ..<300: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        // Rounded to a byte each, as Dart's `HSLColor.toColor` does: a step can turn on it.
        self.init(RGB(r: r + m, g: g + m, b: b + m).hex)
    }
}

/// The window's comic-shop colours for the menu bar panel. The same values and rules as
/// `ShopColors` in lib/config/shop_colors.dart: change both together (`MenuPanelTests`).
struct ShopPalette: Equatable {
    static let onSign = RGB(0xFFF8E8)
    /// On the closed sign's filled button.
    static let ink = RGB(0x2A2116)

    let dark: Bool
    let bg, card, tx, t2, hair, well, button, buttonBorder, plank, plankEdge, warn: RGB
    /// The hanging sign: open in the accent, closed in ink.
    let sign, closedSign: RGB
    let accent, onAccent: RGB

    /// `firm` with the Mac's Increase Contrast on, as `Scheme.firmed`.
    init(dark: Bool, accent picked: RGB, firm: Bool = false) {
        self.dark = dark
        let board = { (min: Double) in picked.walked(-0.01) { Self.onSign.contrast($0) >= min } }
        if dark {
            let card = RGB(0x2A2530)
            let lit = picked.walked(0.01) { $0.contrast(card) >= (firm ? 8 : 6.5) }
            let (black, white) = (RGB(0x111111), RGB(0xFFFFFF))
            self.card = card
            bg = RGB(0x1E1A23)
            tx = RGB(firm ? 0xFFFFFF : 0xF4ECDC)
            t2 = RGB(firm ? 0xEDE5D6 : 0xC6BCAE)
            hair = RGB(firm ? 0x9489A3 : 0x3C3543)
            well = RGB(0x322C38)
            button = RGB(0x3B3543)
            buttonBorder = RGB(firm ? 0xC9C0D4 : 0x8D829A)
            plank = RGB(0x6E5233)
            plankEdge = RGB(0x4C3820)
            warn = RGB(0xFFB800)
            sign = board(firm ? 8 : 7.4)
            closedSign = RGB(0x3B3543)
            accent = lit
            onAccent = black.contrast(lit) >= white.contrast(lit) ? black : white
        } else {
            bg = RGB(0xEFE4CC)
            card = RGB(0xFAF3E2)
            tx = RGB(firm ? 0x140F08 : 0x2A2116)
            t2 = RGB(firm ? 0x362C19 : 0x584C39)
            hair = RGB(firm ? 0x8A7647 : 0xD6C8A6)
            well = RGB(0xDFD2B3)
            button = RGB(0xFFFBF0)
            buttonBorder = RGB(firm ? 0x5A4A2C : 0x857145)
            plank = RGB(0xC9A66B)
            plankEdge = RGB(0xA98549)
            warn = RGB(firm ? 0x5E3D00 : 0x8A5A00)
            sign = board(firm ? 8 : 5.7)
            closedSign = RGB(0x3A3243)
            accent = sign
            onAccent = RGB(0xFFFFFF)
        }
    }

    /// Settings → General keeps the theme and the accent in the app's preferences.
    init(defaults: UserDefaults, firm: Bool = false) {
        let theme = defaults.string(forKey: "flutter.theme_scheme")
        // Automatic: macOS keeps "Dark" here while it is dark, and nothing while it is light.
        let macIsDark = defaults.string(forKey: "AppleInterfaceStyle") == "Dark"
        self.init(dark: theme == "oledBlack" || theme == "automatic" && macIsDark,
                  accent: Self.accent(preset: defaults.string(forKey: "flutter.accent_preset"),
                                      hex: defaults.string(forKey: "flutter.accent_custom_hex")),
                  firm: firm)
    }

    /// `AppTheme.accentPresets`, and `loadAccentColor`'s rules.
    static func accent(preset: String?, hex: String?) -> RGB {
        let standard = RGB(0x0A84FF)
        switch preset {
        case "comic-red": return RGB(0xFF3B30)
        case "violet": return RGB(0xBF5AF2)
        case "amber": return RGB(0xFFB800)
        case "green": return RGB(0x30D158)
        case "cobalt": return RGB(0x0047AB)
        case "navy": return RGB(0x1E3A8A)
        case "custom":
            guard let hex, hex.count == 6, let v = UInt32(hex, radix: 16) else { return standard }
            return RGB(v)
        default: return standard
        }
    }
}
