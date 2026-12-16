//
//  Filer.swift
//  Snapshot
//
//  Contracts (spec product-2-snapshot-v1, Step 2): a company in the SEC's list and its filings.
//

import Foundation

/// One company in the SEC's company list: one row per CIK, with every ticker of that CIK in file order.
nonisolated struct CompanyListing: Codable, Hashable, Sendable, Identifiable {
    let cik: Int
    let name: String
    /// In file order; the first is the one shown.
    let tickers: [String]
    /// The exchange of the first ticker, nil when the list gives none.
    let exchange: String?

    var id: Int { cik }
    var primaryTicker: String? { tickers.first }
}

/// One annual report (Form 10-K family) as the submissions file lists it. Dates are UTC midnight (`SECDate`).
nonisolated struct AnnualFiling: Codable, Hashable, Sendable {
    /// "10-K", "10-K/A", "10-KT" or "10-KT/A".
    let form: String
    /// With dashes, as the SEC writes it (0000000000-26-000001).
    let accession: String
    let filingDate: Date
    let reportDate: Date
    let primaryDocument: String
    let isXBRL: Bool
}

/// What the submissions file says about a filer.
nonisolated struct FilerProfile: Codable, Hashable, Sendable {
    let cik: Int
    let name: String
    let tickers: [String]
    let exchanges: [String]
    /// `sicDescription`; an empty string becomes nil.
    let industry: String?
    /// The first "10-K" in `recent`; otherwise the first 10-K/A, 10-KT or 10-KT/A.
    let latestAnnual: AnnualFiling?
    /// "20-F" or "40-F" when one comes before any 10-K family form, nil otherwise.
    let foreignAnnualForm: String?
    /// No 10-K family form, and `recent` has N-CSR, N-CSRS, N-CEN or NPORT-P.
    let isFund: Bool
}

/// One XBRL fact entry of the companyfacts file. An instant fact has no `start`.
nonisolated struct FactEntry: Codable, Hashable, Sendable {
    let start: Date?
    let end: Date
    let value: Double
    let accession: String
    /// The fiscal year of the filing that holds the entry, not of the value (never used as a label).
    let fiscalYear: Int?
    let fiscalPeriod: String?
    let form: String
    let filed: Date
}

/// The `us-gaap` facts of a filer: tag -> unit -> entries. Other taxonomies are dropped.
nonisolated struct CompanyFacts: Sendable {
    let entityName: String
    let usGaap: [String: [String: [FactEntry]]]
}
