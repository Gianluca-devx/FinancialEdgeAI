//
//  PresentationMoneyFormatterTests.swift
//  SnapshotTests
//
//  Money formatting (spec, Tests > Presentation): K, M, B, T, negative, EPS with 2 decimals, the exact value and the
//  spoken forms. Made-up numbers only.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: money formatting")
struct PresentationMoneyFormatterTests {

    @Test("Amounts use three significant digits and K, M, B, T", arguments: [
        (4_210_000_000.0, "$4.21B"), (351_000_000, "$351M"), (12_400, "$12.4K"), (1_200_000_000_000, "$1.20T"),
        (48_200_000, "$48.2M"), (5_000, "$5.00K"), (512, "$512"), (0, "$0"), (7.3, "$7"),
    ])
    func amounts(value: Double, expected: String) {
        #expect(MoneyFormatter.amount(value) == expected)
    }

    @Test("A value that rounds up to 1,000 moves to the next unit, and the digits follow the rounding", arguments: [
        (999_600_000.0, "$1.00B"), (999.6, "$1.00K"), (999_960, "$1.00M"), (9_996_000, "$10.0M"), (99_960_000, "$100M"),
    ])
    func rollover(value: Double, expected: String) {
        #expect(MoneyFormatter.amount(value) == expected)
    }

    @Test("Negatives use the minus sign U+2212 before the dollar sign")
    func negatives() {
        #expect(MoneyFormatter.amount(-1_200_000_000) == "\u{2212}$1.20B")
        #expect(MoneyFormatter.amount(-80_000_000) == "\u{2212}$80.0M")
        #expect(MoneyFormatter.perShare(-0.45) == "\u{2212}$0.45")
        #expect(MoneyFormatter.ratio(-3.25) == "\u{2212}3.25")
        #expect(MoneyFormatter.percent(-4.5) == "\u{2212}4.5%")
        for text in [MoneyFormatter.amount(-1_200_000_000), MoneyFormatter.perShare(-0.45), MoneyFormatter.ratio(-3.25)] {
            #expect(!text.contains("-"), "an ASCII hyphen in \(text)")
        }
    }

    @Test("A negative that rounds to zero has no sign")
    func negativeZero() {
        #expect(MoneyFormatter.amount(-0.2) == "$0")
        #expect(MoneyFormatter.perShare(-0.001) == "$0.00")
        #expect(MoneyFormatter.ratio(-0.004) == "0.00")
        #expect(MoneyFormatter.percent(-0.04) == "0.0%")
    }

    @Test("EPS has 2 decimals, ratios 2 and percents 1")
    func otherKinds() {
        #expect(MoneyFormatter.perShare(1.234) == "$1.23")
        #expect(MoneyFormatter.perShare(2.6) == "$2.60")
        #expect(MoneyFormatter.perShare(1_234.5) == "$1,234.50")
        #expect(MoneyFormatter.ratio(1.664) == "1.66")
        #expect(MoneyFormatter.ratio(0.4) == "0.40")
        #expect(MoneyFormatter.percent(18.24) == "18.2%")
        #expect(MoneyFormatter.value(2.66, kind: .perShare) == "$2.66")
        #expect(MoneyFormatter.value(14, kind: .percent) == "14.0%")
        #expect(MoneyFormatter.value(11.8, kind: .ratio) == "11.80")
        #expect(MoneyFormatter.value(4_210_000_000, kind: .amount) == "$4.21B")
    }

    @Test("The exact value has every digit")
    func exact() {
        #expect(MoneyFormatter.exact(4_210_000_000, kind: .amount) == "$4,210,000,000")
        #expect(MoneyFormatter.exact(512_345_678_901, kind: .amount) == "$512,345,678,901")
        #expect(MoneyFormatter.exact(-1_234_567, kind: .amount) == "\u{2212}$1,234,567")
        #expect(MoneyFormatter.exact(950, kind: .amount) == "$950")
        #expect(MoneyFormatter.exact(1_234.5, kind: .amount) == "$1,234.50")
        #expect(MoneyFormatter.exact(2.6, kind: .perShare) == "$2.60")
        #expect(MoneyFormatter.exact(2.6612, kind: .perShare) == "$2.6612")
        #expect(MoneyFormatter.exact(2.661, kind: .perShare) == "$2.661")
        #expect(MoneyFormatter.exact(1.66, kind: .ratio) == "1.66")
    }

    @Test("Signed changes")
    func signed() {
        #expect(MoneyFormatter.signedAmount(351_000_000) == "+$351M")
        #expect(MoneyFormatter.signedAmount(-1_200_000_000) == "\u{2212}$1.20B")
        #expect(MoneyFormatter.signedAmount(0) == "$0")
        #expect(MoneyFormatter.signedPerShare(0.39) == "+$0.39")
        #expect(MoneyFormatter.signedNumber(-0.09, decimals: 2) == "\u{2212}0.09")
        #expect(MoneyFormatter.signedNumber(0.001, decimals: 2) == "0.00")
    }

    @Test("Spoken forms for VoiceOver")
    func spoken() {
        #expect(MoneyFormatter.spokenAmount(4_210_000_000) == "4.21 billion dollars")
        #expect(MoneyFormatter.spokenAmount(351_000_000) == "351 million dollars")
        #expect(MoneyFormatter.spokenAmount(12_400) == "12.4 thousand dollars")
        #expect(MoneyFormatter.spokenAmount(1_200_000_000_000) == "1.2 trillion dollars")
        #expect(MoneyFormatter.spokenAmount(4_000_000_000) == "4 billion dollars")
        #expect(MoneyFormatter.spokenAmount(-1_200_000_000) == "minus 1.2 billion dollars")
        #expect(MoneyFormatter.spokenAmount(512) == "512 dollars")
        #expect(MoneyFormatter.spokenAmount(1) == "1 dollar")
        #expect(MoneyFormatter.spokenPerShare(1.23) == "1.23 dollars per share")
        #expect(MoneyFormatter.spokenPerShare(1) == "1 dollar per share")
        #expect(MoneyFormatter.spokenPerShare(-0.45) == "minus 0.45 dollars per share")
        #expect(MoneyFormatter.spokenPercent(18.2) == "18.2 percent")
        #expect(MoneyFormatter.spokenRatio(1.66) == "1.66")
        #expect(MoneyFormatter.spokenRatio(0.4) == "0.4")
        #expect(MoneyFormatter.spoken(2.66, kind: .perShare) == "2.66 dollars per share")
    }

    @Test("Zero detection reads the displayed digits")
    func zero() {
        #expect(MoneyFormatter.isZero("0.0%"))
        #expect(MoneyFormatter.isZero("$0"))
        #expect(MoneyFormatter.isZero("0.00"))
        #expect(!MoneyFormatter.isZero("+0.1%"))
        #expect(!MoneyFormatter.isZero("$10.0M"))
    }
}
