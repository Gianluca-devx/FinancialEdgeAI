//
//  ContractsTests.swift
//  SnapshotTests
//
//  The shared types round-trip through JSON, and the fixed metric facts match spec D4.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Contracts")
struct ContractsTests {

    static func sampleSnapshot(texts: CompanyTexts) -> CompanySnapshot {
        let filing = AnnualFiling(form: "10-K", accession: "0000000000-26-000001",
                                  filingDate: SECDate.parse("2026-02-24")!, reportDate: SECDate.parse("2025-12-31")!,
                                  primaryDocument: "nvli-20251231.htm", isXBRL: true)
        let revenue = MetricResult(
            key: .revenue, current: 4_210_000_000, previous: 3_860_000_000, missing: nil, previousMissing: nil,
            isComputed: false, isBasicEPS: false, includesRestrictedCash: false,
            source: MetricSource(tags: ["Revenues"], accession: filing.accession, form: "10-K", filed: filing.filingDate,
                                 periodStart: SECDate.parse("2025-01-01"), periodEnd: filing.reportDate),
            history: [AnnualPoint(fiscalYear: 2025, periodEnd: filing.reportDate, value: 4_210_000_000)],
            historyBroken: false)
        let ratio = MetricResult(
            key: .debtToEquity, current: nil, previous: nil, missing: .negativeEquity, previousMissing: nil,
            isComputed: true, isBasicEPS: false, includesRestrictedCash: false, source: nil, history: [],
            historyBroken: false)
        return CompanySnapshot(
            schemaVersion: CompanySnapshot.currentSchemaVersion, cik: 9900011, name: "Northvale Instruments, Inc.",
            tickers: ["NVLI"], exchange: "Nasdaq", industry: "Instruments for measuring",
            fiscalYear: 2025, filing: filing, metrics: [revenue, ratio],
            businessText: BusinessText(text: "Northvale Instruments makes sensors.", words: 5, truncated: false,
                                       foundBy: .heading),
            texts: texts, savedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    static let allTexts: [CompanyTexts] = [
        .pending,
        CompanyTexts(overview: .written("Northvale makes sensors.", shortened: true), business: .notStated),
        CompanyTexts(overview: .openingLines("Northvale makes sensors."), business: .waitingForAppleIntelligence),
        CompanyTexts(overview: .descriptionNotFound, business: .failed),
    ]

    @Test("A snapshot round-trips through JSON", arguments: allTexts)
    func roundTrip(texts: CompanyTexts) throws {
        let snapshot = Self.sampleSnapshot(texts: texts)
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(CompanySnapshot.self, from: data) == snapshot)
    }

    @Test("Every missing reason round-trips through JSON")
    func missingReasons() throws {
        let reasons: [MissingReason] = [.notInFiling, .otherCurrency("CAD"), .inputMissing([.capitalSpending]),
                                        .divisorZero(.interestExpense), .negativeEquity]
        let data = try JSONEncoder().encode(reasons)
        #expect(try JSONDecoder().decode([MissingReason].self, from: data) == reasons)
    }

    @Test("Metric facts follow spec D4")
    func metricFacts() {
        #expect(MetricKey.reported.count == 12)
        #expect(MetricKey.computed.count == 6)
        #expect(Set(MetricKey.reported + MetricKey.computed) == Set(MetricKey.allCases))
        for key in MetricKey.computed { #expect(key.inputs.count == 2 && key.isComputed) }
        for key in MetricKey.reported { #expect(key.inputs.isEmpty && !key.isComputed) }
        #expect(MetricKey.keyCards.count == 6)
        #expect(MetricKey.moreNumbers.count == 5)
        #expect(Set(MetricKey.keyCards).isDisjoint(with: MetricKey.moreNumbers))
    }

    @Test("SEC dates are calendar days in UTC")
    func secDates() throws {
        let date = try #require(SECDate.parse("2026-02-24"))
        #expect(SECDate.format(date) == "Feb 24, 2026")
        #expect(SECDate.year(of: try #require(SECDate.parse("2023-01-01"))) == 2023)
        #expect(SECDate.parse("2026-02-31") == nil)
        #expect(SECDate.parse("2026-2-4") == nil)
        #expect(SECEndpoints.paddedCIK(9900011) == "0009900011")
    }
}
