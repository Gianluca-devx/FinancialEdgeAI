//
//  MetricCatalog.swift
//  Snapshot
//
//  The tag chains of spec D4, in order, the composite total debt, the EPS kinds and the annual forms of D3 rule 1.
//

import Foundation

nonisolated enum MetricCatalog {

    /// D3 rule 1: the only forms whose facts count.
    static let annualForms: Set<String> = ["10-K", "10-K/A", "10-KT", "10-KT/A"]

    /// D3 rule 2: the length of an annual duration, in days from `start` to `end` (52 and 53-week years).
    static let annualDays: ClosedRange<Int> = 350...380

    /// The unit of a US dollar amount and of EPS (D3 rule 3).
    static let dollarUnit = "USD"
    static let perShareUnit = "USD/shares"

    /// The cash tag that includes restricted cash (the detail then says "Includes restricted cash").
    static let restrictedCashTag = "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents"

    /// The EPS kinds of D3 rule 5: periods 1 to 4 use only tags of the current value's kind.
    nonisolated enum EPSKind: Sendable {
        case diluted, basic
    }

    static let dilutedEPSTags = ["EarningsPerShareDiluted", "EarningsPerShareBasicAndDiluted"]
    static let basicEPSTag = "EarningsPerShareBasic"

    /// The kind of an EPS tag; nil for any other tag.
    static func epsKind(of tag: String) -> EPSKind? {
        if dilutedEPSTags.contains(tag) { return .diluted }
        if tag == basicEPSTag { return .basic }
        return nil
    }

    /// The tag chain of a reported metric, tried in order (spec D4); for interest expense the largest magnitude among
    /// the chain's tags wins instead (Amendment 1, `FactReader.choose`). Empty for total debt, which is a composite
    /// (`TotalDebt`), and for the computed metrics.
    static func chain(for key: MetricKey) -> [String] {
        switch key {
        case .revenue:
            ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax",
             "RevenueFromContractWithCustomerIncludingAssessedTax", "SalesRevenueNet", "SalesRevenueGoodsNet",
             "SalesRevenueServicesNet", "RevenuesNetOfInterestExpense"]
        case .operatingIncome:
            ["OperatingIncomeLoss"]
        case .netIncome:
            ["NetIncomeLoss", "NetIncomeLossAvailableToCommonStockholdersBasic", "ProfitLoss"]
        case .epsDiluted:
            dilutedEPSTags + [basicEPSTag]
        case .operatingCashFlow:
            ["NetCashProvidedByUsedInOperatingActivities",
             "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations"]
        case .capitalSpending:
            ["PaymentsToAcquirePropertyPlantAndEquipment", "PaymentsToAcquireProductiveAssets",
             "PaymentsForCapitalImprovements", "PaymentsToAcquireOtherPropertyPlantAndEquipment",
             "PaymentsToAcquireOilAndGasPropertyAndEquipment"]
        case .interestExpense:
            ["InterestExpense", "InterestExpenseNonoperating", "InterestExpenseDebt", "InterestAndDebtExpense",
             "InterestExpenseOperating"]
        case .cash:
            // Amendment 1: a bank's cash total, before the total with restricted cash.
            ["CashAndCashEquivalentsAtCarryingValue", "Cash", "CashCashEquivalentsAndFederalFundsSold",
             restrictedCashTag]
        case .currentAssets:
            ["AssetsCurrent"]
        case .currentLiabilities:
            ["LiabilitiesCurrent"]
        case .shareholdersEquity:
            ["StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"]
        case .totalDebt, .freeCashFlow, .operatingMargin, .netMargin, .debtToEquity, .currentRatio, .interestCoverage:
            []
        }
    }

    /// The composite total debt of spec D4, as Amendments 1 and 2 build it.
    nonisolated enum TotalDebt {
        static let combined = "DebtLongtermAndShorttermCombinedAmount"
        static let combinedWithLeases = "DebtAndCapitalLeaseObligations"
        static let longTermDebt = "LongTermDebt"
        static let noncurrent = "LongTermDebtNoncurrent"
        static let currentPortion = "LongTermDebtCurrent"
        static let withLeasesIncludingCurrent = "LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities"
        static let withLeases = "LongTermDebtAndCapitalLeaseObligations"
        static let withLeasesCurrent = "LongTermDebtAndCapitalLeaseObligationsCurrent"
        static let homeLoanBankAdvances = "FederalHomeLoanBankAdvancesLongTerm"
        static let shortTermBorrowings = "ShortTermBorrowings"
        static let commercialPaper = "CommercialPaper"

        /// Step 1, the combined total, tried in order. Nothing is added to it, and a zero counts.
        static let combinedBranches: [[String]] = [[combined], [combinedWithLeases]]

        /// Step 2, the long-term part's alternatives, tried in order. A branch of two tags is the first plus the second
        /// when present; the first is its anchor (accession, dates, and the tag that must have a value). An alternative
        /// whose value is zero moves on to the next; the long-term part is zero only when every alternative that has a
        /// value is zero. `NotesPayable` is left out on purpose (Amendment 2): it can be one part of the debt, with the rest
        /// under a tag that company facts do not carry.
        static let longTermBranches: [[String]] = [[longTermDebt], [noncurrent, currentPortion],
                                                   [withLeasesIncludingCurrent], [withLeases, withLeasesCurrent],
                                                   [homeLoanBankAdvances]]

        /// Every branch, in the order of D4: the combined totals, then the long-term alternatives.
        static let branches: [[String]] = combinedBranches + longTermBranches

        /// Whether the branch at `index` of `branches` is a combined total (step 1).
        static func isCombined(branch index: Int) -> Bool { index < combinedBranches.count }

        /// Every tag the composite reads.
        static let tags: [String] = branches.flatMap { $0 } + [shortTermBorrowings, commercialPaper]

        /// The rule in words.
        static let description = """
            DebtLongtermAndShorttermCombinedAmount, else DebtAndCapitalLeaseObligations, when present. Otherwise the \
            long-term part: the first of LongTermDebt; LongTermDebtNoncurrent plus LongTermDebtCurrent when present; \
            LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities; LongTermDebtAndCapitalLeaseObligations \
            plus LongTermDebtAndCapitalLeaseObligationsCurrent when present; \
            FederalHomeLoanBankAdvancesLongTerm, that is not zero (zero only when all that have a value are zero); \
            plus ShortTermBorrowings when present, plus CommercialPaper only when ShortTermBorrowings has no value for \
            the period or is smaller. Missing when no long-term tag has a value.
            """
    }
}
