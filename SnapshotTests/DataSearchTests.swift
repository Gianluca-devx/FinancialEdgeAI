//
//  DataSearchTests.swift
//  SnapshotTests
//
//  CompanySearch (spec Logic, Tests > Search): the ranking order, folding, the limit, and one row per company.
//  The companies are made up.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Data: CompanySearch")
struct DataSearchTests {

    static func listing(_ cik: Int, _ name: String, _ tickers: [String], _ exchange: String? = "Nasdaq") -> CompanyListing {
        CompanyListing(cik: cik, name: name, tickers: tickers, exchange: exchange)
    }

    /// Each row matches "quil" in a different way.
    static let ranked: [CompanyListing] = [
        listing(9900201, "Tranquil Harbor Resorts", ["THRS"]),        // name contains
        listing(9900202, "Upper Quilby Bancorp", ["UQBK"]),           // name word prefix
        listing(9900203, "Quilmont Foods", ["QLMF"]),                 // name prefix
        listing(9900204, "Quillon Health Inc", ["QLHC", "QLHCW"]),    // name prefix, ties broken by name
        listing(9900205, "Brightmoor Foods Co", ["QUILX"]),           // ticker prefix
        listing(9900206, "Dorwen Partners", ["QUIL"]),                // exact ticker
        listing(9900207, "Northvale Instruments, Inc.", ["NVLI"]),    // no match
    ]

    static func names(_ listings: [CompanyListing]) -> [String] { listings.map(\.name) }

    @Test("Rows rank by exact ticker, ticker prefix, name prefix, name word prefix, then name contains")
    func rankingOrder() {
        let index = CompanySearch.index(Self.ranked)
        let results = CompanySearch.results(for: "quil", in: index, limit: 50)
        #expect(Self.names(results) == [
            "Dorwen Partners", "Brightmoor Foods Co", "Quillon Health Inc", "Quilmont Foods", "Upper Quilby Bancorp",
            "Tranquil Harbor Resorts",
        ])
    }

    @Test("Each rank is the best match of the row")
    func ranks() throws {
        let index = CompanySearch.index(Self.ranked)
        func rank(_ cik: Int) throws -> CompanySearch.Rank? {
            let entry = try #require(index.entries.first { $0.listing.cik == cik })
            return CompanySearch.rank(of: entry, words: "quil", letters: "quil")
        }
        #expect(try rank(9900206) == .exactTicker)
        #expect(try rank(9900205) == .tickerPrefix)
        #expect(try rank(9900204) == .namePrefix)
        #expect(try rank(9900202) == .nameWordPrefix)
        #expect(try rank(9900201) == .nameContains)
        #expect(try rank(9900207) == nil)
    }

    @Test("Ties are broken by name, whatever the input order")
    func tiesByName() {
        let listings = [
            Self.listing(9900301, "Northwick Biolabs Corp", ["NWBL"]),
            Self.listing(9900302, "Northvale Instruments, Inc.", ["NVLI"]),
            Self.listing(9900303, "North Fenwick Mills", ["NFWM"]),
        ]
        let results = CompanySearch.results(for: "north", in: CompanySearch.index(listings))
        #expect(Self.names(results) == ["North Fenwick Mills", "Northvale Instruments, Inc.", "Northwick Biolabs Corp"])
    }

    @Test("Case, diacritics and punctuation are folded, in the query and in the names")
    func folding() {
        let listings = [
            Self.listing(9900401, "Élan Rivière Holdings", ["ERVC"], "OTC"),
            Self.listing(9900402, "Calder & Finch Holdings", ["CAFH"], nil),
            Self.listing(9900403, "Kestrel-Lane Systems, Inc.", ["KSTL.B"]),
        ]
        let index = CompanySearch.index(listings)
        func first(_ query: String) -> String? { CompanySearch.results(for: query, in: index).first?.name }

        #expect(first("elan riviere") == "Élan Rivière Holdings")
        #expect(first("ÉLAN") == "Élan Rivière Holdings")
        #expect(first("RIVIÈRE") == "Élan Rivière Holdings")
        #expect(first("calder & finch") == "Calder & Finch Holdings")
        #expect(first("calder finch") == "Calder & Finch Holdings")
        #expect(first("  CALDER,   FINCH ") == "Calder & Finch Holdings")
        #expect(first("kestrellane") == "Kestrel-Lane Systems, Inc.")
        #expect(first("kstl-b") == "Kestrel-Lane Systems, Inc.")
        #expect(first("kstlb") == "Kestrel-Lane Systems, Inc.")
        #expect(first("ervc") == "Élan Rivière Holdings")

        #expect(CompanySearch.normalize("Élan Rivière, Inc.") == "elan riviere inc")
        #expect(CompanySearch.normalize("  Calder &  Finch\u{00A0}Holdings ") == "calder finch holdings")
        #expect(CompanySearch.normalize("KSTL.B") == "kstlb")
    }

    @Test("An empty or punctuation-only query gives no rows", arguments: ["", "   ", "&.,-", "\u{00A0}"])
    func emptyQuery(query: String) {
        #expect(CompanySearch.results(for: query, in: CompanySearch.index(Self.ranked)).isEmpty)
    }

    @Test("At most the limit, and never more than 50")
    func limit() {
        let many = (1...80).map { Self.listing(9900500 + $0, "Halvard Systems \($0)", ["HV\($0)"]) }
        let index = CompanySearch.index(many)
        #expect(CompanySearch.results(for: "halvard", in: index, limit: 5).count == 5)
        #expect(CompanySearch.results(for: "halvard", in: index, limit: 50).count == 50)
        #expect(CompanySearch.results(for: "halvard", in: index, limit: 200).count == 50)
        #expect(CompanySearch.results(for: "halvard", in: index).count == 50)
        #expect(CompanySearch.results(for: "halvard", in: index, limit: 0).isEmpty)
        #expect(CompanySearch.results(for: "halvard", in: index, limit: -3).isEmpty)
    }

    @Test("A company with several tickers is found by its second ticker, as one row")
    func secondTicker() {
        let index = CompanySearch.index(Self.ranked + [Self.listing(9900601, "Quillon Care Trust", ["QCTR"])])
        let bySecond = CompanySearch.results(for: "QLHCW", in: index)
        #expect(bySecond.map(\.cik) == [9900204])
        #expect(bySecond.first?.tickers == ["QLHC", "QLHCW"])

        // Both tickers match "qlhc", the company still appears once.
        let byPrefix = CompanySearch.results(for: "qlhc", in: index)
        #expect(byPrefix.map(\.cik) == [9900204])
    }

    @Test("A list of the real size (about 10,400 rows) is indexed and searched quickly, at most 50 rows")
    func realSize() throws {
        let words = ["Halvard", "Quillon", "Northvale", "Brightmoor", "Calder", "Dorwen", "Kestrel", "Ostrava"]
        let listings = (0..<10_400).map { row in
            Self.listing(9_000_000 + row, "\(words[row % words.count]) Systems \(row)", ["Q\(row)"])
        }
        let clock = ContinuousClock()
        var built: SearchIndex?
        let indexing = clock.measure { built = CompanySearch.index(listings) }
        let index = try #require(built)
        var counts: [Int] = []
        let searching = clock.measure {
            for query in ["a", "q1", "halvard sys", "systems 10", "zz"] {
                counts.append(CompanySearch.results(for: query, in: index).count)
            }
        }
        #expect(counts == [50, 50, 50, 50, 0])
        #expect(indexing < .seconds(3), "Indexing took \(indexing)")
        #expect(searching < .seconds(2), "Five searches took \(searching)")
    }

    @Test("A name prefix query of several words matches at a word start")
    func multiWord() {
        let index = CompanySearch.index(Self.ranked)
        #expect(Self.names(CompanySearch.results(for: "quilby banc", in: index)) == ["Upper Quilby Bancorp"])
        #expect(Self.names(CompanySearch.results(for: "harbor res", in: index)) == ["Tranquil Harbor Resorts"])
    }
}
