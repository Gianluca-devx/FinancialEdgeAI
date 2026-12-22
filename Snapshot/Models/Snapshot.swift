//
//  Snapshot.swift
//  Snapshot
//
//  Contracts (spec product-2-snapshot-v1, Step 2): the two texts and the saved company.
//

import Foundation

/// The body of Item 1 as sent to the writer: cut at a sentence end to at most 1,500 words.
nonisolated struct BusinessText: Codable, Hashable, Sendable {
    nonisolated enum FoundBy: String, Codable, Sendable { case heading, fallback }

    let text: String
    let words: Int
    /// The section was longer than 1,500 words and was cut.
    let truncated: Bool
    let foundBy: FoundBy
}

/// What a text card holds once its text is done (spec D5).
nonisolated enum SectionText: Codable, Hashable, Sendable {
    /// Written by Apple's on-device model; `shortened` when `SectionLength` cut it.
    case written(String, shortened: Bool)
    /// The model answered "Not stated in the text."
    case notStated
    /// No Apple Intelligence at save time: the report's own opening sentences ("In short" only).
    case openingLines(String)
    /// No Apple Intelligence at save time, and nothing usable to show instead.
    case waitingForAppleIntelligence
    /// Item 1 was not found in the filing.
    case descriptionNotFound
    /// The model threw. The error is logged, never shown.
    case failed
}

/// The two texts of a company. Nil means not written yet.
nonisolated struct CompanyTexts: Codable, Hashable, Sendable {
    var overview: SectionText?
    var business: SectionText?

    static let pending = CompanyTexts(overview: nil, business: nil)

    /// Both texts are set.
    var isComplete: Bool { overview != nil && business != nil }
}

/// A saved company: one JSON file per CIK (spec D6).
nonisolated struct CompanySnapshot: Codable, Hashable, Sendable, Identifiable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let cik: Int
    let name: String
    let tickers: [String]
    let exchange: String?
    let industry: String?
    /// The current fiscal-year label (D3 rule 8).
    let fiscalYear: Int
    /// The latest 10-K, named by the header and the footer.
    let filing: AnnualFiling
    var metrics: [MetricResult]
    /// Nil until the document is read, or when Item 1 is not found.
    var businessText: BusinessText?
    var texts: CompanyTexts
    var savedAt: Date

    var id: Int { cik }

    func metric(_ key: MetricKey) -> MetricResult? { metrics.first { $0.key == key } }
}

/// The stages of opening a company, in order.
nonisolated enum LoadStage: Equatable, Sendable {
    case findingReport, readingNumbers, readingDescription, writingSummary, done
}
