//
//  MetricFixturesTests.swift
//  SnapshotTests
//
//  Builders for made-up companyfacts in the SEC's shape, used by the MetricEngine and MetricCalculator tests, and a
//  check that they build what the SEC's format implies. Every company, accession and number here is made up
//  (Northvale Instruments, CIK 1234567).
//

import Foundation
@testable import Snapshot
import Testing

/// "yyyy-MM-dd" to a UTC date; the tests' dates are always valid.
nonisolated func day(_ string: String) -> Date {
    guard let date = SECDate.parse(string) else { fatalError("Bad test date \(string)") }
    return date
}

/// `date` moved by whole days.
nonisolated func day(_ string: String, plus days: Int) -> Date {
    SECDate.calendar.date(byAdding: .day, value: days, to: day(string))!
}

/// A made-up filing of Northvale Instruments: its accession, its `fy`, its form and the day it was filed.
nonisolated struct TestFiling: Sendable {
    let accession: String
    let fy: Int?
    let form: String
    let filed: Date

    /// The annual report for fiscal year `fy`, filed Feb 24 of the next year unless given.
    /// `sequence` tells apart several filings of one year (an amendment, a 10-Q).
    static func tenK(_ fy: Int, form: String = "10-K", sequence: Int = 10, filed: String? = nil) -> TestFiling {
        TestFiling(accession: String(format: "0001234567-%02d-%06d", (fy + 1) % 100, sequence), fy: fy, form: form,
                   filed: day(filed ?? "\(fy + 1)-02-24"))
    }

    /// The same filing with another `fy` (nil: no `fy`).
    func withFY(_ fy: Int?) -> TestFiling {
        TestFiling(accession: accession, fy: fy, form: form, filed: filed)
    }

    /// An annual duration entry: from the day after the same date one year earlier to `end`.
    func year(_ end: String, _ value: Double) -> FactEntry { year(day(end), value) }

    func year(_ end: Date, _ value: Double) -> FactEntry {
        let start = SECDate.calendar.date(byAdding: DateComponents(year: -1, day: 1), to: end)!
        return FactEntry(start: start, end: end, value: value, accession: accession, fiscalYear: fy,
                         fiscalPeriod: "FY", form: form, filed: filed)
    }

    /// A duration entry of exactly `days` days ending on `end`.
    func duration(_ end: String, days: Int, _ value: Double) -> FactEntry {
        FactEntry(start: day(end, plus: -days), end: day(end), value: value, accession: accession, fiscalYear: fy,
                  fiscalPeriod: days < 300 ? "Q4" : "FY", form: form, filed: filed)
    }

    /// A duration entry with explicit dates (52 and 53-week years).
    func duration(from start: String, to end: String, _ value: Double) -> FactEntry {
        FactEntry(start: day(start), end: day(end), value: value, accession: accession, fiscalYear: fy,
                  fiscalPeriod: "FY", form: form, filed: filed)
    }

    /// An instant entry (no `start`).
    func instant(_ end: String, _ value: Double) -> FactEntry {
        FactEntry(start: nil, end: day(end), value: value, accession: accession, fiscalYear: fy, fiscalPeriod: "FY",
                  form: form, filed: filed)
    }

    /// The filing as the submissions file gives it, for `MetricEngine.report`.
    func annualFiling(reportDate: String) -> AnnualFiling {
        AnnualFiling(form: form, accession: accession, filingDate: filed, reportDate: day(reportDate),
                     primaryDocument: "nvli-\(reportDate.replacingOccurrences(of: "-", with: "")).htm", isXBRL: true)
    }
}

/// Builds `CompanyFacts` tag by tag; entries keep the order they are added in (the file order).
nonisolated struct FactsBuilder: Sendable {
    var usGaap: [String: [String: [FactEntry]]] = [:]

    mutating func add(_ tag: String, unit: String = "USD", _ entries: FactEntry...) {
        usGaap[tag, default: [:]][unit, default: []].append(contentsOf: entries)
    }

    /// A clean history with fiscal years ending Dec 31: the 10-K of each year in `values` reports that year and the
    /// `span − 1` years before it that are in `values`, with the same numbers.
    mutating func history(_ tag: String, _ values: [Int: Double], span: Int = 2, instant: Bool = false,
                          unit: String = "USD") {
        for fy in values.keys.sorted() {
            let filing = TestFiling.tenK(fy)
            for year in (fy - span + 1)...fy {
                guard let value = values[year] else { continue }
                let end = "\(year)-12-31"
                add(tag, unit: unit, instant ? filing.instant(end, value) : filing.year(end, value))
            }
        }
    }

    var facts: CompanyFacts { CompanyFacts(entityName: "Northvale Instruments, Inc.", usGaap: usGaap) }
}

/// The made-up filer's usual setting: fiscal years ending Dec 31, the latest 10-K for 2025.
nonisolated enum Northvale {
    static let latest = TestFiling.tenK(2025)
    static let reportDate = "2025-12-31"

    static func report(_ builder: FactsBuilder, filing: TestFiling = latest,
                       reportDate: String = reportDate) -> MetricReport {
        MetricEngine.report(facts: builder.facts, filing: filing.annualFiling(reportDate: reportDate))
    }

    static func metric(_ key: MetricKey, _ builder: FactsBuilder, filing: TestFiling = latest,
                       reportDate: String = reportDate) -> MetricResult {
        let report = report(builder, filing: filing, reportDate: reportDate)
        guard let result = report.metrics.first(where: { $0.key == key }) else { fatalError("No \(key)") }
        return result
    }

    /// Fiscal year -> value of a result's history.
    static func years(_ result: MetricResult) -> [Int: Double] {
        Dictionary(result.history.map { ($0.fiscalYear, $0.value) }, uniquingKeysWith: { first, _ in first })
    }
}

@Suite("Metric fixtures")
struct MetricFixturesTests {

    @Test("An annual entry runs from the day after the year-earlier date, 364 or 365 days")
    func annualEntries() throws {
        let entry = TestFiling.tenK(2025).year("2025-12-31", 1)
        #expect(entry.start == day("2025-01-01"))
        #expect(SECDate.days(from: try #require(entry.start), to: entry.end) == 364)
        let leap = TestFiling.tenK(2024).year("2024-12-31", 1)
        #expect(SECDate.days(from: try #require(leap.start), to: leap.end) == 365)
    }

    @Test("Accessions have the SEC's shape and differ by year and sequence")
    func accessions() {
        #expect(TestFiling.tenK(2025).accession == "0001234567-26-000010")
        #expect(TestFiling.tenK(2025, sequence: 20).accession == "0001234567-26-000020")
        #expect(TestFiling.tenK(2024).accession != TestFiling.tenK(2025).accession)
        #expect(TestFiling.tenK(2025).filed == day("2026-02-24"))
    }

    @Test("A history gives each 10-K its year and the years before it, in file order")
    func history() throws {
        var builder = FactsBuilder()
        builder.history("Revenues", [2023: 3, 2024: 4, 2025: 5], span: 2)
        let entries = try #require(builder.facts.usGaap["Revenues"]?["USD"])
        #expect(entries.map(\.value) == [3, 3, 4, 4, 5])
        #expect(entries.map(\.fiscalYear) == [2023, 2024, 2024, 2025, 2025])
    }
}
