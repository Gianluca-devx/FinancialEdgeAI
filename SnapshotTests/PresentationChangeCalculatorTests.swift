//
//  PresentationChangeCalculatorTests.swift
//  SnapshotTests
//
//  The change text, tone, arrow, visible word and spoken phrase (spec D4 "Change text", D8, Tests > Presentation).
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: changes")
struct PresentationChangeCalculatorTests {

    static let minus = "\u{2212}"

    @Test("An amount with a prior value above 0 shows the percent change")
    func percent() {
        let change = ChangeCalculator.change(for: .revenue, current: 4_210_000_000, previous: 3_859_000_000,
                                             previousYear: 2024)
        #expect(change.kind == .percent)
        #expect(change.text == "+9.1%")
        #expect(change.absoluteText == "+$351M")
        #expect(change.detailText == "+$351M (+9.1%) vs 2024")
        #expect(change.arrow == .up)
        #expect(change.tone == .better)
        #expect(change.word == "Better")
        #expect(change.spoken == "up 9.1 percent, better than fiscal year 2024")
        #expect(change.detailSpoken == "up 351 million dollars, or 9.1 percent, better than fiscal year 2024")
    }

    @Test("EPS with a prior value above 0 shows the percent change")
    func epsPercent() {
        let change = ChangeCalculator.change(for: .epsDiluted, current: 2.66, previous: 2.27, previousYear: 2024)
        #expect(change.text == "+17.2%")
        #expect(change.detailText == "+$0.39 (+17.2%) vs 2024")
        #expect(change.tone == .better)
    }

    @Test("A prior value of zero shows the absolute change from the prior value")
    func priorZero() {
        let change = ChangeCalculator.change(for: .netIncome, current: 50_000_000, previous: 0, previousYear: 2024)
        #expect(change.kind == .absolute)
        #expect(change.text == "+$50.0M from $0")
        #expect(change.tone == .better)
        #expect(change.arrow == .up)
    }

    @Test("A prior value below zero shows the absolute change from the prior value")
    func priorNegative() {
        let change = ChangeCalculator.change(for: .netIncome, current: 120_000_000, previous: -80_000_000,
                                             previousYear: 2024)
        #expect(change.kind == .absolute)
        #expect(change.text == "+$200M from \(Self.minus)$80.0M")
        #expect(change.detailText == "+$200M from \(Self.minus)$80.0M in 2024")
        #expect(change.spoken == "up 200 million dollars from minus 80 million dollars, better than fiscal year 2024")
        #expect(change.tone == .better)

        let worse = ChangeCalculator.change(for: .netIncome, current: -95_000_000, previous: -80_000_000,
                                            previousYear: 2024)
        #expect(worse.text == "\(Self.minus)$15.0M from \(Self.minus)$80.0M")
        #expect(worse.arrow == .down)
        #expect(worse.tone == .worse)
        #expect(worse.word == "Worse")

        let eps = ChangeCalculator.change(for: .epsDiluted, current: 0.35, previous: -0.12, previousYear: 2024)
        #expect(eps.text == "+$0.47 from \(Self.minus)$0.12")
    }

    @Test("A prior so close to 0 that the percent overflows shows the absolute change, never inf")
    func priorTooSmallForPercent() {
        let change = ChangeCalculator.change(for: .revenue, current: 1_000_000_000, previous: 1e-310, previousYear: 2024)
        #expect(change.kind == .absolute)
        #expect(change.text == "+$1.00B from $0")
        #expect(change.arrow == .up)
        #expect(change.tone == .better)
        #expect(!change.text.lowercased().contains("inf") && !change.text.lowercased().contains("nan"))
    }

    @Test("A ratio shows the difference with 2 decimals")
    func ratio() {
        let debt = ChangeCalculator.change(for: .debtToEquity, current: 0.40, previous: 0.49, previousYear: 2024)
        #expect(debt.kind == .ratioDifference)
        #expect(debt.text == "\(Self.minus)0.09")
        #expect(debt.arrow == .down)
        #expect(debt.tone == .better)
        #expect(debt.word == "Better")
        #expect(debt.detailText == "\(Self.minus)0.09 vs 2024")

        let current = ChangeCalculator.change(for: .currentRatio, current: 1.66, previous: 1.74, previousYear: 2024)
        #expect(current.text == "\(Self.minus)0.08")
        #expect(current.tone == .worse)
        #expect(current.word == "Worse")
        #expect(current.spoken == "down 0.08, worse than fiscal year 2024")
    }

    @Test("A ratio's difference is the difference of the two values as shown")
    func ratioAsShown() {
        // 1.664 shows as 1.66 and 1.736 as 1.74: the pill reads -0.08, not -0.07.
        let change = ChangeCalculator.change(for: .currentRatio, current: 1.664, previous: 1.736, previousYear: 2024)
        #expect(change.text == "\(Self.minus)0.08")
    }

    @Test("A margin shows points with 1 decimal")
    func points() {
        let change = ChangeCalculator.change(for: .operatingMargin, current: 14.0, previous: 12.8, previousYear: 2024)
        #expect(change.kind == .points)
        #expect(change.text == "+1.2 pts")
        #expect(change.detailText == "+1.2 pts vs 2024")
        #expect(change.spoken == "up 1.2 points, better than fiscal year 2024")
        let one = ChangeCalculator.change(for: .netMargin, current: 11.0, previous: 10.0, previousYear: 2024)
        #expect(one.spoken == "up 1 point, better than fiscal year 2024")
    }

    @Test("A change that rounds to zero is neutral, with no arrow and no word")
    func roundsToZero() {
        let amount = ChangeCalculator.change(for: .revenue, current: 1_000_400_000, previous: 1_000_000_000,
                                             previousYear: 2024)
        #expect(amount.text == "0.0%")
        #expect(amount.arrow == .none)
        #expect(amount.tone == .neutral)
        #expect(amount.word == nil)
        #expect(amount.isZero)
        #expect(amount.spoken == "same as fiscal year 2024")

        let down = ChangeCalculator.change(for: .revenue, current: 999_600_000, previous: 1_000_000_000,
                                           previousYear: 2024)
        #expect(down.text == "0.0%")
        #expect(down.arrow == .none)

        let ratio = ChangeCalculator.change(for: .currentRatio, current: 1.664, previous: 1.661, previousYear: 2024)
        #expect(ratio.text == "0.00")
        #expect(ratio.tone == .neutral)
        #expect(ratio.arrow == .none)

        let margin = ChangeCalculator.change(for: .operatingMargin, current: 14.04, previous: 14.01, previousYear: 2024)
        #expect(margin.text == "0.0 pts")
        #expect(margin.tone == .neutral)
        #expect(margin.word == nil)

        let same = ChangeCalculator.change(for: .netIncome, current: 0, previous: 0, previousYear: 2024)
        #expect(same.arrow == .none)
        #expect(same.tone == .neutral)
        #expect(same.spoken == "same as fiscal year 2024")
    }

    @Test("A neutral metric has an arrow but no tone and no word")
    func neutralDirection() {
        let change = ChangeCalculator.change(for: .cash, current: 520_000_000, previous: 504_000_000, previousYear: 2024)
        #expect(change.text == "+3.2%")
        #expect(change.arrow == .up)
        #expect(change.tone == .neutral)
        #expect(change.word == nil)
        #expect(change.spoken == "up 3.2 percent")
    }

    @Test("Capital spending and interest expense change as magnitudes")
    func magnitudes() {
        let change = ChangeCalculator.change(for: .capitalSpending, current: -210_000_000, previous: -190_000_000,
                                             previousYear: 2024)
        #expect(change.text == "+10.5%")
        #expect(change.arrow == .up)
        #expect(change.tone == .neutral)
    }

    /// Values that go up for each kind: (current, previous).
    static func rise(_ kind: ValueKind) -> (Double, Double) {
        switch kind {
        case .amount: (110_000_000, 100_000_000)
        case .perShare: (1.10, 1.00)
        case .ratio: (1.50, 1.20)
        case .percent: (15.0, 12.0)
        }
    }

    /// Spec D4, "Direction", written out here so that a wrong direction in `MetricKey+Info` fails the test (the test
    /// must not read the table it checks).
    static let specDirections: [MetricKey: MetricDirection] = [
        .revenue: .higherIsBetter, .operatingIncome: .higherIsBetter, .netIncome: .higherIsBetter,
        .epsDiluted: .higherIsBetter, .operatingCashFlow: .higherIsBetter, .freeCashFlow: .higherIsBetter,
        .operatingMargin: .higherIsBetter, .netMargin: .higherIsBetter, .currentRatio: .higherIsBetter,
        .interestCoverage: .higherIsBetter, .shareholdersEquity: .higherIsBetter,
        .debtToEquity: .lowerIsBetter, .totalDebt: .lowerIsBetter,
        .cash: .neutral, .capitalSpending: .neutral, .interestExpense: .neutral, .currentAssets: .neutral,
        .currentLiabilities: .neutral,
    ]

    @Test("The spec's direction table covers every metric once")
    func directionTable() {
        #expect(Set(Self.specDirections.keys) == Set(MetricKey.allCases))
    }

    @Test("The tone follows the metric's direction", arguments: MetricKey.allCases)
    func tonesPerDirection(key: MetricKey) throws {
        let direction = try #require(Self.specDirections[key])
        #expect(key.direction == direction, "\(key) has the direction \(key.direction), the spec says \(direction)")
        let (high, low) = Self.rise(key.valueKind)
        let up = ChangeCalculator.change(for: key, current: high, previous: low, previousYear: 2024)
        let down = ChangeCalculator.change(for: key, current: low, previous: high, previousYear: 2024)
        #expect(up.arrow == .up)
        #expect(down.arrow == .down)
        switch direction {
        case .higherIsBetter:
            #expect(up.tone == .better && up.word == "Better")
            #expect(down.tone == .worse && down.word == "Worse")
        case .lowerIsBetter:
            #expect(up.tone == .worse && up.word == "Worse")
            #expect(down.tone == .better && down.word == "Better")
        case .neutral:
            #expect(up.tone == .neutral && up.word == nil)
            #expect(down.tone == .neutral && down.word == nil)
        }
    }

    @Test("The visible word is Better, Worse, or none")
    func visibleWord() {
        #expect(Copy.Numbers.word(for: .better) == "Better")
        #expect(Copy.Numbers.word(for: .worse) == "Worse")
        #expect(Copy.Numbers.word(for: .neutral) == nil)
        #expect(ChangeCalculator.tone(for: .higherIsBetter, sign: 1, isZero: true) == .neutral)
        #expect(ChangeCalculator.tone(for: .lowerIsBetter, sign: -1, isZero: false) == .better)
    }
}
