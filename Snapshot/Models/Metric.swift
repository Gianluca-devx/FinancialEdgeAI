//
//  Metric.swift
//  Snapshot
//
//  Contracts (spec product-2-snapshot-v1, Step 2): the metrics and their results.
//

import Foundation

/// The 12 reported and 6 computed metrics of spec D4, in the order of the spec's tables.
nonisolated enum MetricKey: String, Codable, CaseIterable, Sendable {
    case revenue, operatingIncome, netIncome, epsDiluted, operatingCashFlow, capitalSpending, interestExpense,
         cash, currentAssets, currentLiabilities, shareholdersEquity, totalDebt,
         freeCashFlow, operatingMargin, netMargin, debtToEquity, currentRatio, interestCoverage
}

/// How a value is written: an amount in dollars, dollars per share, a ratio (1.12) or a percent (18.2%).
nonisolated enum ValueKind: Sendable { case amount, perShare, ratio, percent }

/// Which change is "better" (spec D4). Neutral metrics get no word and no tone.
nonisolated enum MetricDirection: Sendable { case higherIsBetter, lowerIsBetter, neutral }

/// The groups of "All numbers".
nonisolated enum MetricGroup: CaseIterable, Sendable { case income, cashFlow, balanceSheet, ratios }

/// Why a value is missing. The screen turns each case into plain words (`Copy`).
nonisolated enum MissingReason: Codable, Hashable, Sendable {
    /// No tag of the chain has a value for the period.
    case notInFiling
    /// Only a non-USD currency unit passed the reading rules (D3 rule 3).
    case otherCurrency(String)
    /// A computed value lacks these inputs.
    case inputMissing([MetricKey])
    /// A computed value's divisor is zero.
    case divisorZero(MetricKey)
    /// Debt to equity with equity below zero (equity of exactly zero gives `divisorZero`).
    case negativeEquity
}

/// One fiscal year of a metric's history. The value is always finite.
nonisolated struct AnnualPoint: Codable, Hashable, Sendable {
    /// The current label minus the number of annual steps (D3 rule 8), never an entry's own `fy`.
    let fiscalYear: Int
    let periodEnd: Date
    let value: Double
}

/// Where a reported value comes from. Several tags for the composite total debt.
nonisolated struct MetricSource: Codable, Hashable, Sendable {
    let tags: [String]
    let accession: String
    let form: String
    let filed: Date
    let periodStart: Date?
    let periodEnd: Date
}

/// One metric for the current fiscal year, with its prior year and its history.
nonisolated struct MetricResult: Codable, Hashable, Sendable, Identifiable {
    let key: MetricKey
    let current: Double?
    let previous: Double?
    /// Why `current` is nil.
    let missing: MissingReason?
    /// Why `previous` is nil while `current` is not.
    let previousMissing: MissingReason?
    let isComputed: Bool
    /// EPS came from `EarningsPerShareBasic` (shown as "basic").
    let isBasicEPS: Bool
    /// Cash came from the total that includes restricted cash.
    let includesRestrictedCash: Bool
    /// Nil for computed values.
    let source: MetricSource?
    /// The kept points (D3 rule 7), oldest first, the current period last, at most 5.
    let history: [AnnualPoint]
    /// The history link rule stopped the history before 5 years.
    let historyBroken: Bool

    var id: MetricKey { key }
}

/// What `MetricEngine` returns: the current fiscal-year label and every metric, reported and computed.
nonisolated struct MetricReport: Sendable {
    let fiscalYear: Int
    let metrics: [MetricResult]
}
