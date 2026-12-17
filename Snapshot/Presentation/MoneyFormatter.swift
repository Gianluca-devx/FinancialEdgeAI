//
//  MoneyFormatter.swift
//  Snapshot
//
//  How every number is written on screen and spoken by VoiceOver (spec, UI and UX). Locale-independent: the app is in
//  English only, and a number never depends on the device's region settings.
//

import Foundation

nonisolated enum MoneyFormatter {

    /// U+2212, the minus sign used in every negative number and change.
    static let minusSign = "\u{2212}"

    /// The compact units: plain dollars, then thousand, million, billion and trillion, with the words VoiceOver reads.
    private static let units: [(scale: Double, suffix: String, word: String)] = [
        (1, "", ""), (1e3, "K", Copy.Spoken.thousand), (1e6, "M", Copy.Spoken.million), (1e9, "B", Copy.Spoken.billion),
        (1e12, "T", Copy.Spoken.trillion),
    ]

    // MARK: - Shown values

    /// An amount with three significant digits: "$4.21B", "$351M", "$12.4K", "$1.20T", "$512", "−$1.20B".
    static func amount(_ value: Double) -> String {
        let compact = compactParts(abs(value))
        let text = "$" + grouped(compact.number) + units[compact.unit].suffix
        return signPrefix(value, digits: compact.number) + text
    }

    /// Dollars per share with 2 decimals: "$1.23", "−$0.45".
    static func perShare(_ value: Double) -> String {
        let digits = fixed(abs(value), decimals: 2)
        return signPrefix(value, digits: digits) + "$" + grouped(digits)
    }

    /// A ratio with 2 decimals: "1.66", "−3.25".
    static func ratio(_ value: Double) -> String {
        let digits = fixed(abs(value), decimals: 2)
        return signPrefix(value, digits: digits) + grouped(digits)
    }

    /// A percent with 1 decimal: "18.2%", "−4.5%".
    static func percent(_ value: Double) -> String {
        let digits = fixed(abs(value), decimals: 1)
        return signPrefix(value, digits: digits) + grouped(digits) + "%"
    }

    /// The value as a card or a row shows it.
    static func value(_ value: Double, kind: ValueKind) -> String {
        switch kind {
        case .amount: amount(value)
        case .perShare: perShare(value)
        case .ratio: ratio(value)
        case .percent: percent(value)
        }
    }

    /// The exact value of the number detail: every digit of an amount ("$4,210,000,000"); EPS as reported, with 2 to
    /// 4 decimals; ratios and percents as `value(_:kind:)`.
    static func exact(_ value: Double, kind: ValueKind) -> String {
        switch kind {
        case .amount:
            let magnitude = abs(value)
            let digits = magnitude.rounded() == magnitude ? fixed(magnitude, decimals: 0) : fixed(magnitude, decimals: 2)
            return signPrefix(value, digits: digits) + "$" + grouped(digits)
        case .perShare:
            var digits = fixed(abs(value), decimals: 4)
            while digits.hasSuffix("0"), let dot = digits.firstIndex(of: "."),
                  digits.distance(from: dot, to: digits.endIndex) > 3 {
                digits.removeLast()
            }
            return signPrefix(value, digits: digits) + "$" + grouped(digits)
        case .ratio, .percent:
            return self.value(value, kind: kind)
        }
    }

    // MARK: - Signed changes

    /// "+$351M", "−$1.20B", "$0".
    static func signedAmount(_ change: Double) -> String {
        let compact = compactParts(abs(change))
        return signPrefix(change, digits: compact.number, plus: true) + "$" + grouped(compact.number)
            + units[compact.unit].suffix
    }

    /// "+$0.39", "−$0.12", "$0.00".
    static func signedPerShare(_ change: Double) -> String {
        let digits = fixed(abs(change), decimals: 2)
        return signPrefix(change, digits: digits, plus: true) + "$" + grouped(digits)
    }

    /// A signed number with a fixed number of decimals: "+0.12", "−0.09", "0.00".
    static func signedNumber(_ change: Double, decimals: Int) -> String {
        let digits = fixed(abs(change), decimals: decimals)
        return signPrefix(change, digits: digits, plus: true) + grouped(digits)
    }

    // MARK: - Spoken values (VoiceOver)

    /// "4.21 billion dollars", "351 million dollars", "512 dollars", "minus 1.2 billion dollars".
    static func spokenAmount(_ value: Double) -> String {
        let compact = compactParts(abs(value))
        let number = trimmed(compact.number)
        let word = units[compact.unit].word
        let dollars = (compact.unit == 0 && number == "1") ? Copy.Spoken.dollar : Copy.Spoken.dollars
        let body = word.isEmpty ? "\(grouped(number)) \(dollars)" : "\(grouped(number)) \(word) \(dollars)"
        return spokenSign(value, digits: compact.number) + body
    }

    /// "1.23 dollars per share", "1 dollar per share".
    static func spokenPerShare(_ value: Double) -> String {
        let digits = fixed(abs(value), decimals: 2)
        let number = trimmed(digits)
        let dollars = number == "1" ? Copy.Spoken.dollar : Copy.Spoken.dollars
        return spokenSign(value, digits: digits) + "\(grouped(number)) \(dollars) \(Copy.Spoken.perShare)"
    }

    /// "1.66", "0.4", "minus 3.25".
    static func spokenRatio(_ value: Double) -> String { spokenNumber(value, decimals: 2) }

    /// "18.2 percent", "minus 4.5 percent".
    static func spokenPercent(_ value: Double) -> String { spokenNumber(value, decimals: 1) + " " + Copy.Spoken.percent }

    /// A number rounded to `decimals`, without trailing zeros: "1.2", "4", "minus 0.09".
    static func spokenNumber(_ value: Double, decimals: Int) -> String {
        let digits = fixed(abs(value), decimals: decimals)
        return spokenSign(value, digits: digits) + grouped(trimmed(digits))
    }

    static func spoken(_ value: Double, kind: ValueKind) -> String {
        switch kind {
        case .amount: spokenAmount(value)
        case .perShare: spokenPerShare(value)
        case .ratio: spokenRatio(value)
        case .percent: spokenPercent(value)
        }
    }

    // MARK: - Helpers

    /// True when a formatted number has no digit other than 0: the value rounds to zero as shown.
    static func isZero(_ text: String) -> Bool {
        !text.contains { $0.isNumber && $0 != "0" }
    }

    /// The digits of `value` with a fixed number of decimals, in the POSIX locale ("." as the decimal point).
    static func fixed(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(max(0, decimals))f", locale: nil, value)
    }

    /// Three significant digits of a magnitude in its largest unit; a value that rounds up to 1,000 moves to the next.
    private static func compactParts(_ magnitude: Double) -> (number: String, unit: Int) {
        guard magnitude.isFinite else { return ("0", 0) }
        var unit = 0
        while unit < units.count - 1 && magnitude >= units[unit + 1].scale { unit += 1 }
        if unit == 0 {
            let whole = fixed(magnitude, decimals: 0)
            if (Double(whole) ?? 0) < 1000 { return (whole, 0) }
            unit = 1
        }
        var number = threeSignificant(magnitude / units[unit].scale)
        if unit < units.count - 1, (Double(number) ?? 0) >= 1000 {
            unit += 1
            number = threeSignificant(magnitude / units[unit].scale)
        }
        return (number, unit)
    }

    private static func threeSignificant(_ value: Double) -> String {
        func decimals(for value: Double) -> Int { value >= 100 ? 0 : value >= 10 ? 1 : 2 }
        let first = decimals(for: value)
        let text = fixed(value, decimals: first)
        let second = decimals(for: Double(text) ?? value)
        return second < first ? fixed(value, decimals: second) : text
    }

    /// Commas in the integer part: "4210000000" to "4,210,000,000".
    private static func grouped(_ digits: String) -> String {
        let parts = digits.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let integer = Array(parts[0])
        var result = ""
        for (index, character) in integer.enumerated() {
            if index > 0 && (integer.count - index) % 3 == 0 { result.append(",") }
            result.append(character)
        }
        return parts.count > 1 ? result + "." + parts[1] : result
    }

    /// "1.20" to "1.2", "4.00" to "4", for speech.
    private static func trimmed(_ digits: String) -> String {
        guard digits.contains(".") else { return digits }
        var text = digits
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private static func signPrefix(_ value: Double, digits: String, plus: Bool = false) -> String {
        if isZero(digits) { return "" }
        if value < 0 { return minusSign }
        return plus ? "+" : ""
    }

    private static func spokenSign(_ value: Double, digits: String) -> String {
        value < 0 && !isZero(digits) ? Copy.Spoken.minus + " " : ""
    }
}
