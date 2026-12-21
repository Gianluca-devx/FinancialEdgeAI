//
//  MetricCalculatorTests.swift
//  SnapshotTests
//
//  The six computed metrics of spec D4 (Tests > MetricCalculator): each formula, the missing reasons, the history
//  alignment, the zero years, finite values and a JSON round trip. Every number is made up.
//

import Foundation
@testable import Snapshot
import Testing

/// A reported result built by hand: fiscal year -> value, the current year 2025, the prior 2024.
private func input(_ key: MetricKey, _ values: [Int: Double], broken: Bool = false) -> MetricResult {
    let current = values[2025]
    return MetricResult(
        key: key, current: current, previous: current == nil ? nil : values[2024],
        missing: current == nil ? .notInFiling : nil,
        previousMissing: current != nil && values[2024] == nil ? .notInFiling : nil,
        isComputed: false, isBasicEPS: false, includesRestrictedCash: false,
        source: nil,
        history: current == nil ? [] : values.keys.sorted().map {
            AnnualPoint(fiscalYear: $0, periodEnd: secDay("\($0)-12-31"), value: values[$0]!)
        },
        historyBroken: broken)
}

private func computed(_ key: MetricKey, _ inputs: [MetricResult]) -> MetricResult {
    MetricCalculator.result(for: key, inputs: Dictionary(uniqueKeysWithValues: inputs.map { ($0.key, $0) }))
}

private func isClose(_ value: Double?, _ expected: Double) -> Bool {
    guard let value else { return false }
    return abs(value - expected) < 1e-9
}

@Suite("MetricCalculator: formulas")
struct MetricCalculatorFormulaTests {

    /// (key, first input's 2025 and 2024 values, second input's, the expected 2025 and 2024 results)
    static let cases: [(MetricKey, [Double], [Double], [Double])] = [
        (.freeCashFlow, [500, 450], [120, 100], [380, 350]),
        (.operatingMargin, [90, 60], [450, 400], [20, 15]),
        (.netMargin, [-45, 20], [450, 400], [-10, 5]),
        (.debtToEquity, [800, 600], [400, 500], [2, 1.2]),
        (.currentRatio, [300, 250], [200, 250], [1.5, 1]),
        (.interestCoverage, [90, 60], [30, 40], [3, 1.5]),
    ]

    @Test("Each formula, for the current and the prior year", arguments: cases)
    func formula(key: MetricKey, first: [Double], second: [Double], expected: [Double]) {
        let result = computed(key, [input(key.inputs[0], [2025: first[0], 2024: first[1]]),
                                    input(key.inputs[1], [2025: second[0], 2024: second[1]])])
        #expect(isClose(result.current, expected[0]))
        #expect(isClose(result.previous, expected[1]))
        #expect(result.missing == nil)
        #expect(result.previousMissing == nil)
        #expect(result.isComputed)
        #expect(result.source == nil)
        #expect(!result.isBasicEPS && !result.includesRestrictedCash)
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
        #expect(isClose(result.history.last?.value, expected[0]))
    }

    @Test("Computed from the engine's results: free cash flow uses the capital spending magnitude")
    func fromEngine() {
        var facts = FactsBuilder()
        facts.history("NetCashProvidedByUsedInOperatingActivities", [2024: 450, 2025: 500])
        facts.history("PaymentsToAcquirePropertyPlantAndEquipment", [2024: -100, 2025: -120])
        facts.history("OperatingIncomeLoss", [2024: 60, 2025: 90])
        facts.history("InterestExpense", [2024: -40, 2025: -30])
        let report = Northvale.report(facts)
        let freeCashFlow = report.metrics.first { $0.key == .freeCashFlow }
        let coverage = report.metrics.first { $0.key == .interestCoverage }
        #expect(freeCashFlow?.current == 380)
        #expect(freeCashFlow?.previous == 350)
        #expect(coverage?.current == 3)
        #expect(coverage?.previous == 1.5)
    }
}

@Suite("MetricCalculator: missing reasons")
struct MetricCalculatorMissingTests {

    @Test("A missing input gives inputMissing with that input")
    func oneInputMissing() {
        let result = computed(.operatingMargin, [input(.operatingIncome, [2025: 90]), input(.revenue, [:])])
        #expect(result.current == nil)
        #expect(result.missing == .inputMissing([.revenue]))
        #expect(result.history.isEmpty)
    }

    @Test("Both inputs missing are listed in formula order")
    func bothInputsMissing() {
        let result = computed(.freeCashFlow, [input(.capitalSpending, [:]), input(.operatingCashFlow, [:])])
        #expect(result.missing == .inputMissing([.operatingCashFlow, .capitalSpending]))
    }

    @Test("A zero divisor gives divisorZero with the divisor",
          arguments: [MetricKey.operatingMargin, .netMargin, .debtToEquity, .currentRatio, .interestCoverage])
    func divisorZero(key: MetricKey) {
        let result = computed(key, [input(key.inputs[0], [2025: 90]), input(key.inputs[1], [2025: 0])])
        #expect(result.current == nil)
        #expect(result.missing == .divisorZero(key.inputs[1]))
    }

    @Test("Debt to equity with equity below zero gives negativeEquity")
    func negativeEquity() {
        let result = computed(.debtToEquity, [input(.totalDebt, [2025: 800, 2024: 700]),
                                              input(.shareholdersEquity, [2025: -10, 2024: 350])])
        #expect(result.current == nil)
        #expect(result.missing == .negativeEquity)
        #expect(result.previous == 2)
        #expect(result.previousMissing == nil)
        #expect(result.history.map(\.fiscalYear) == [2024])
    }

    @Test("Debt to equity: equity below zero gives negativeEquity even when total debt is missing (Amendment 1)")
    func negativeEquityWithoutDebt() {
        let result = computed(.debtToEquity, [input(.totalDebt, [:]),
                                              input(.shareholdersEquity, [2025: -40, 2024: -25])])
        #expect(result.current == nil)
        #expect(result.missing == .negativeEquity)
        #expect(result.previous == nil)
        #expect(result.previousMissing == nil)   // shown only beside a current value
        #expect(result.history.isEmpty)

        // The same with no total debt result at all.
        let alone = MetricCalculator.result(
            for: .debtToEquity, inputs: [.shareholdersEquity: input(.shareholdersEquity, [2025: -40])])
        #expect(alone.missing == .negativeEquity)
        #expect(MetricCalculator.compute(.debtToEquity, nil, -40) == .missing(.negativeEquity))

        // End to end: a filing with negative equity and no debt tag at all.
        var facts = FactsBuilder()
        facts.history("StockholdersEquity", [2024: -25, 2025: -40], instant: true)
        let report = Northvale.report(facts)
        #expect(report.metrics.first { $0.key == .totalDebt }?.missing == .notInFiling)
        #expect(report.metrics.first { $0.key == .debtToEquity }?.missing == .negativeEquity)
    }

    @Test("Debt to equity: equity of exactly zero gives divisorZero even when total debt is missing")
    func zeroEquityWithoutDebt() {
        let result = computed(.debtToEquity, [input(.totalDebt, [:]), input(.shareholdersEquity, [2025: 0])])
        #expect(result.missing == .divisorZero(.shareholdersEquity))
        #expect(MetricCalculator.compute(.debtToEquity, nil, 0) == .missing(.divisorZero(.shareholdersEquity)))
        #expect(MetricCalculator.compute(.debtToEquity, nil, -0.0) == .missing(.divisorZero(.shareholdersEquity)))
    }

    @Test("Debt to equity: a missing equity, or a positive one with no debt, still gives inputMissing")
    func debtToEquityInputsMissing() {
        #expect(MetricCalculator.compute(.debtToEquity, nil, 350) == .missing(.inputMissing([.totalDebt])))
        #expect(MetricCalculator.compute(.debtToEquity, 800, nil) == .missing(.inputMissing([.shareholdersEquity])))
        #expect(MetricCalculator.compute(.debtToEquity, nil, nil)
                == .missing(.inputMissing([.totalDebt, .shareholdersEquity])))
        #expect(MetricCalculator.compute(.debtToEquity, nil, -.infinity)
                == .missing(.inputMissing([.totalDebt, .shareholdersEquity])))
        // Another ratio is not changed: a missing numerator still comes first.
        #expect(MetricCalculator.compute(.currentRatio, nil, 0) == .missing(.inputMissing([.currentAssets])))
    }

    @Test("A prior year that cannot be computed gives previousMissing with its reason")
    func previousMissing() {
        let noPrior = computed(.operatingMargin, [input(.operatingIncome, [2025: 90, 2024: 60]),
                                                  input(.revenue, [2025: 450])])
        #expect(noPrior.previous == nil)
        #expect(noPrior.previousMissing == .inputMissing([.revenue]))

        let zeroPrior = computed(.operatingMargin, [input(.operatingIncome, [2025: 90, 2024: 60]),
                                                    input(.revenue, [2025: 450, 2024: 0])])
        #expect(zeroPrior.previousMissing == .divisorZero(.revenue))

        let noCurrent = computed(.operatingMargin, [input(.operatingIncome, [:]), input(.revenue, [2025: 450])])
        #expect(noCurrent.previousMissing == nil)
    }
}

@Suite("MetricCalculator: history")
struct MetricCalculatorHistoryTests {

    @Test("History points only where every input has a kept point for that fiscal year")
    func alignment() {
        let result = computed(.operatingMargin, [
            input(.operatingIncome, [2022: 40, 2023: 50, 2025: 90]),
            input(.revenue, [2021: 300, 2022: 400, 2023: 500, 2024: 400, 2025: 450]),
        ])
        #expect(result.history.map(\.fiscalYear) == [2022, 2023, 2025])
        #expect(result.history.map(\.value) == [10, 10, 20])
        #expect(result.history.map(\.periodEnd) == [secDay("2022-12-31"), secDay("2023-12-31"), secDay("2025-12-31")])
        #expect(!result.historyBroken)
    }

    @Test("History points only where every input has a kept point: the gaps on the divisor's side")
    func alignmentDivisorGaps() {
        let result = computed(.operatingMargin, [
            input(.operatingIncome, [2021: 30, 2022: 40, 2023: 50, 2024: 60, 2025: 90]),
            input(.revenue, [2022: 400, 2023: 500, 2025: 450]),
        ])
        #expect(result.history.map(\.fiscalYear) == [2022, 2023, 2025])
        #expect(result.history.map(\.value) == [10, 10, 20])
        #expect(result.previous == nil)
        #expect(result.previousMissing == .inputMissing([.revenue]))
    }

    @Test("A broken input history marks the computed history broken")
    func brokenInput() {
        let result = computed(.netMargin, [input(.netIncome, [2024: 30, 2025: 45], broken: true),
                                           input(.revenue, [2024: 400, 2025: 450])])
        #expect(result.historyBroken)
    }

    @Test("A zero-revenue year gives no margin point; the years around it keep theirs")
    func zeroRevenueYear() {
        var facts = FactsBuilder()
        facts.history("Revenues", [2021: 100, 2022: 80, 2023: 0, 2024: 50, 2025: 120])
        facts.history("OperatingIncomeLoss", [2021: 10, 2022: 8, 2023: -6, 2024: 5, 2025: 24])
        facts.history("NetIncomeLoss", [2021: 5, 2022: 4, 2023: -9, 2024: 2, 2025: 12])
        let report = Northvale.report(facts)
        for key in [MetricKey.operatingMargin, .netMargin] {
            let result = report.metrics.first { $0.key == key }
            #expect(result?.history.map(\.fiscalYear) == [2021, 2022, 2024, 2025])
        }
        #expect(report.metrics.first { $0.key == .revenue }?.history.count == 5)
        #expect(report.metrics.first { $0.key == .operatingMargin }?.current == 20)
    }

    @Test("A zero-interest year gives no coverage point; the years around it keep theirs")
    func zeroInterestYear() {
        var facts = FactsBuilder()
        facts.history("OperatingIncomeLoss", [2021: 40, 2022: 44, 2023: 48, 2024: 50, 2025: 60])
        facts.history("InterestExpense", [2021: 10, 2022: 0, 2023: 12, 2024: 10, 2025: 15])
        let result = Northvale.report(facts).metrics.first { $0.key == .interestCoverage }
        #expect(result?.history.map(\.fiscalYear) == [2021, 2023, 2024, 2025])
        #expect(result?.history.map(\.value) == [4, 4, 5, 4])
    }
}

@Suite("MetricCalculator: finite values and storage")
struct MetricCalculatorFiniteTests {

    /// Facts with an infinite and a NaN entry, and values whose ratios and sums overflow.
    static func extremeFacts() -> FactsBuilder {
        let a = TestFiling.tenK(2025)
        let amendment = TestFiling.tenK(2025, form: "10-K/A", sequence: 20, filed: "2026-05-01")
        var facts = FactsBuilder()
        // A later infinite revenue would win by rule 6 if it were read.
        facts.add("Revenues", a.year("2024-12-31", 1e-300), a.year("2025-12-31", 450),
                  amendment.year("2025-12-31", .infinity))
        facts.add("NetIncomeLoss", a.year("2025-12-31", 40), amendment.year("2025-12-31", .nan))
        // Operating margin for 2024: 1e308 / 1e-300 overflows.
        facts.add("OperatingIncomeLoss", a.year("2024-12-31", 1e308), a.year("2025-12-31", 90))
        // Free cash flow: −1.7e308 − 1.7e308 overflows.
        facts.add("NetCashProvidedByUsedInOperatingActivities", a.year("2025-12-31", -1.7e308))
        facts.add("PaymentsToAcquirePropertyPlantAndEquipment", a.year("2025-12-31", -1.7e308))
        // Total debt: the two long-term parts overflow.
        facts.add(MetricCatalog.TotalDebt.noncurrent, a.instant("2025-12-31", 1.7e308))
        facts.add(MetricCatalog.TotalDebt.currentPortion, a.instant("2025-12-31", 1.7e308))
        facts.add("StockholdersEquity", a.instant("2025-12-31", 1e-300))
        facts.add("AssetsCurrent", a.instant("2025-12-31", 1e308))
        facts.add("LiabilitiesCurrent", a.instant("2025-12-31", 1e-300))
        return facts
    }

    @Test("Every value is finite: infinite and NaN entries are ignored, overflowing results are missing")
    func everyValueFinite() {
        let report = Northvale.report(Self.extremeFacts())
        for result in report.metrics {
            for value in [result.current, result.previous].compactMap({ $0 }) + result.history.map(\.value) {
                #expect(value.isFinite, "\(result.key) has \(value)")
            }
        }
        let metric = { (key: MetricKey) in report.metrics.first { $0.key == key } }
        #expect(metric(.revenue)?.current == 450)
        #expect(metric(.netIncome)?.current == 40)
        #expect(metric(.operatingMargin)?.current == 20)
        #expect(metric(.operatingMargin)?.previous == nil)
        #expect(metric(.operatingMargin)?.previousMissing == .divisorZero(.revenue))
        #expect(metric(.freeCashFlow)?.current == nil)
        #expect(metric(.freeCashFlow)?.missing == .inputMissing([.operatingCashFlow, .capitalSpending]))
        #expect(metric(.totalDebt)?.current == nil)
        #expect(metric(.currentRatio)?.current == nil)
        #expect(metric(.currentRatio)?.missing == .divisorZero(.currentLiabilities))
    }

    @Test("A reported key given to the calculator gives no value, and does not crash")
    func reportedKey() {
        let result = MetricCalculator.result(for: .revenue, inputs: [.revenue: input(.revenue, [2025: 450])])
        #expect(result.current == nil)
        #expect(result.previous == nil)
        #expect(result.history.isEmpty)
    }

    @Test("A non-finite input given by hand counts as missing")
    func nonFiniteInput() {
        let result = computed(.currentRatio, [input(.currentAssets, [2025: .infinity]),
                                              input(.currentLiabilities, [2025: 100])])
        #expect(result.current == nil)
        #expect(result.missing == .inputMissing([.currentAssets]))
    }

    @Test("The report's metrics round-trip through JSON")
    func roundTrip() throws {
        var facts = FactsBuilder()
        facts.history("Revenues", [2021: 320, 2022: 350, 2023: 380, 2024: 410, 2025: 450])
        facts.history("OperatingIncomeLoss", [2023: 38, 2024: 41, 2025: 54])
        facts.history("EarningsPerShareBasic", [2024: 1.9, 2025: 2.15], unit: "USD/shares")
        facts.history(MetricCatalog.restrictedCashTag, [2024: 60, 2025: 85], instant: true)
        facts.history("StockholdersEquity", [2024: 300, 2025: -20], instant: true)
        facts.history(MetricCatalog.TotalDebt.longTermDebt, [2024: 650, 2025: 700], instant: true)
        facts.add("LiabilitiesCurrent", unit: "CAD", TestFiling.tenK(2025).instant("2025-12-31", 200))
        let metrics = Northvale.report(facts).metrics
        let data = try JSONEncoder().encode(metrics)
        #expect(try JSONDecoder().decode([MetricResult].self, from: data) == metrics)
        #expect(metrics.contains { $0.missing == .otherCurrency("CAD") })
        #expect(metrics.contains { $0.missing == .negativeEquity })
    }
}
