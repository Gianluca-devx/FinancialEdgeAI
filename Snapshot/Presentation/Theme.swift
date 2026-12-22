//
//  Theme.swift
//  Snapshot
//
//  The colours of spec D8, in light, dark and Increase Contrast, with the WCAG contrast ratio that the tests check:
//  text at least 4.5:1, graphics that carry meaning (legend dots, chart bars) at least 3:1 against their background.
//

import SwiftUI
import UIKit

/// An opaque sRGB colour from a hex value.
nonisolated struct RGBColor: Hashable, Sendable {
    let hex: UInt32

    init(_ hex: UInt32) { self.hex = hex & 0xFFFFFF }

    var red: Double { Double((hex >> 16) & 0xFF) / 255 }
    var green: Double { Double((hex >> 8) & 0xFF) / 255 }
    var blue: Double { Double(hex & 0xFF) / 255 }

    /// "#146C2E".
    var hexString: String {
        let digits = String(hex, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    /// The WCAG 2 relative luminance, 0 (black) to 1 (white).
    var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// The four appearances a colour has.
nonisolated enum Appearance: CaseIterable, Sendable {
    case light, dark, lightIncreasedContrast, darkIncreasedContrast

    var isDark: Bool { self == .dark || self == .darkIncreasedContrast }
    var isIncreasedContrast: Bool { self == .lightIncreasedContrast || self == .darkIncreasedContrast }
}

/// A colour in light, dark and Increase Contrast.
nonisolated struct ThemeColor: Hashable, Sendable {
    let light: RGBColor
    let dark: RGBColor
    let lightIncreasedContrast: RGBColor
    let darkIncreasedContrast: RGBColor

    init(light: UInt32, dark: UInt32, lightIncreasedContrast: UInt32? = nil, darkIncreasedContrast: UInt32? = nil) {
        self.light = RGBColor(light)
        self.dark = RGBColor(dark)
        self.lightIncreasedContrast = RGBColor(lightIncreasedContrast ?? light)
        self.darkIncreasedContrast = RGBColor(darkIncreasedContrast ?? dark)
    }

    func resolved(_ appearance: Appearance) -> RGBColor {
        switch appearance {
        case .light: light
        case .dark: dark
        case .lightIncreasedContrast: lightIncreasedContrast
        case .darkIncreasedContrast: darkIncreasedContrast
        }
    }

    func resolved(dark isDark: Bool, increasedContrast: Bool) -> RGBColor {
        switch (isDark, increasedContrast) {
        case (false, false): resolved(.light)
        case (true, false): resolved(.dark)
        case (false, true): resolved(.lightIncreasedContrast)
        case (true, true): resolved(.darkIncreasedContrast)
        }
    }
}

nonisolated enum Theme {

    // MARK: Accent

    /// Links, the current year's bar, the "Available offline" badge text.
    static let accent = ThemeColor(light: 0x0064E0, dark: 0x4DA3FF,
                                   lightIncreasedContrast: 0x0050B8, darkIncreasedContrast: 0x7DBDFF)
    /// The badge's and the "Saved" mark's background.
    static let accentTint = ThemeColor(light: 0xE8F0FD, dark: 0x0F2A4A)

    // MARK: Prominent buttons

    /// The fill of the prominent buttons (Retry, OK, Get started, Search for a company) and of the Welcome mark's
    /// backing: the light accent in both modes, so a white label keeps at least 4.5:1 in dark mode too. On the dark
    /// accent (#4DA3FF) a white label has only about 2.6:1. Built from `accent`, so no new colour value.
    static let prominentFill = ThemeColor(light: accent.light.hex, dark: accent.light.hex,
                                          lightIncreasedContrast: accent.lightIncreasedContrast.hex,
                                          darkIncreasedContrast: accent.lightIncreasedContrast.hex)
    /// The label on `prominentFill`: white in every appearance (what `.borderedProminent` draws).
    static let onProminentFill = ThemeColor(light: 0xFFFFFF, dark: 0xFFFFFF)

    // MARK: Change pills (the canvas's tones)

    static let betterBackground = ThemeColor(light: 0xE3F5E8, dark: 0x12301C)
    static let betterText = ThemeColor(light: 0x146C2E, dark: 0x6EE79A,
                                       lightIncreasedContrast: 0x0B4F1F, darkIncreasedContrast: 0x9AF2BA)
    static let worseBackground = ThemeColor(light: 0xFDEEE3, dark: 0x3A2312)
    static let worseText = ThemeColor(light: 0xA33E00, dark: 0xFFB27A,
                                      lightIncreasedContrast: 0x7A2E00, darkIncreasedContrast: 0xFFCDA6)
    /// A neutral change: the secondary label colour on a system fill.
    static let neutralBackground = ThemeColor(light: 0xE9E9EE, dark: 0x2C2C2E)
    static let neutralText = ThemeColor(light: 0x5E5E66, dark: 0xA1A1A8,
                                        lightIncreasedContrast: 0x44444A, darkIncreasedContrast: 0xC4C4CA)

    // MARK: Legend dots and chart bars (graphics)

    /// The canvas's light green dot (#2E9E52) is 3.07:1 on the grouped background; this one keeps 3:1 with Increase
    /// Contrast's darker background too.
    static let betterDot = ThemeColor(light: 0x268A47, dark: 0x3FC46E,
                                      lightIncreasedContrast: 0x1B6E37, darkIncreasedContrast: 0x5FD98A)
    static let worseDot = ThemeColor(light: 0xD9650F, dark: 0xF28A3C,
                                     lightIncreasedContrast: 0xB04F08, darkIncreasedContrast: 0xFAAA6C)
    static let priorBar = ThemeColor(light: 0x5B8FDF, dark: 0x5B8FDF,
                                     lightIncreasedContrast: 0x3D6FC2, darkIncreasedContrast: 0x7FA9EC)
    static let currentBar = accent

    // MARK: Surfaces (the system grouped backgrounds, as the contrast references)

    /// The screen: systemGroupedBackground.
    static let groupedBackground = ThemeColor(light: 0xF2F2F7, dark: 0x000000,
                                              lightIncreasedContrast: 0xEBEBF0, darkIncreasedContrast: 0x000000)
    /// A card: secondarySystemGroupedBackground.
    static let cardBackground = ThemeColor(light: 0xFFFFFF, dark: 0x1C1C1E,
                                           lightIncreasedContrast: 0xFFFFFF, darkIncreasedContrast: 0x2C2C2E)

    // MARK: Tones

    static func pillBackground(_ tone: Tone) -> ThemeColor {
        switch tone {
        case .better: betterBackground
        case .worse: worseBackground
        case .neutral: neutralBackground
        }
    }

    static func pillText(_ tone: Tone) -> ThemeColor {
        switch tone {
        case .better: betterText
        case .worse: worseText
        case .neutral: neutralText
        }
    }

    /// The legend dot of a tone; nil for neutral (it has none).
    static func legendDot(_ tone: Tone) -> ThemeColor? {
        switch tone {
        case .better: betterDot
        case .worse: worseDot
        case .neutral: nil
        }
    }

    // MARK: Contrast

    /// The WCAG 2 contrast ratio of two colours, 1 to 21.
    static func contrastRatio(_ a: RGBColor, _ b: RGBColor) -> Double {
        let (la, lb) = (a.relativeLuminance, b.relativeLuminance)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static let textMinimum = 4.5
    static let graphicMinimum = 3.0

    /// A foreground drawn on a background, and the contrast it needs.
    nonisolated struct Pair: Sendable {
        let name: String
        let foreground: ThemeColor
        let background: ThemeColor
        let minimum: Double
    }

    /// Every pair the screens draw, checked by a test in all four appearances.
    static let pairs: [Pair] = [
        Pair(name: "better text on its pill", foreground: betterText, background: betterBackground, minimum: textMinimum),
        Pair(name: "worse text on its pill", foreground: worseText, background: worseBackground, minimum: textMinimum),
        Pair(name: "neutral text on its pill", foreground: neutralText, background: neutralBackground,
             minimum: textMinimum),
        // Every secondary line of the screens (captions, hints, messages, subtitles, list headers): the system
        // `.secondary` style is under 4.5:1 in light mode, so the views draw them in `neutralText`.
        Pair(name: "neutral text on the screen", foreground: neutralText, background: groupedBackground,
             minimum: textMinimum),
        Pair(name: "neutral text on a card", foreground: neutralText, background: cardBackground, minimum: textMinimum),
        Pair(name: "accent text on a card", foreground: accent, background: cardBackground, minimum: textMinimum),
        Pair(name: "accent text on the screen", foreground: accent, background: groupedBackground, minimum: textMinimum),
        Pair(name: "accent text on its tint", foreground: accent, background: accentTint, minimum: textMinimum),
        Pair(name: "white text on the prominent fill", foreground: onProminentFill, background: prominentFill,
             minimum: textMinimum),
        Pair(name: "better dot on the screen", foreground: betterDot, background: groupedBackground,
             minimum: graphicMinimum),
        Pair(name: "worse dot on the screen", foreground: worseDot, background: groupedBackground,
             minimum: graphicMinimum),
        Pair(name: "better dot on a card", foreground: betterDot, background: cardBackground, minimum: graphicMinimum),
        Pair(name: "worse dot on a card", foreground: worseDot, background: cardBackground, minimum: graphicMinimum),
        Pair(name: "prior-year bar on a card", foreground: priorBar, background: cardBackground,
             minimum: graphicMinimum),
        Pair(name: "current-year bar on a card", foreground: currentBar, background: cardBackground,
             minimum: graphicMinimum),
    ]
}

// MARK: - SwiftUI

nonisolated extension Color {

    /// A colour that follows light and dark mode and Increase Contrast.
    init(_ themeColor: ThemeColor) {
        self.init(uiColor: UIColor { traits in
            let rgb = themeColor.resolved(dark: traits.userInterfaceStyle == .dark,
                                          increasedContrast: traits.accessibilityContrast == .high)
            return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }

    /// A colour with one hex value for light mode and one for dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(ThemeColor(light: light, dark: dark))
    }

    init(_ rgb: RGBColor) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}
