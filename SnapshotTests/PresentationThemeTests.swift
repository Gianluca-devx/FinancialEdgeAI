//
//  PresentationThemeTests.swift
//  SnapshotTests
//
//  The colours of spec D8: the canvas's values, and the contrast of every pair in light, dark and Increase Contrast
//  (text at least 4.5:1, graphics at least 3:1).
//

import SwiftUI
@testable import Snapshot
import Testing
import UIKit

@Suite("Presentation: theme")
struct PresentationThemeTests {

    @Test("The contrast ratio follows WCAG")
    func contrastRatio() {
        let black = RGBColor(0x000000), white = RGBColor(0xFFFFFF)
        #expect(abs(Theme.contrastRatio(black, white) - 21) < 0.001)
        #expect(abs(Theme.contrastRatio(white, black) - 21) < 0.001)
        #expect(Theme.contrastRatio(RGBColor(0x5B8FDF), RGBColor(0x5B8FDF)) == 1)
        // #767676 on white is the well-known 4.54:1.
        #expect(abs(Theme.contrastRatio(RGBColor(0x767676), white) - 4.54) < 0.01)
    }

    @Test("Every theme pair has enough contrast in every appearance",
          arguments: Theme.pairs.map(\.name), Appearance.allCases)
    func pairContrast(name: String, appearance: Appearance) throws {
        let pair = try #require(Theme.pairs.first { $0.name == name })
        let ratio = Theme.contrastRatio(pair.foreground.resolved(appearance), pair.background.resolved(appearance))
        #expect(ratio >= pair.minimum,
                "\(name) in \(appearance): \(pair.foreground.resolved(appearance).hexString) on \(pair.background.resolved(appearance).hexString) is \(ratio)")
    }

    @Test("Text pairs need 4.5:1 and graphic pairs 3:1")
    func minimums() {
        for pair in Theme.pairs {
            let isGraphic = pair.name.contains("dot") || pair.name.contains("bar")
            #expect(pair.minimum == (isGraphic ? Theme.graphicMinimum : Theme.textMinimum), "\(pair.name)")
        }
        #expect(Theme.pairs.count >= 12)
    }

    @Test("Increase Contrast never lowers a pair's contrast")
    func increasedContrast() {
        for pair in Theme.pairs {
            for (normal, increased) in [(Appearance.light, Appearance.lightIncreasedContrast),
                                        (.dark, .darkIncreasedContrast)] {
                let before = Theme.contrastRatio(pair.foreground.resolved(normal), pair.background.resolved(normal))
                let after = Theme.contrastRatio(pair.foreground.resolved(increased), pair.background.resolved(increased))
                #expect(after >= before, "\(pair.name): \(before) to \(after)")
            }
        }
    }

    @Test("The canvas's colours of spec D8")
    func canvasColours() {
        #expect(Theme.accent.light.hexString == "#0064E0")
        #expect(Theme.accent.dark.hexString == "#4DA3FF")
        #expect(Theme.betterBackground.light.hexString == "#E3F5E8")
        #expect(Theme.betterText.light.hexString == "#146C2E")
        #expect(Theme.worseBackground.light.hexString == "#FDEEE3")
        #expect(Theme.worseText.light.hexString == "#A33E00")
        #expect(Theme.betterBackground.dark.hexString == "#12301C")
        #expect(Theme.betterText.dark.hexString == "#6EE79A")
        #expect(Theme.worseBackground.dark.hexString == "#3A2312")
        #expect(Theme.worseText.dark.hexString == "#FFB27A")
        #expect(Theme.worseDot.light.hexString == "#D9650F")
        #expect(Theme.priorBar.light.hexString == "#5B8FDF")
        #expect(Theme.currentBar == Theme.accent)
        #expect(RGBColor(0x0064E0).hexString == "#0064E0")
        #expect(RGBColor(0x000000).hexString == "#000000")
    }

    @Test("Tones map to their pill colours and legend dots")
    func tones() {
        #expect(Theme.pillText(.better) == Theme.betterText)
        #expect(Theme.pillBackground(.worse) == Theme.worseBackground)
        #expect(Theme.pillText(.neutral) == Theme.neutralText)
        #expect(Theme.legendDot(.better) == Theme.betterDot)
        #expect(Theme.legendDot(.worse) == Theme.worseDot)
        #expect(Theme.legendDot(.neutral) == nil)
    }

    @Test("The SwiftUI colour resolves to the right hex value for each appearance")
    func swiftUIColour() {
        let color = UIColor(Color(Theme.betterText))
        let cases: [(UIUserInterfaceStyle, UIAccessibilityContrast, RGBColor)] = [
            (.light, .normal, Theme.betterText.light), (.dark, .normal, Theme.betterText.dark),
            (.light, .high, Theme.betterText.lightIncreasedContrast), (.dark, .high, Theme.betterText.darkIncreasedContrast),
        ]
        for (style, contrast, expected) in cases {
            let traits = UITraitCollection(userInterfaceStyle: style).modifyingTraits { traits in
                traits.accessibilityContrast = contrast
            }
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            #expect(abs(Double(red) - expected.red) < 0.01 && abs(Double(green) - expected.green) < 0.01
                    && abs(Double(blue) - expected.blue) < 0.01, "\(style.rawValue) \(contrast.rawValue)")
        }
        let twoModes = UIColor(Color(light: 0x0064E0, dark: 0x4DA3FF))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        twoModes.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(&red, green: &green,
                                                                                         blue: &blue, alpha: &alpha)
        #expect(abs(Double(red) - RGBColor(0x4DA3FF).red) < 0.01)
    }
}
