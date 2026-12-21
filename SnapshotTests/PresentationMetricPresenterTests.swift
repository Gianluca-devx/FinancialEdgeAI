//
//  PresentationMetricPresenterTests.swift
//  SnapshotTests
//
//  Key cards, rows and the number detail (spec, UI and UX): values, pills, extra lines, VoiceOver strings, the chart
//  and "Where this number comes from". Made-up numbers only.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: metrics")
struct PresentationMetricPresenterTests {

    typealias S = PresentationSamples
    static let minus = "\u{2212}"

    static func card(_ metric: MetricResult) -> MetricCardDisplay {
        MetricPresenter.card(metric, fiscalYear: 2025, metrics: S.metrics)
    }

    // MARK: Cards

    @Test("A reported key card: value, pill, word and the prior-year line")
    func reportedCard() {
        let card = Self.card(S.metric(.revenue))
        #expect(card.label == "Revenue")
        #expect(card.valueText == "$4.21B")
        #expect(card.pill?.text == "+9.1%")
        #expect(card.pill?.combinedText == "+9.1% \u{00B7} Better")
        #expect(card.pill?.arrow == .up)
        #expect(card.tone == .better)
        #expect(card.extraLine == "2024: $3.86B")
        #expect(!card.isMissing)
        #expect(card.accessibilityLabel == "Revenue, 4.21 billion dollars, up 9.1 percent, better than fiscal year 2024")
    }

    @Test("Net income's extra line is the net margin")
    func netIncomeCard() {
        let card = Self.card(S.metric(.netIncome))
        #expect(card.extraLine == "Margin 10.0% \u{00B7} computed")
        #expect(card.pill?.text == "+16.7%")
    }

    @Test("A computed key card says so in its extra line and its spoken label")
    func computedCard() {
        let card = Self.card(S.metric(.currentRatio))
        #expect(card.valueText == "1.66")
        #expect(card.extraLine == "Computed \u{00B7} 2024: 1.74")
        #expect(card.pill?.text == "\(Self.minus)0.08")
        #expect(card.pill?.word == "Worse")
        #expect(card.pill?.arrow == .down)
        #expect(card.isComputed)
        #expect(card.accessibilityLabel == "Current ratio, 1.66, down 0.08, worse than fiscal year 2024, computed")

        let freeCashFlow = Self.card(S.metric(.freeCashFlow))
        #expect(freeCashFlow.extraLine == "Computed \u{00B7} 2024: $410M")
        #expect(freeCashFlow.accessibilityLabel
                == "Free cash flow, 470 million dollars, up 14.6 percent, better than fiscal year 2024, computed")
    }

    @Test("With no prior value: no pill, and the extra line says so")
    func noPrior() {
        let card = Self.card(S.reported(.revenue, 48_200_000, nil, tag: "Revenues"))
        #expect(card.pill == nil)
        #expect(card.extraLine == "No 2024 value")
        #expect(card.accessibilityLabel == "Revenue, 48.2 million dollars, no value for fiscal year 2024")

        let computed = Self.card(S.computed(.debtToEquity, 0.40, nil))
        #expect(computed.pill == nil)
        #expect(computed.extraLine == "Computed \u{00B7} no 2024 value")
        #expect(computed.accessibilityLabel == "Debt to equity, 0.4, no value for fiscal year 2024, computed")

        let netIncome = Self.card(S.reported(.netIncome, 4_100_000, nil, tag: "NetIncomeLoss"))
        #expect(netIncome.extraLine == "No 2024 value")
    }

    @Test("Basic EPS is marked")
    func basicEPS() {
        let card = Self.card(S.reported(.epsDiluted, 2.66, 2.27, tag: "EarningsPerShareBasic", isBasicEPS: true))
        #expect(card.extraLine == "Basic \u{00B7} 2024: $2.27")
        #expect(card.accessibilityLabel == "EPS (per share), 2.66 dollars per share, up 17.2 percent, better than fiscal year 2024, basic")
    }

    @Test("A missing value shows its label and its reason, and VoiceOver reads both")
    func missingCard() {
        let card = Self.card(S.computed(.freeCashFlow, nil, nil, missing: .inputMissing([.capitalSpending])))
        #expect(card.isMissing)
        #expect(card.valueText == nil)
        #expect(card.pill == nil)
        #expect(card.extraLine == nil)
        #expect(card.missingLabel == "Not reported")
        let reason = "The SEC's data for this filing doesn't include capital spending, so free cash flow can't be "
            + "computed. The app never estimates a missing number."
        #expect(card.missingReason == reason)
        #expect(card.accessibilityLabel == "Free cash flow, not reported, \(reason)")

        let blocked = Self.card(S.computed(.debtToEquity, nil, nil, missing: .negativeEquity))
        #expect(blocked.missingLabel == "Not available")
        #expect(blocked.accessibilityLabel
                == "Debt to equity, not available, Shareholders' equity is below zero, so this ratio has no meaning.")
    }

    @Test("A metric absent from the list still shows a reason")
    func absentMetric() {
        let reported = MetricPresenter.result(.cash, in: [])
        #expect(reported.missing == .notInFiling)
        let computed = MetricPresenter.result(.currentRatio, in: [])
        #expect(computed.missing == .inputMissing([.currentAssets, .currentLiabilities]))
        #expect(Self.card(computed).missingReason?.isEmpty == false)
    }

    // MARK: Rows

    @Test("Rows: computed rows have their subtitle, magnitudes are positive, missing rows show the label")
    func rows() {
        let margin = MetricPresenter.row(S.metric(.operatingMargin), fiscalYear: 2025)
        #expect(margin.subtitle == "Computed by the app")
        #expect(margin.valueText == "14.0%")
        #expect(margin.change?.text == "+1.2 pts")
        #expect(margin.accessibilityLabel
                == "Operating margin, 14 percent, up 1.2 points, better than fiscal year 2024, computed")

        let capex = MetricPresenter.row(S.metric(.capitalSpending), fiscalYear: 2025)
        #expect(capex.subtitle == nil)
        #expect(capex.valueText == "$210M")
        #expect(capex.change?.word == nil)

        let cash = MetricPresenter.row(S.metric(.cash), fiscalYear: 2025)
        #expect(cash.subtitle == "Includes restricted cash")

        let missing = MetricPresenter.row(S.reported(.interestExpense, nil, nil, tag: "InterestExpense"), fiscalYear: 2025)
        #expect(missing.isMissing)
        #expect(missing.valueText == "Not reported")
        #expect(missing.change == nil)
        #expect(missing.missingReason == "The SEC's data for this filing doesn't include interest expense.")
    }

    // MARK: Detail

    @Test("The detail of an amount: subtitle, value, pill and source")
    func detail() {
        let detail = MetricPresenter.detail(S.metric(.revenue), snapshot: S.snapshot())
        #expect(detail.title == "Revenue")
        #expect(detail.subtitle == "Northvale Instruments \u{00B7} fiscal year 2025")
        #expect(detail.valueText == "$4.21B")
        #expect(detail.valueAccessibilityLabel == "4.21 billion dollars")
        #expect(detail.pill?.combinedText == "+$351M (+9.1%) vs 2024 \u{00B7} Better")
        #expect(detail.pill?.accessibilityLabel
                == "up 351 million dollars, or 9.1 percent, better than fiscal year 2024")
        #expect(detail.noPriorLine == nil)
        #expect(detail.sourceHeading == "Where this number comes from")
        #expect(detail.sourceRows == [
            DetailRowDisplay(label: "Report", value: "Form 10-K \u{00B7} fiscal year 2025"),
            DetailRowDisplay(label: "Period", value: "Sep 29, 2024 \u{2013} Sep 27, 2025"),
            DetailRowDisplay(label: "Exact value", value: "$4,210,000,000"),
        ])
        #expect(detail.notes.isEmpty)
    }

    @Test("The chart: 5 fiscal years ending at the current one, spoken bar by bar")
    func chart() throws {
        let chart = try #require(MetricPresenter.detail(S.metric(.revenue), snapshot: S.snapshot()).chart)
        #expect(chart.heading == "Last 5 years")
        #expect(chart.accessibilityLabel == "Revenue over the last 5 years")
        #expect(chart.slots.map(\.yearLabel) == ["2021", "2022", "2023", "2024", "2025"])
        #expect(chart.slots.map(\.valueText) == ["$3.12B", "$3.41B", "$3.58B", "$3.86B", "$4.21B"])
        #expect(chart.slots.map(\.isCurrent) == [false, false, false, false, true])
        #expect(chart.slots[2].accessibilityLabel == "fiscal year 2023, 3.58 billion dollars")
        #expect(chart.breakNote == nil)
        #expect(!chart.hasNegativeValues)
        #expect(chart.lowerBound == 0)
        #expect(chart.upperBound == 4_210_000_000)
    }

    @Test("A missing year inside the range is an n/a slot")
    func chartGap() throws {
        let metric = S.reported(.revenue, 4_210_000_000, 3_859_000_000, tag: "Revenues",
                                history: [2021: 3_120_000_000, 2022: 3_410_000_000, 2024: 3_859_000_000,
                                          2025: 4_210_000_000])
        let chart = try #require(MetricPresenter.chart(metric, fiscalYear: 2025))
        #expect(chart.slots.count == 5)
        #expect(chart.slots[2].value == nil)
        #expect(chart.slots[2].valueText == "n/a")
        #expect(chart.slots[2].accessibilityLabel == "fiscal year 2023, not reported")
    }

    @Test("Years before a history break are not drawn, and the note is shown")
    func chartBreak() throws {
        let metric = S.reported(.revenue, 4_210_000_000, 3_859_000_000, tag: "Revenues",
                                history: [2023: 3_580_000_000, 2024: 3_859_000_000, 2025: 4_210_000_000],
                                historyBroken: true)
        let chart = try #require(MetricPresenter.chart(metric, fiscalYear: 2025))
        #expect(chart.slots.map(\.fiscalYear) == [2023, 2024, 2025])
        #expect(chart.heading == "Last 3 years")
        #expect(chart.breakNote == "Earlier years were reported on a different basis")
    }

    @Test("Negative values go below zero; one year has its own heading")
    func chartNegative() throws {
        let metric = S.reported(.netIncome, 42_000_000, -18_500_000, tag: "NetIncomeLoss",
                                history: [2023: -30_000_000, 2024: -18_500_000, 2025: 42_000_000])
        let chart = try #require(MetricPresenter.chart(metric, fiscalYear: 2025))
        #expect(chart.hasNegativeValues)
        #expect(chart.lowerBound == -30_000_000)
        #expect(chart.slots[0].valueText == "\(Self.minus)$30.0M")
        #expect(chart.slots[0].accessibilityLabel == "fiscal year 2023, minus 30 million dollars")

        let single = try #require(MetricPresenter.chart(S.computed(.currentRatio, 1.66, nil), fiscalYear: 2025))
        #expect(single.slots.count == 1)
        #expect(single.heading == "Fiscal year 2025")
        #expect(single.accessibilityLabel == "Current ratio in fiscal year 2025")
    }

    @Test("A history longer than 5 years is cut to the last 5; magnitudes are drawn positive")
    func chartLimits() throws {
        let metric = S.reported(.capitalSpending, -210_000_000, -190_000_000, tag: "PaymentsToAcquireProductiveAssets",
                                history: [2019: -100_000_000, 2020: -120_000_000, 2021: -150_000_000,
                                          2022: -170_000_000, 2023: -180_000_000, 2024: -190_000_000,
                                          2025: -210_000_000])
        let chart = try #require(MetricPresenter.chart(metric, fiscalYear: 2025))
        #expect(chart.slots.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(chart.slots.allSatisfy { ($0.value ?? 0) > 0 })
        #expect(!chart.hasNegativeValues)
    }

    @Test("A revised value names the amendment")
    func revised() {
        let source = S.source("Revenues", accession: "0009876543-26-000011", form: "10-K/A",
                              filed: S.date("2026-03-03"))
        let metric = S.reported(.revenue, 4_215_000_000, 3_859_000_000, tag: "Revenues", source: source)
        let detail = MetricPresenter.detail(metric, snapshot: S.snapshot(replacing: metric))
        #expect(detail.sourceRows.first == DetailRowDisplay(label: "Report",
                                                            value: "Revised in Form 10-K/A filed Mar 3, 2026"))
    }

    @Test("A computed value whose input was revised names the amendment")
    func revisedInput() {
        let source = S.source("NetCashProvidedByUsedInOperatingActivities", accession: "0009876543-26-000011",
                              form: "10-K/A", filed: S.date("2026-03-03"))
        let input = S.reported(.operatingCashFlow, 690_000_000, 600_000_000,
                               tag: "NetCashProvidedByUsedInOperatingActivities", source: source)
        let detail = SnapshotPresenter.detail(.freeCashFlow, in: S.snapshot(replacing: input))
        #expect(detail.sourceRows.first == DetailRowDisplay(label: "Report",
                                                            value: "Revised in Form 10-K/A filed Mar 3, 2026"))
        // The other computed values keep the filing's own line.
        #expect(SnapshotPresenter.detail(.currentRatio, in: S.snapshot(replacing: input)).sourceRows.first
                == DetailRowDisplay(label: "Report", value: "Form 10-K \u{00B7} fiscal year 2025"))
    }

    @Test("Net income with no net margin falls back to the prior-year line")
    func netIncomeWithoutMargin() {
        let noMargin = S.computed(.netMargin, nil, nil, missing: .divisorZero(.revenue))
        let metrics = S.metrics.map { $0.key == .netMargin ? noMargin : $0 }
        let card = MetricPresenter.card(S.metric(.netIncome), fiscalYear: 2025, metrics: metrics)
        #expect(card.extraLine == "2024: $361M")
    }

    @Test("An instant value reads On <date>, and restricted cash is noted")
    func instant() {
        let detail = SnapshotPresenter.detail(.cash, in: S.snapshot())
        #expect(detail.sourceRows[1] == DetailRowDisplay(label: "Period", value: "On Sep 27, 2025"))
        #expect(detail.notes == ["Includes restricted cash"])
    }

    @Test("A computed value names its inputs with their exact values")
    func computedDetail() {
        let detail = SnapshotPresenter.detail(.freeCashFlow, in: S.snapshot())
        #expect(detail.sourceRows == [
            DetailRowDisplay(label: "Report", value: "Form 10-K \u{00B7} fiscal year 2025"),
            DetailRowDisplay(label: "Period", value: "Sep 29, 2024 \u{2013} Sep 27, 2025"),
            DetailRowDisplay(label: "Exact value",
                             value: "Computed from operating cash flow $680,000,000 and capital spending $210,000,000"),
        ])
        let ratio = SnapshotPresenter.detail(.debtToEquity, in: S.snapshot())
        #expect(ratio.pill?.combinedText == "\(Self.minus)0.09 vs 2024 \u{00B7} Better")
        #expect(ratio.sourceRows[1].value == "On Sep 27, 2025")
    }

    @Test("A missing detail shows the reason and no chart; a detail with no prior says so")
    func missingDetail() {
        let missing = S.computed(.currentRatio, nil, nil, missing: .divisorZero(.currentLiabilities))
        let detail = MetricPresenter.detail(missing, snapshot: S.snapshot(replacing: missing))
        #expect(detail.isMissing)
        #expect(detail.chart == nil)
        #expect(detail.missingLabel == "Not available")
        #expect(detail.missingReason == "The filing reports current liabilities as zero, so this can't be computed.")

        let noPrior = S.reported(.revenue, 48_200_000, nil, tag: "Revenues")
        let second = MetricPresenter.detail(noPrior, snapshot: S.snapshot(replacing: noPrior))
        #expect(second.pill == nil)
        #expect(second.noPriorLine == "No 2024 value")
    }

    @Test("Basic EPS is explained on the detail")
    func basicDetail() {
        let metric = S.reported(.epsDiluted, 0.35, -0.12, tag: "EarningsPerShareBasic", isBasicEPS: true)
        let detail = MetricPresenter.detail(metric, snapshot: S.snapshot(replacing: metric))
        #expect(detail.notes == ["Basic EPS: this filing doesn't report diluted EPS."])
        #expect(detail.sourceRows.last == DetailRowDisplay(label: "Exact value", value: "$0.35"))
        #expect(detail.pill?.combinedText == "+$0.47 from \(Self.minus)$0.12 in 2024 \u{00B7} Better")
    }
}
