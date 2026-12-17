//
//  ChangeCalculator.swift
//  Snapshot
//
//  The change from the prior year (spec D4, "Change text", and D8). The tone and the arrow come from the change as it
//  is displayed: a change that rounds to zero is neutral, has no arrow and no word.
//

import Foundation

/// Which way a value moved, as displayed.
nonisolated enum ChangeArrow: Equatable, Sendable { case up, down, none }

/// A change from the prior year, ready to show and to speak.
nonisolated struct ChangeDisplay: Equatable, Sendable {

    nonisolated enum Kind: Equatable, Sendable {
        /// An amount or EPS whose prior value is above 0: "+9.1%".
        case percent
        /// An amount or EPS whose prior value is 0 or below: "+$1.50B from −$300M".
        case absolute
        /// A ratio: the difference with 2 decimals, "−0.09".
        case ratioDifference
        /// A margin: points with 1 decimal, "+1.2 pts".
        case points
    }

    let kind: Kind
    let arrow: ChangeArrow
    let tone: Tone
    /// What the card's pill shows: "+9.1%", "+$1.50B from −$300M", "−0.09", "+1.2 pts", "0.0%".
    let text: String
    /// The signed absolute change: "+$351M", "+$0.39", "−0.09", "+1.2 pts".
    let absoluteText: String
    /// "Better" or "Worse"; nil for a neutral change.
    let word: String?
    /// For VoiceOver: "up 9.1 percent, better than fiscal year 2024", "same as fiscal year 2024".
    let spoken: String
    /// The detail's pill, without the word: "+$351M (+9.1%) vs 2024", "−0.09 vs 2024",
    /// "+$1.50B from −$300M in 2024".
    let detailText: String
    /// For VoiceOver on the detail: "up 351 million dollars, or 9.1 percent, better than fiscal year 2024".
    let detailSpoken: String

    /// True when the change rounds to zero as displayed.
    var isZero: Bool { arrow == .none }
}

nonisolated enum ChangeCalculator {

    /// The value as the screen shows it: capital spending and interest expense as magnitudes.
    static func displayed(_ value: Double, for key: MetricKey) -> Double {
        key.isMagnitude ? abs(value) : value
    }

    /// The change of `key` from `previous` to `current`. `previousYear` is the prior fiscal-year label.
    static func change(for key: MetricKey, current: Double, previous: Double, previousYear: Int) -> ChangeDisplay {
        let current = displayed(current, for: key)
        let previous = displayed(previous, for: key)
        switch key.valueKind {
        case .amount, .perShare:
            return moneyChange(for: key, current: current, previous: previous, previousYear: previousYear)
        case .ratio:
            // The difference of the values as shown (2 decimals), so the pill matches the two numbers on screen.
            let difference = rounded(current, decimals: 2) - rounded(previous, decimals: 2)
            let text = MoneyFormatter.signedNumber(difference, decimals: 2)
            let movement = MoneyFormatter.spokenRatio(abs(difference))
            return make(kind: .ratioDifference, key: key, sign: difference, text: text, absoluteText: text,
                        movement: movement, detailText: "\(text) \(Copy.Detail.versus(previousYear: previousYear))",
                        detailMovement: nil, previousYear: previousYear)
        case .percent:
            let difference = rounded(current, decimals: 1) - rounded(previous, decimals: 1)
            let text = MoneyFormatter.signedNumber(difference, decimals: 1) + " " + Copy.Change.pointsSuffix
            let spokenPoints = MoneyFormatter.spokenNumber(abs(difference), decimals: 1)
            let movement = "\(spokenPoints) \(spokenPoints == "1" ? Copy.Spoken.point : Copy.Spoken.points)"
            return make(kind: .points, key: key, sign: difference, text: text, absoluteText: text, movement: movement,
                        detailText: "\(text) \(Copy.Detail.versus(previousYear: previousYear))", detailMovement: nil,
                        previousYear: previousYear)
        }
    }

    /// The tone of a displayed change for a metric's direction. A change that rounds to zero is neutral.
    static func tone(for direction: MetricDirection, sign: Double, isZero: Bool) -> Tone {
        if isZero { return .neutral }
        switch direction {
        case .higherIsBetter: return sign > 0 ? .better : .worse
        case .lowerIsBetter: return sign < 0 ? .better : .worse
        case .neutral: return .neutral
        }
    }

    // MARK: - Private

    private static func moneyChange(for key: MetricKey, current: Double, previous: Double,
                                    previousYear: Int) -> ChangeDisplay {
        let delta = current - previous
        let isPerShare = key.valueKind == .perShare
        let absoluteText = isPerShare ? MoneyFormatter.signedPerShare(delta) : MoneyFormatter.signedAmount(delta)
        let absoluteSpoken = isPerShare ? MoneyFormatter.spokenPerShare(abs(delta)) : MoneyFormatter.spokenAmount(abs(delta))
        let versus = Copy.Detail.versus(previousYear: previousYear)
        // A prior so close to 0 that the percent overflows is shown as the absolute change, never as "inf%".
        let percent = previous > 0 ? delta / previous * 100 : .nan
        if previous > 0, percent.isFinite {
            let percentText = MoneyFormatter.signedNumber(percent, decimals: 1) + "%"
            let percentSpoken = MoneyFormatter.spokenPercent(abs(percent))
            let zeroDelta = MoneyFormatter.isZero(absoluteText)
            let detailMovement = zeroDelta
                ? nil
                : "\(direction(delta)) \(absoluteSpoken), \(Copy.Spoken.or) \(percentSpoken)"
            return make(kind: .percent, key: key, sign: percent, text: percentText, absoluteText: absoluteText,
                        movement: percentSpoken, detailText: "\(absoluteText) (\(percentText)) \(versus)",
                        detailMovement: detailMovement, previousYear: previousYear)
        }
        let priorText = MoneyFormatter.value(previous, kind: key.valueKind)
        let priorSpoken = MoneyFormatter.spoken(previous, kind: key.valueKind)
        let text = "\(absoluteText) \(Copy.Change.from) \(priorText)"
        return make(kind: .absolute, key: key, sign: delta, text: text, absoluteText: absoluteText,
                    movement: "\(absoluteSpoken) \(Copy.Spoken.from) \(priorSpoken)",
                    detailText: "\(text) \(Copy.Detail.inYear(previousYear))", detailMovement: nil,
                    previousYear: previousYear)
    }

    /// Builds the display from the displayed text: its digits decide zero, its sign the arrow and the tone.
    private static func make(kind: ChangeDisplay.Kind, key: MetricKey, sign: Double, text: String, absoluteText: String,
                             movement: String, detailText: String, detailMovement: String?,
                             previousYear: Int) -> ChangeDisplay {
        let shownChange = kind == .absolute ? absoluteText : text
        let isZero = MoneyFormatter.isZero(shownChange)
        let arrow: ChangeArrow = isZero ? .none : (sign > 0 ? .up : .down)
        let tone = tone(for: key.direction, sign: sign, isZero: isZero)
        let judgement = Copy.Numbers.spokenJudgement(tone, previousYear: previousYear)
        let spoken: String
        if isZero {
            spoken = Copy.Numbers.spokenSame(previousYear: previousYear)
        } else {
            spoken = ["\(direction(sign)) \(movement)", judgement].compactMap { $0 }.joined(separator: ", ")
        }
        let detailSpoken: String
        if let detailMovement {
            detailSpoken = [detailMovement, judgement].compactMap { $0 }.joined(separator: ", ")
        } else {
            detailSpoken = spoken
        }
        return ChangeDisplay(kind: kind, arrow: arrow, tone: tone, text: text, absoluteText: absoluteText,
                             word: Copy.Numbers.word(for: tone), spoken: spoken, detailText: detailText,
                             detailSpoken: detailSpoken)
    }

    /// "up" or "down", for VoiceOver.
    private static func direction(_ sign: Double) -> String { sign > 0 ? Copy.Spoken.up : Copy.Spoken.down }

    /// The value rounded to a number of decimals by the same path that formats it for the screen.
    private static func rounded(_ value: Double, decimals: Int) -> Double {
        Double(MoneyFormatter.fixed(value, decimals: decimals)) ?? value
    }
}
