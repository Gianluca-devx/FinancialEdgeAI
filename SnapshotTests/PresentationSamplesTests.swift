//
//  PresentationSamplesTests.swift
//  SnapshotTests
//
//  Made-up companies and numbers for the Presentation tests (the canvas's fictional Northvale Instruments). No real
//  company, ticker, CIK or reported number.
//

import Foundation
@testable import Snapshot

nonisolated enum PresentationSamples {

    static func date(_ string: String) -> Date { SECDate.parse(string)! }

    static let accession = "0009876543-26-000004"
    static let periodStart = date("2024-09-29")
    static let periodEnd = date("2025-09-27")

    static let filing = AnnualFiling(form: "10-K", accession: accession, filingDate: date("2026-02-24"),
                                     reportDate: periodEnd, primaryDocument: "nvli-20250927.htm", isXBRL: true)

    static func source(_ tag: String, instant: Bool = false, accession: String = accession, form: String = "10-K",
                       filed: Date = date("2026-02-24")) -> MetricSource {
        MetricSource(tags: [tag], accession: accession, form: form, filed: filed,
                     periodStart: instant ? nil : periodStart, periodEnd: periodEnd)
    }

    /// The history of `values`, keyed by fiscal year.
    static func history(_ values: [Int: Double]) -> [AnnualPoint] {
        values.keys.sorted().map { year in
            AnnualPoint(fiscalYear: year, periodEnd: date("\(year)-09-27"), value: values[year]!)
        }
    }

    static func reported(_ key: MetricKey, _ current: Double?, _ previous: Double?, tag: String,
                         instant: Bool = false, missing: MissingReason? = nil, isBasicEPS: Bool = false,
                         includesRestrictedCash: Bool = false, source: MetricSource? = nil,
                         history: [Int: Double]? = nil, historyBroken: Bool = false) -> MetricResult {
        var points: [Int: Double] = [:]
        if let current { points[2025] = current }
        if let previous { points[2024] = previous }
        return MetricResult(
            key: key, current: current, previous: previous, missing: current == nil ? (missing ?? .notInFiling) : nil,
            previousMissing: current != nil && previous == nil ? .notInFiling : nil, isComputed: false,
            isBasicEPS: isBasicEPS, includesRestrictedCash: includesRestrictedCash,
            source: current == nil ? nil : (source ?? self.source(tag, instant: instant)),
            history: self.history(history ?? points), historyBroken: historyBroken)
    }

    static func computed(_ key: MetricKey, _ current: Double?, _ previous: Double?, missing: MissingReason? = nil,
                         history: [Int: Double]? = nil, historyBroken: Bool = false) -> MetricResult {
        var points: [Int: Double] = [:]
        if let current { points[2025] = current }
        if let previous { points[2024] = previous }
        return MetricResult(
            key: key, current: current, previous: previous,
            missing: current == nil ? (missing ?? .inputMissing(key.inputs)) : nil,
            previousMissing: current != nil && previous == nil ? .inputMissing(key.inputs) : nil, isComputed: true,
            isBasicEPS: false, includesRestrictedCash: false, source: nil, history: self.history(history ?? points),
            historyBroken: historyBroken)
    }

    /// Northvale's 18 metrics for fiscal year 2025, every one with a prior year.
    static let metrics: [MetricResult] = [
        reported(.revenue, 4_210_000_000, 3_859_000_000, tag: "Revenues",
                 history: [2021: 3_120_000_000, 2022: 3_410_000_000, 2023: 3_580_000_000, 2024: 3_859_000_000,
                           2025: 4_210_000_000]),
        reported(.operatingIncome, 589_400_000, 494_000_000, tag: "OperatingIncomeLoss"),
        reported(.netIncome, 421_000_000, 360_800_000, tag: "NetIncomeLoss"),
        reported(.epsDiluted, 2.66, 2.27, tag: "EarningsPerShareDiluted"),
        reported(.operatingCashFlow, 680_000_000, 600_000_000, tag: "NetCashProvidedByUsedInOperatingActivities"),
        reported(.capitalSpending, -210_000_000, -190_000_000, tag: "PaymentsToAcquirePropertyPlantAndEquipment"),
        reported(.interestExpense, 49_950_000, 48_430_000, tag: "InterestExpense"),
        reported(.cash, 520_000_000, 504_000_000, tag: "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents",
                 instant: true, includesRestrictedCash: true),
        reported(.currentAssets, 1_660_000_000, 1_566_000_000, tag: "AssetsCurrent", instant: true),
        reported(.currentLiabilities, 1_000_000_000, 900_000_000, tag: "LiabilitiesCurrent", instant: true),
        reported(.shareholdersEquity, 2_500_000_000, 2_200_000_000, tag: "StockholdersEquity", instant: true),
        reported(.totalDebt, 1_000_000_000, 1_078_000_000, tag: "LongTermDebt", instant: true),
        computed(.freeCashFlow, 470_000_000, 410_000_000),
        computed(.operatingMargin, 14.0, 12.8),
        computed(.netMargin, 10.0, 9.35),
        computed(.debtToEquity, 0.40, 0.49),
        computed(.currentRatio, 1.66, 1.74),
        computed(.interestCoverage, 11.8, 10.2),
    ]

    static func snapshot(name: String = "Northvale Instruments", tickers: [String] = ["NVLI"],
                         exchange: String? = "Nasdaq", industry: String? = "Industrial instruments",
                         metrics: [MetricResult] = metrics, texts: CompanyTexts = .pending,
                         savedAt: Date = Date(timeIntervalSince1970: 1_797_400_000)) -> CompanySnapshot {
        CompanySnapshot(schemaVersion: CompanySnapshot.currentSchemaVersion, cik: 9_876_543, name: name, tickers: tickers,
                        exchange: exchange, industry: industry, fiscalYear: 2025, filing: filing, metrics: metrics,
                        businessText: nil, texts: texts, savedAt: savedAt)
    }

    /// The snapshot with one metric replaced.
    static func snapshot(replacing metric: MetricResult) -> CompanySnapshot {
        snapshot(metrics: metrics.map { $0.key == metric.key ? metric : $0 })
    }

    static func metric(_ key: MetricKey) -> MetricResult { metrics.first { $0.key == key }! }

    /// A second made-up company with every metric missing for one reason or another.
    static let sparseMetrics: [MetricResult] = [
        reported(.revenue, 48_200_000, nil, tag: "Revenues"),
        reported(.netIncome, nil, nil, tag: "NetIncomeLoss", missing: .otherCurrency("CAD")),
        reported(.epsDiluted, 0.35, -0.12, tag: "EarningsPerShareBasic", isBasicEPS: true),
        computed(.freeCashFlow, nil, nil, missing: .inputMissing([.capitalSpending])),
        computed(.debtToEquity, nil, nil, missing: .negativeEquity),
        computed(.currentRatio, nil, nil, missing: .divisorZero(.currentLiabilities)),
    ]

    static let availabilities: [WriterAvailability] =
        [.available] + [WriterAvailability.Reason.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .other]
        .map { .unavailable($0) }

    static let sectionTexts: [SectionText?] = [
        .written("Northvale Instruments makes sensors and test equipment.", shortened: false),
        .written("Northvale offers monitoring software by subscription.", shortened: true),
        .notStated,
        .openingLines("Northvale Instruments designs sensors for factories and power grids."),
        .waitingForAppleIntelligence,
        .descriptionNotFound,
        .failed,
        nil,
    ]

    static let missingReasons: [MissingReason] = [
        .notInFiling, .otherCurrency("CAD"), .otherCurrency("EUR/shares"), .inputMissing([.capitalSpending]),
        .inputMissing([.operatingCashFlow, .capitalSpending]), .inputMissing([]), .divisorZero(.revenue),
        .divisorZero(.interestExpense), .negativeEquity,
    ]

    static let buildErrors: [BuildError] = [
        .noAnnualReport, .foreignFiler("20-F"), .foreignFiler("40-F"), .unsupportedFiler, .numbersNotReady,
        .network(.offline), .network(.notFound), .network(.blocked), .network(.http(500)), .network(.badData),
    ]
}
