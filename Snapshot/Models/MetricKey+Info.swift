//
//  MetricKey+Info.swift
//  Snapshot
//
//  The fixed facts about each metric from spec D4: label, kind, direction, group, inputs and placement.
//  The tag chains live in Metrics/MetricCatalog.swift.
//

import Foundation

nonisolated extension MetricKey {

    /// The 12 metrics read from the filing.
    static let reported: [MetricKey] = [
        .revenue, .operatingIncome, .netIncome, .epsDiluted, .operatingCashFlow, .capitalSpending, .interestExpense,
        .cash, .currentAssets, .currentLiabilities, .shareholdersEquity, .totalDebt,
    ]

    /// The 6 metrics the app computes.
    static let computed: [MetricKey] = [
        .freeCashFlow, .operatingMargin, .netMargin, .debtToEquity, .currentRatio, .interestCoverage,
    ]

    /// The six key cards, in screen order.
    static let keyCards: [MetricKey] = [.revenue, .netIncome, .epsDiluted, .freeCashFlow, .debtToEquity, .currentRatio]

    /// The rows of "More numbers", in screen order.
    static let moreNumbers: [MetricKey] = [.operatingMargin, .operatingCashFlow, .capitalSpending, .cash, .interestCoverage]

    var label: String {
        switch self {
        case .revenue: "Revenue"
        case .operatingIncome: "Operating income"
        case .netIncome: "Net income"
        case .epsDiluted: "EPS (per share)"
        case .operatingCashFlow: "Operating cash flow"
        case .capitalSpending: "Capital spending"
        case .interestExpense: "Interest expense"
        case .cash: "Cash"
        case .currentAssets: "Current assets"
        case .currentLiabilities: "Current liabilities"
        case .shareholdersEquity: "Shareholders' equity"
        case .totalDebt: "Total debt"
        case .freeCashFlow: "Free cash flow"
        case .operatingMargin: "Operating margin"
        case .netMargin: "Net margin"
        case .debtToEquity: "Debt to equity"
        case .currentRatio: "Current ratio"
        case .interestCoverage: "Interest coverage"
        }
    }

    var valueKind: ValueKind {
        switch self {
        case .epsDiluted: .perShare
        case .operatingMargin, .netMargin: .percent
        case .debtToEquity, .currentRatio, .interestCoverage: .ratio
        default: .amount
        }
    }

    var direction: MetricDirection {
        switch self {
        case .revenue, .operatingIncome, .netIncome, .epsDiluted, .operatingCashFlow, .freeCashFlow,
             .operatingMargin, .netMargin, .currentRatio, .interestCoverage, .shareholdersEquity:
            .higherIsBetter
        case .debtToEquity, .totalDebt:
            .lowerIsBetter
        case .cash, .capitalSpending, .interestExpense, .currentAssets, .currentLiabilities:
            .neutral
        }
    }

    var group: MetricGroup {
        switch self {
        case .revenue, .operatingIncome, .netIncome, .epsDiluted, .interestExpense: .income
        case .operatingCashFlow, .capitalSpending, .freeCashFlow: .cashFlow
        case .cash, .currentAssets, .currentLiabilities, .shareholdersEquity, .totalDebt: .balanceSheet
        case .operatingMargin, .netMargin, .debtToEquity, .currentRatio, .interestCoverage: .ratios
        }
    }

    var isComputed: Bool { Self.computed.contains(self) }

    /// The inputs of a computed metric, in formula order (numerator or minuend first); empty for a reported one.
    var inputs: [MetricKey] {
        switch self {
        case .freeCashFlow: [.operatingCashFlow, .capitalSpending]
        case .operatingMargin: [.operatingIncome, .revenue]
        case .netMargin: [.netIncome, .revenue]
        case .debtToEquity: [.totalDebt, .shareholdersEquity]
        case .currentRatio: [.currentAssets, .currentLiabilities]
        case .interestCoverage: [.operatingIncome, .interestExpense]
        default: []
        }
    }

    /// The absolute value is shown (capital spending and interest expense are often tagged negative).
    var isMagnitude: Bool { self == .capitalSpending || self == .interestExpense }

    /// A duration metric (income and cash flow) rather than an instant one (balance sheet). Computed metrics: false.
    var isDuration: Bool {
        switch self {
        case .revenue, .operatingIncome, .netIncome, .epsDiluted, .operatingCashFlow, .capitalSpending, .interestExpense:
            true
        default:
            false
        }
    }
}
