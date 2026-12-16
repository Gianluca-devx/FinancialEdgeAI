//
//  SnapshotPresenter.swift
//  Snapshot
//
//  The snapshot screen as plain values: the header, the two text cards, the key cards and their legend, More numbers,
//  All numbers and the footer; plus the rows of Search and Saved (spec, UI and UX).
//

import Foundation

/// The snapshot's header.
nonisolated struct SnapshotHeaderDisplay: Equatable, Sendable {
    let name: String
    /// "NVLI · Nasdaq · Industrial instruments", with missing parts left out; nil when every part is missing.
    let detailLine: String?
    /// "Annual report 2025 · filed Feb 24, 2026".
    let reportLine: String
    /// "Available offline" while the file exists; nil otherwise.
    let offlineBadge: String?
}

/// The legend over the key cards: "Better than 2024", "Worse than 2024".
nonisolated struct LegendDisplay: Equatable, Sendable {
    let better: String
    let worse: String
}

/// A group of "All numbers".
nonisolated struct MetricGroupDisplay: Equatable, Sendable, Identifiable {
    let group: MetricGroup
    /// "Income", "Cash flow", "Balance sheet", "Ratios".
    let title: String
    let rows: [MetricRowDisplay]

    var id: String { title }
}

/// The whole snapshot screen.
nonisolated struct SnapshotDisplay: Equatable, Sendable {
    let header: SnapshotHeaderDisplay
    let overview: SectionCardDisplay
    let business: SectionCardDisplay
    /// "Key numbers · 2025".
    let keyNumbersTitle: String
    /// Nil when no key card has a tone.
    let legend: LegendDisplay?
    /// The six key cards, in `MetricKey.keyCards` order.
    let keyCards: [MetricCardDisplay]
    /// "More numbers".
    let moreNumbersTitle: String
    /// In `MetricKey.moreNumbers` order.
    let moreNumbers: [MetricRowDisplay]
    /// "See all numbers".
    let seeAllTitle: String
    /// "Form 10-K · fiscal year 2025 · filed Feb 24, 2026", the computed line, "Not investment advice".
    let footerLines: [String]
}

/// A row of Saved: "<name> · Annual report 2025 · saved Dec 16".
nonisolated struct SavedRowDisplay: Equatable, Sendable {
    let title: String
    /// "Annual report 2025 · saved Dec 16".
    let subtitle: String
    /// The whole row in one line.
    let text: String
    /// "Northvale Instruments, Annual report 2025, saved Dec 16".
    let accessibilityLabel: String
}

/// A row of Search: the name, then the ticker and the exchange (or the ticker alone), and the "Saved" mark.
nonisolated struct SearchRowDisplay: Equatable, Sendable {
    let title: String
    let subtitle: String?
    /// "Saved" when the company is saved; nil otherwise.
    let savedMark: String?
    let accessibilityLabel: String
}

nonisolated enum SnapshotPresenter {

    // MARK: The whole screen

    static func display(for snapshot: CompanySnapshot, isSaved: Bool, availability: WriterAvailability,
                        isRunning: Bool, isOnline: Bool) -> SnapshotDisplay {
        let cards = keyCards(for: snapshot)
        return SnapshotDisplay(
            header: header(for: snapshot, isSaved: isSaved),
            overview: SectionPresenter.card(snapshot.texts.overview, section: .overview, availability: availability,
                                            isRunning: isRunning, isOnline: isOnline),
            business: SectionPresenter.card(snapshot.texts.business, section: .business, availability: availability,
                                            isRunning: isRunning, isOnline: isOnline),
            keyNumbersTitle: Copy.SnapshotScreen.keyNumbersTitle(fiscalYear: snapshot.fiscalYear),
            legend: legend(for: cards, fiscalYear: snapshot.fiscalYear),
            keyCards: cards,
            moreNumbersTitle: Copy.SnapshotScreen.moreNumbers,
            moreNumbers: moreNumbers(for: snapshot),
            seeAllTitle: Copy.SnapshotScreen.seeAllNumbers,
            footerLines: footer(for: snapshot))
    }

    // MARK: Parts

    static func header(for snapshot: CompanySnapshot, isSaved: Bool) -> SnapshotHeaderDisplay {
        SnapshotHeaderDisplay(
            name: snapshot.name,
            detailLine: detailLine(ticker: snapshot.tickers.first, exchange: snapshot.exchange,
                                   industry: snapshot.industry),
            reportLine: Copy.SnapshotScreen.reportLine(fiscalYear: snapshot.fiscalYear,
                                                       filed: snapshot.filing.filingDate),
            offlineBadge: isSaved ? Copy.SnapshotScreen.offlineBadge : nil)
    }

    /// "TICK · Exchange · Industry", leaving out the parts that are missing or blank; nil when all are.
    static func detailLine(ticker: String?, exchange: String?, industry: String?) -> String? {
        let parts = [ticker, exchange, industry]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: Copy.separator)
    }

    static func keyCards(for snapshot: CompanySnapshot) -> [MetricCardDisplay] {
        MetricKey.keyCards.map {
            MetricPresenter.card(MetricPresenter.result($0, in: snapshot.metrics), fiscalYear: snapshot.fiscalYear,
                                 metrics: snapshot.metrics)
        }
    }

    /// The legend, hidden (nil) when no key card is better or worse.
    static func legend(for cards: [MetricCardDisplay], fiscalYear: Int) -> LegendDisplay? {
        guard cards.contains(where: { $0.tone != .neutral }) else { return nil }
        return LegendDisplay(better: Copy.SnapshotScreen.legendBetter(previousYear: fiscalYear - 1),
                             worse: Copy.SnapshotScreen.legendWorse(previousYear: fiscalYear - 1))
    }

    static func moreNumbers(for snapshot: CompanySnapshot) -> [MetricRowDisplay] {
        MetricKey.moreNumbers.map {
            MetricPresenter.row(MetricPresenter.result($0, in: snapshot.metrics), fiscalYear: snapshot.fiscalYear)
        }
    }

    /// Every metric, grouped Income, Cash flow, Balance sheet, Ratios, each in `MetricKey.allCases` order.
    static func allNumbers(for snapshot: CompanySnapshot) -> [MetricGroupDisplay] {
        MetricGroup.allCases.map { group in
            MetricGroupDisplay(
                group: group, title: Copy.SnapshotScreen.groupTitle(group),
                rows: MetricKey.allCases.filter { $0.group == group }.map {
                    MetricPresenter.row(MetricPresenter.result($0, in: snapshot.metrics), fiscalYear: snapshot.fiscalYear)
                })
        }
    }

    static func footer(for snapshot: CompanySnapshot) -> [String] {
        [
            Copy.SnapshotScreen.footerFiling(form: snapshot.filing.form, fiscalYear: snapshot.fiscalYear,
                                             filed: snapshot.filing.filingDate),
            Copy.SnapshotScreen.footerComputed,
            Copy.SnapshotScreen.footerAdvice,
        ]
    }

    /// The detail of one metric of the snapshot.
    static func detail(_ key: MetricKey, in snapshot: CompanySnapshot) -> MetricDetailDisplay {
        MetricPresenter.detail(MetricPresenter.result(key, in: snapshot.metrics), snapshot: snapshot)
    }

    // MARK: Saved and Search rows

    /// "<name> · Annual report 2025 · saved Dec 16". `savedAt` is shown in `timeZone` (the device's, passed in so
    /// tests are deterministic); the year is added when it is not the year of `now`.
    static func savedRow(name: String, fiscalYear: Int, savedAt: Date, timeZone: TimeZone,
                         now: Date = Date()) -> SavedRowDisplay {
        let subtitle = Copy.Saved.rowSubtitle(fiscalYear: fiscalYear,
                                              savedDate: savedDate(savedAt, timeZone: timeZone, now: now))
        return SavedRowDisplay(title: name, subtitle: subtitle, text: "\(name)\(Copy.separator)\(subtitle)",
                               accessibilityLabel: spoken([name, subtitle]))
    }

    static func savedRow(for snapshot: CompanySnapshot, timeZone: TimeZone, now: Date = Date()) -> SavedRowDisplay {
        savedRow(name: snapshot.name, fiscalYear: snapshot.fiscalYear, savedAt: snapshot.savedAt, timeZone: timeZone,
                 now: now)
    }

    /// "Dec 16" in `timeZone`; "Dec 16, 2025" when that is not the year of `now`.
    static func savedDate(_ date: Date, timeZone: TimeZone, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let base = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "en_US"),
                                    calendar: calendar, timeZone: timeZone)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let style = sameYear ? base.month(.abbreviated).day() : base.month(.abbreviated).day().year()
        return date.formatted(style)
    }

    /// A company of the SEC's list in Search.
    static func searchRow(for listing: CompanyListing, isSaved: Bool) -> SearchRowDisplay {
        let subtitle = detailLine(ticker: listing.tickers.first, exchange: listing.exchange, industry: nil)
        let savedMark = isSaved ? Copy.Search.savedMark : nil
        return SearchRowDisplay(title: listing.name, subtitle: subtitle, savedMark: savedMark,
                                accessibilityLabel: spoken([listing.name, subtitle, savedMark].compactMap { $0 }))
    }

    /// A saved company under "Saved on this iPhone" in Search: "LKSW · Annual report 2025".
    static func recentRow(name: String, ticker: String?, fiscalYear: Int) -> SearchRowDisplay {
        let subtitle = Copy.Saved.recentSubtitle(ticker: ticker, fiscalYear: fiscalYear)
        return SearchRowDisplay(title: name, subtitle: subtitle, savedMark: nil,
                                accessibilityLabel: spoken([name, subtitle]))
    }

    /// Parts joined for VoiceOver, with commas in place of the visible " · ".
    private static func spoken(_ parts: [String]) -> String {
        parts.joined(separator: Copy.separator).replacingOccurrences(of: Copy.separator, with: ", ")
    }
}
