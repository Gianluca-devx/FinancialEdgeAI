//
//  DataCompanyFactsParserTests.swift
//  SnapshotTests
//
//  CompanyFactsParser (spec Logic, Tests > Parsers): integer and decimal values, malformed entries skipped, no
//  us-gaap, EPS units, other taxonomies dropped, and a real-sized file parsed quickly. Made-up facts.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Data: CompanyFactsParser")
struct DataCompanyFactsParserTests {

    static func facts() throws -> CompanyFacts {
        try CompanyFactsParser.parse(RepoFiles.fixture("Data-companyfacts.json"))
    }

    static func date(_ string: String) -> Date { SECDate.parse(string)! }

    @Test("Integer and decimal values are read exactly, negative ones included")
    func values() throws {
        let usGaap = try Self.facts().usGaap
        #expect(usGaap["Revenues"]?["USD"]?.map(\.value) == [3_510_000_000, 3_860_000_000, 1_080_000_000, 3_860_000_000,
                                                            4_210_000_000])
        #expect(usGaap["EarningsPerShareDiluted"]?["USD/shares"]?.map(\.value) == [2.0, 2.47, -0.08])
        #expect(usGaap["InterestExpense"]?["USD"]?.first?.value == -12_500_000.5)
    }

    @Test("Each entry's fields are read, dates in UTC; entries keep their file order")
    func fields() throws {
        let revenue = try #require(try Self.facts().usGaap["Revenues"]?["USD"])
        #expect(revenue.count == 5)
        let current = revenue[4]
        #expect(current == FactEntry(start: Self.date("2025-01-01"), end: Self.date("2025-12-31"), value: 4_210_000_000,
                                     accession: "0009900101-26-000004", fiscalYear: 2025, fiscalPeriod: "FY",
                                     form: "10-K", filed: Self.date("2026-02-24")))
        let quarter = revenue[2]
        #expect(quarter.form == "10-Q" && quarter.fiscalPeriod == "Q3")
        #expect(revenue.map(\.accession) == ["0009900101-25-000004", "0009900101-25-000004", "0009900101-25-000031",
                                             "0009900101-26-000004", "0009900101-26-000004"])
        #expect(SECDate.format(current.end) == "Dec 31, 2025")
    }

    @Test("An instant fact has no start")
    func instant() throws {
        let assets = try #require(try Self.facts().usGaap["AssetsCurrent"]?["USD"]?.first)
        #expect(assets.start == nil)
        #expect(assets.end == Self.date("2025-12-31"))
        #expect(assets.value == 1_520_000_000)
    }

    @Test("EPS keeps its USD/shares unit, apart from USD")
    func epsUnits() throws {
        let eps = try #require(try Self.facts().usGaap["EarningsPerShareDiluted"])
        #expect(Array(eps.keys) == ["USD/shares"])
        #expect(eps["USD"] == nil)
    }

    @Test("Malformed entries are skipped, not fatal; a wrong-typed fy or fp becomes nil")
    func malformedEntries() throws {
        let operating = try #require(try Self.facts().usGaap["OperatingIncomeLoss"]?["USD"])
        // Of 10 entries: a string val, no end, a bad end, a bad start, no accn, a null val and a bare number are skipped.
        #expect(operating.map(\.value) == [512_000_000, 470_000_000, 431_000_000])
        #expect(operating[0].fiscalYear == 2025 && operating[0].fiscalPeriod == "FY")
        #expect(operating[1].fiscalYear == nil && operating[1].fiscalPeriod == nil)
        #expect(operating[2].fiscalYear == nil && operating[2].fiscalPeriod == nil)
        #expect(operating[2].start == Self.date("2023-01-01"))
    }

    @Test("A unit, a tag or a units map of the wrong shape is skipped; the rest of the tag stays")
    func malformedShapes() throws {
        let usGaap = try Self.facts().usGaap
        let cash = try #require(usGaap["CashAndCashEquivalentsAtCarryingValue"])
        #expect(cash["USD"] == nil)
        #expect(cash["CAD"]?.map(\.value) == [640_000_000])
        #expect(usGaap["Liabilities"] == nil)
        #expect(usGaap["StockholdersEquity"] == nil)
        #expect(usGaap["LongTermDebt"] == nil)
        #expect(Set(usGaap.keys) == ["Revenues", "EarningsPerShareDiluted", "InterestExpense", "AssetsCurrent",
                                     "OperatingIncomeLoss", "CashAndCashEquivalentsAtCarryingValue"])
    }

    @Test("Only us-gaap is kept: dei and ifrs-full are dropped; the entity name is read")
    func onlyUSGAAP() throws {
        let facts = try Self.facts()
        #expect(facts.entityName == "Northvale Instruments, Inc.")
        #expect(facts.usGaap["EntityCommonStockSharesOutstanding"] == nil)
        #expect(facts.usGaap["Revenue"] == nil)
    }

    @Test("No us-gaap gives an empty map, not an error", arguments: [
        #"{"entityName":"Ostrava Mining Trust","facts":{}}"#,
        #"{"cik":9900107,"entityName":"Ostrava Mining Trust","facts":{"us-gaap":{}}}"#,
        #"{"cik":9900107,"entityName":"Ostrava Mining Trust","facts":{"us-gaap":[]}}"#,
    ])
    func noUSGAAP(text: String) throws {
        let facts = try CompanyFactsParser.parse(Data(text.utf8))
        #expect(facts.usGaap.isEmpty)
        #expect(facts.entityName == "Ostrava Mining Trust")
    }

    @Test("A fund's file with other taxonomies only gives an empty map")
    func fundFile() throws {
        let facts = try CompanyFactsParser.parse(RepoFiles.fixture("Data-companyfacts-nousgaap.json"))
        #expect(facts.usGaap.isEmpty)
        #expect(facts.entityName == "Ostrava Mining Trust")
    }

    @Test("A file that is not a companyfacts object is bad data", arguments: [
        "<html>Not found</html>", "[]", "{}", #"{"cik":9900101,"entityName":"Northvale Instruments, Inc."}"#,
        #"{"entityName":"Northvale Instruments, Inc.","facts":3}"#, "",
    ])
    func notCompanyFacts(text: String) {
        #expect(throws: SECError.badData) { try CompanyFactsParser.parse(Data(text.utf8)) }
    }

    /// About 7 MB in the companyfacts shape: 500 tags, each with 100 annual entries in USD.
    static func largeFile() -> Data {
        var text = #"{"cik":9900101,"entityName":"Northvale Instruments, Inc.","facts":{"dei":{},"us-gaap":{"#
        for tag in 0..<500 {
            if tag > 0 { text += "," }
            text += #""MadeUpConcept\#(tag)":{"label":"Made-up concept \#(tag)","description":"A made-up concept.","units":{"USD":["#
            for entry in 0..<100 {
                if entry > 0 { text += "," }
                let year = 1950 + entry % 75
                let filedYear = year + 1 + entry / 75
                text += #"{"start":"\#(year)-01-01","end":"\#(year)-12-31","val":\#(tag * 1000 + entry)\#(entry % 2 == 0 ? "" : ".5"),"accn":"0009900101-\#(String(format: "%02d", filedYear % 100))-\#(String(format: "%06d", entry))","fy":\#(filedYear),"fp":"FY","form":"10-K","filed":"\#(filedYear)-02-2\#(entry % 9)","frame":"CY\#(year)"}"#
            }
            text += "]}}"
        }
        text += "}}}"
        return Data(text.utf8)
    }

    @Test("A real-sized file (about 7 MB) is parsed in well under the time a user waits")
    func largeFileIsQuick() throws {
        let data = Self.largeFile()
        #expect(data.count > 6_000_000)
        let clock = ContinuousClock()
        var facts: CompanyFacts?
        let elapsed = try clock.measure { facts = try CompanyFactsParser.parse(data) }
        let parsed = try #require(facts)
        #expect(parsed.usGaap.count == 500)
        #expect(parsed.usGaap.values.allSatisfy { $0["USD"]?.count == 100 })
        #expect(parsed.usGaap.values.allSatisfy { $0.values.allSatisfy { $0.allSatisfy { $0.value.isFinite } } })
        #expect(elapsed < .seconds(3), "Parsing took \(elapsed)")
    }
}
