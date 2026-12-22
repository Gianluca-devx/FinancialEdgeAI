//
//  PresentationSnapshotPresenterTests.swift
//  SnapshotTests
//
//  The snapshot screen, the Saved and Search rows (spec, UI and UX). Made-up companies only.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: snapshot screen")
struct PresentationSnapshotPresenterTests {

    typealias S = PresentationSamples
    static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    static let utc = TimeZone(identifier: "UTC")!

    @Test("The header: name, ticker · exchange · industry, the report line and the badge")
    func header() {
        let header = SnapshotPresenter.header(for: S.snapshot(), isSaved: true)
        #expect(header.name == "Northvale Instruments")
        #expect(header.detailLine == "NVLI \u{00B7} Nasdaq \u{00B7} Industrial instruments")
        #expect(header.reportLine == "Annual report 2025 \u{00B7} filed Feb 24, 2026")
        #expect(header.offlineBadge == "Available offline")
        #expect(SnapshotPresenter.header(for: S.snapshot(), isSaved: false).offlineBadge == nil)
    }

    @Test("Missing header parts are left out")
    func headerParts() {
        #expect(SnapshotPresenter.detailLine(ticker: "NWBL", exchange: nil, industry: "Biotechnology")
                == "NWBL \u{00B7} Biotechnology")
        #expect(SnapshotPresenter.detailLine(ticker: nil, exchange: "NYSE", industry: nil) == "NYSE")
        #expect(SnapshotPresenter.detailLine(ticker: "QLHC", exchange: "Nasdaq", industry: "  ") == "QLHC \u{00B7} Nasdaq")
        #expect(SnapshotPresenter.detailLine(ticker: nil, exchange: nil, industry: nil) == nil)
        let bare = SnapshotPresenter.header(for: S.snapshot(tickers: [], exchange: nil, industry: nil), isSaved: false)
        #expect(bare.detailLine == nil)
    }

    @Test("The six key cards and More numbers follow the spec's order")
    func order() {
        let snapshot = S.snapshot()
        #expect(SnapshotPresenter.keyCards(for: snapshot).map(\.key) == MetricKey.keyCards)
        #expect(SnapshotPresenter.moreNumbers(for: snapshot).map(\.key) == MetricKey.moreNumbers)
        #expect(SnapshotPresenter.keyCards(for: snapshot).map(\.label)
                == ["Revenue", "Net income", "EPS (per share)", "Free cash flow", "Debt to equity", "Current ratio"])
    }

    @Test("All numbers: four groups, every metric once")
    func allNumbers() {
        let groups = SnapshotPresenter.allNumbers(for: S.snapshot())
        #expect(groups.map(\.title) == ["Income", "Cash flow", "Balance sheet", "Ratios"])
        let keys = groups.flatMap { $0.rows.map(\.key) }
        #expect(keys.count == MetricKey.allCases.count)
        #expect(Set(keys) == Set(MetricKey.allCases))
        #expect(groups[1].rows.map(\.key) == [.operatingCashFlow, .capitalSpending, .freeCashFlow])
        let sparse = SnapshotPresenter.allNumbers(for: S.snapshot(metrics: S.sparseMetrics))
        for row in sparse.flatMap(\.rows) where row.isMissing {
            #expect(row.missingReason?.isEmpty == false, "no reason for \(row.key)")
        }
    }

    @Test("The legend shows when a key card has a tone, and hides when none has")
    func legend() {
        let display = SnapshotPresenter.display(for: S.snapshot(), isSaved: true, availability: .available,
                                                isRunning: false, isOnline: true)
        #expect(display.legend == LegendDisplay(better: "Better than 2024", worse: "Worse than 2024"))
        #expect(display.keyNumbersTitle == "Key numbers \u{00B7} 2025")
        #expect(display.moreNumbersTitle == "More numbers")
        #expect(display.seeAllTitle == "See all numbers")

        let noPriors = S.metrics.map { metric in
            MetricResult(key: metric.key, current: metric.current, previous: nil, missing: metric.missing,
                         previousMissing: .notInFiling, isComputed: metric.isComputed, isBasicEPS: false,
                         includesRestrictedCash: metric.includesRestrictedCash, source: metric.source,
                         history: [], historyBroken: false)
        }
        let hidden = SnapshotPresenter.display(for: S.snapshot(metrics: noPriors), isSaved: true,
                                               availability: .available, isRunning: false, isOnline: true)
        #expect(hidden.legend == nil)
        #expect(SnapshotPresenter.legend(for: SnapshotPresenter.keyCards(for: S.snapshot(metrics: S.sparseMetrics)),
                                         fiscalYear: 2025) == LegendDisplay(better: "Better than 2024",
                                                                             worse: "Worse than 2024"))
    }

    @Test("The footer")
    func footer() {
        #expect(SnapshotPresenter.footer(for: S.snapshot()) == [
            "Form 10-K \u{00B7} fiscal year 2025 \u{00B7} filed Feb 24, 2026",
            "Computed values are calculated by the app from the filing's numbers.",
            "Not investment advice",
        ])
    }

    @Test("The two text cards come from the stored texts")
    func sections() {
        let texts = CompanyTexts(overview: .written("Northvale makes sensors.", shortened: false), business: nil)
        let display = SnapshotPresenter.display(for: S.snapshot(texts: texts), isSaved: true,
                                                availability: .unavailable(.deviceNotEligible), isRunning: true,
                                                isOnline: true)
        #expect(display.overview.body == "Northvale makes sensors.")
        #expect(display.overview.title == "In short")
        #expect(display.business.kind == .writing)
        #expect(display.business.title == "How it makes money")
    }

    @Test("A Saved row shows savedAt in the time zone passed in")
    func savedRow() {
        // 03:00 UTC on Dec 17 is still Dec 16 in Los Angeles.
        let savedAt = ISO8601DateFormatter().date(from: "2026-12-17T03:00:00Z")!
        let now = ISO8601DateFormatter().date(from: "2026-12-20T12:00:00Z")!
        let row = SnapshotPresenter.savedRow(name: "Northvale Instruments", fiscalYear: 2025, savedAt: savedAt,
                                             timeZone: Self.losAngeles, now: now)
        #expect(row.text == "Northvale Instruments \u{00B7} Annual report 2025 \u{00B7} saved Dec 16")
        #expect(row.title == "Northvale Instruments")
        #expect(row.subtitle == "Annual report 2025 \u{00B7} saved Dec 16")
        #expect(row.accessibilityLabel == "Northvale Instruments, Annual report 2025, saved Dec 16")
        let utcRow = SnapshotPresenter.savedRow(name: "Northvale Instruments", fiscalYear: 2025, savedAt: savedAt,
                                                timeZone: Self.utc, now: now)
        #expect(utcRow.subtitle == "Annual report 2025 \u{00B7} saved Dec 17")
        let lastYear = SnapshotPresenter.savedRow(
            for: S.snapshot(savedAt: ISO8601DateFormatter().date(from: "2025-12-16T18:00:00Z")!),
            timeZone: Self.losAngeles, now: now)
        #expect(lastYear.subtitle == "Annual report 2025 \u{00B7} saved Dec 16, 2025")
        #expect(Copy.Saved.summary(count: 3) == "3 companies \u{00B7} all available offline")
        #expect(Copy.Saved.summary(count: 1) == "1 company \u{00B7} available offline")
    }

    @Test("Search rows: the ticker and exchange, or the ticker alone, and the Saved mark")
    func searchRows() {
        let listing = CompanyListing(cik: 9_876_543, name: "Northvale Instruments", tickers: ["NVLI", "NVLIP"],
                                     exchange: "Nasdaq")
        let row = SnapshotPresenter.searchRow(for: listing, isSaved: true)
        #expect(row.title == "Northvale Instruments")
        #expect(row.subtitle == "NVLI \u{00B7} Nasdaq")
        #expect(row.savedMark == "Saved")
        #expect(row.accessibilityLabel == "Northvale Instruments, NVLI, Nasdaq, Saved")

        let noExchange = CompanyListing(cik: 9_870_001, name: "Northwick Biolabs", tickers: ["NWBL"], exchange: nil)
        #expect(SnapshotPresenter.searchRow(for: noExchange, isSaved: false).subtitle == "NWBL")
        #expect(SnapshotPresenter.searchRow(for: noExchange, isSaved: false).savedMark == nil)

        let recent = SnapshotPresenter.recentRow(name: "Larkspur Software", ticker: "LKSW", fiscalYear: 2025)
        #expect(recent.subtitle == "LKSW \u{00B7} Annual report 2025")
        #expect(recent.accessibilityLabel == "Larkspur Software, LKSW, Annual report 2025")

        // Odd input: no ticker at all leaves the missing part out, with no stray separator.
        #expect(SnapshotPresenter.recentRow(name: "Larkspur Software", ticker: nil, fiscalYear: 2025).subtitle
                == "Annual report 2025")
        let bare = CompanyListing(cik: 9_870_002, name: "Larkspur Software", tickers: [], exchange: nil)
        #expect(SnapshotPresenter.searchRow(for: bare, isSaved: false).subtitle == nil)
        #expect(SnapshotPresenter.searchRow(for: bare, isSaved: false).accessibilityLabel == "Larkspur Software")
    }
}
