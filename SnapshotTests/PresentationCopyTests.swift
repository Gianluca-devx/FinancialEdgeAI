//
//  PresentationCopyTests.swift
//  SnapshotTests
//
//  The copy (spec, UI and UX; D9; Tests > Presentation): every missing reason for every metric, the edge states, the
//  canvas strings word for word, the dates in UTC, plain years, and no advice words anywhere.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: copy")
struct PresentationCopyTests {

    typealias S = PresentationSamples

    // MARK: Missing values

    @Test("Every missing reason for every metric gives a fixed, non-empty string", arguments: MetricKey.allCases)
    func missingReasons(key: MetricKey) {
        for reason in S.missingReasons {
            let text = Copy.Numbers.missingReason(reason, key: key)
            #expect(!text.isEmpty)
            #expect(text.hasSuffix("."))
            #expect(text.first?.isUppercase == true)
            #expect(!text.contains("  "))
            // Fixed words: no Swift spelling of the case or the key leaks into the sentence.
            let camelCaseKeys = MetricKey.allCases.map(\.rawValue).filter { $0.contains(where: \.isUppercase) }
            for leak in ["Optional(", "\\(", "MetricKey", "MissingReason", "notInFiling", "otherCurrency", "inputMissing",
                         "divisorZero", "negativeEquity"] + camelCaseKeys {
                #expect(!text.contains(leak), "\(leak) in: \(text)")
            }
            // The sentence names what it is about.
            switch reason {
            case .notInFiling:
                #expect(text == "The SEC's data for this filing doesn't include \(Copy.Numbers.lowercasedLabel(key)).")
            case .otherCurrency(let unit):
                let code = String(unit.prefix { $0 != "/" })
                #expect(text == "The filing reports this in \(code), not US dollars.")
            case .inputMissing(let inputs):
                for input in inputs.isEmpty ? key.inputs : inputs {
                    #expect(text.contains(Copy.Numbers.lowercasedLabel(input)), "\(input) in: \(text)")
                }
                #expect(text.hasPrefix("The SEC's data for this filing doesn't include "))
                #expect(text.contains("so \(Copy.Numbers.lowercasedLabel(key)) can't be computed."))
                #expect(text.hasSuffix("The app never estimates a missing number."))
            case .divisorZero(let divisor):
                #expect(text == "The filing reports \(Copy.Numbers.lowercasedLabel(divisor)) as zero, so this can't be computed.")
            case .negativeEquity:
                #expect(text == "Shareholders' equity is below zero, so this ratio has no meaning.")
            }
            let label = Copy.Numbers.missingLabel(reason)
            switch reason {
            case .notInFiling, .otherCurrency, .inputMissing: #expect(label == "Not reported")
            case .divisorZero, .negativeEquity: #expect(label == "Not available")
            }
            let card = MetricPresenter.card(
                MetricResult(key: key, current: nil, previous: nil, missing: reason, previousMissing: nil,
                             isComputed: key.isComputed, isBasicEPS: false, includesRestrictedCash: false, source: nil,
                             history: [], historyBroken: false),
                fiscalYear: 2025, metrics: [])
            #expect(card.missingReason == text)
            #expect(card.accessibilityLabel == "\(key.label), \(label.lowercased()), \(text)")
        }
    }

    @Test("The missing reasons, word for word")
    func missingWording() {
        #expect(Copy.Numbers.missingReason(.notInFiling, key: .revenue)
                == "The SEC's data for this filing doesn't include revenue.")
        #expect(Copy.Numbers.missingReason(.notInFiling, key: .epsDiluted)
                == "The SEC's data for this filing doesn't include EPS (per share).")
        #expect(Copy.Numbers.missingReason(.notInFiling, key: .shareholdersEquity)
                == "The SEC's data for this filing doesn't include shareholders' equity.")
        #expect(Copy.Numbers.missingReason(.otherCurrency("CAD"), key: .revenue)
                == "The filing reports this in CAD, not US dollars.")
        #expect(Copy.Numbers.missingReason(.otherCurrency("EUR/shares"), key: .epsDiluted)
                == "The filing reports this in EUR, not US dollars.")
        // A unit with no code before the slash never leaves a gap in the sentence.
        for unit in ["", "/shares", " /shares"] {
            #expect(Copy.Numbers.missingReason(.otherCurrency(unit), key: .revenue)
                    == "The filing reports this in another currency, not US dollars.")
        }
        #expect(Copy.Numbers.missingReason(.inputMissing([.operatingCashFlow, .capitalSpending]), key: .freeCashFlow)
                == "The SEC's data for this filing doesn't include operating cash flow or capital spending, so free "
                + "cash flow can't be computed. The app never estimates a missing number.")
        #expect(Copy.Numbers.missingReason(.inputMissing([]), key: .netMargin)
                == "The SEC's data for this filing doesn't include net income or revenue, so net margin can't be "
                + "computed. The app never estimates a missing number.")
        #expect(Copy.Numbers.missingReason(.divisorZero(.revenue), key: .operatingMargin)
                == "The filing reports revenue as zero, so this can't be computed.")
        #expect(Copy.Numbers.missingReason(.negativeEquity, key: .debtToEquity)
                == "Shareholders' equity is below zero, so this ratio has no meaning.")
        #expect(Copy.Numbers.joined(["a", "b", "c"], with: "or") == "a, b or c")
    }

    // MARK: Edge states, stages, refresh

    @Test("Every build error has its state", arguments: S.buildErrors)
    func edgeStates(error: BuildError) {
        let state = Copy.Edge.state(for: error, companyName: "Northwick Biolabs")
        #expect(!state.title.isEmpty)
        #expect(!state.message.isEmpty)
        switch error {
        case .noAnnualReport:
            #expect(state.message == "This company hasn't filed an annual report (Form 10-K) with the SEC yet.")
            #expect(state.action == nil)
        case .foreignFiler(let form):
            #expect(state.message == "This company files its annual report on Form \(form), as companies based "
                    + "outside the US do. Snapshot reads Form 10-K only, for now.")
        case .unsupportedFiler:
            #expect(state.message == "Snapshot can't read this filer yet. Funds and trusts report in a different way.")
        case .numbersNotReady:
            #expect(state.message == "The numbers for this report are not available yet. Try again later.")
            #expect(state.actionTitle == "Retry")
        case .network(.offline):
            #expect(state.title == "You're offline")
            #expect(state.message == "Northwick Biolabs isn't on this iPhone yet. Open it once while online: it's "
                    + "saved automatically, and after that it works offline.")
            #expect(state.actionTitle == "OK")
        case .network(.blocked):
            #expect(state.message == "The SEC is limiting requests right now. Try again in a minute.")
            #expect(state.action == .retry)
        case .network:
            #expect(state.message == "Couldn't reach the SEC. Try again.")
            #expect(state.action == .retry)
        }
    }

    @Test("The stage lines and the refresh messages")
    func stages() {
        #expect(Copy.SnapshotScreen.stage(.findingReport) == "Finding the annual report\u{2026}")
        #expect(Copy.SnapshotScreen.stage(.readingNumbers) == "Reading the numbers\u{2026}")
        #expect(Copy.SnapshotScreen.stage(.readingDescription) == "Reading the company's description\u{2026}")
        #expect(Copy.SnapshotScreen.stage(.writingSummary) == "Writing the summary\u{2026}")
        #expect(Copy.SnapshotScreen.stage(.done) == nil)
        #expect(Copy.SnapshotScreen.refreshFailed == "Couldn't update. Showing the saved copy.")
        #expect(Copy.SnapshotScreen.refreshOffline == "You're offline. Showing the saved copy.")
    }

    // MARK: Canvas and spec strings

    @Test("The strings taken from the canvas, word for word")
    func canvasStrings() {
        #expect(Copy.Welcome.title == "Understand any US company in a minute")
        #expect(Copy.Welcome.subtitle
                == "Pick any company that files with the SEC. See what it does, how it makes money and its key numbers.")
        #expect(Copy.Search.caption == "Every company that files with the SEC. Search works offline.")
        #expect(Copy.Search.emptyHint == "Type a company name or a ticker, like \u{201C}north\u{201D}.")
        #expect(Copy.Search.noResults == "No company found. Check the spelling, or try the ticker.")
        #expect(Copy.Offline.title == "You're offline")
        #expect(Copy.Offline.savedCompaniesStillWork(count: 3) == "Your 3 saved companies still work offline.")
        #expect(Copy.Offline.savedCompaniesStillWork(count: 0) == nil)
        #expect(Copy.Sections.notStatedTitle == "Not stated in the report text")
        #expect(Copy.Sections.aiNote == "Written by Apple Intelligence on this iPhone from the annual report. "
                + "It can miss details.")
        #expect(Copy.Welcome.appleIntelligence == "Summaries are written by Apple Intelligence on your iPhone, with "
                + "nothing to download. Without it, you see the company's own description instead.")
    }

    @Test("The spec's welcome lines, with the privacy line changed")
    func welcome() {
        #expect(Copy.Welcome.features.map(\.title) == ["Exact numbers", "Works offline", "Private"])
        #expect(Copy.Welcome.features[2].detail
                == "No account. Summaries are written on your iPhone. The app only downloads public filings from the SEC.")
        #expect(Copy.Search.loading == "Loading the company list\u{2026}")
        #expect(Copy.Search.offlineNoCache == "Connect to the internet once to load the company list.")
        #expect(Copy.Search.failed == "Couldn't load the company list.")
    }

    // MARK: Dates

    @Test("SEC dates stay calendar days for a user in Los Angeles")
    func datesInLosAngeles() throws {
        let filed = try #require(SECDate.parse("2026-02-24"))
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // A formatter that followed the device's time zone would show the day before: the trap the app avoids.
        let naive = filed.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                     locale: Locale(identifier: "en_US"), timeZone: losAngeles))
        #expect(naive == "Feb 23, 2026")
        #expect(SECDate.format(filed) == "Feb 24, 2026")
        #expect(Copy.SnapshotScreen.reportLine(fiscalYear: 2025, filed: filed)
                == "Annual report 2025 \u{00B7} filed Feb 24, 2026")
        #expect(Copy.Detail.period(start: S.periodStart, end: S.periodEnd) == "Sep 29, 2024 \u{2013} Sep 27, 2025")
        // Year boundaries: a device-zone formatter would move these into the year before.
        let newYear = try #require(SECDate.parse("2026-01-01"))
        #expect(newYear.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                   locale: Locale(identifier: "en_US"), timeZone: losAngeles))
                == "Dec 31, 2025")
        #expect(SECDate.format(newYear) == "Jan 1, 2026")
        #expect(Copy.Detail.period(start: newYear, end: try #require(SECDate.parse("2026-12-31")))
                == "Jan 1, 2026 \u{2013} Dec 31, 2026")
        #expect(Copy.Detail.instant(try #require(SECDate.parse("2028-02-29"))) == "On Feb 29, 2028")
        #expect(Copy.Detail.revised(form: "10-K/A", filed: try #require(SECDate.parse("2026-03-03")))
                == "Revised in Form 10-K/A filed Mar 3, 2026")
        #expect(Copy.SnapshotScreen.footerFiling(form: "10-K", fiscalYear: 2025, filed: filed)
                == "Form 10-K \u{00B7} fiscal year 2025 \u{00B7} filed Feb 24, 2026")
        // The one date the app shows in the device's time zone, savedAt, follows the zone passed in.
        let savedAt = ISO8601DateFormatter().date(from: "2026-02-24T05:00:00Z")!
        #expect(SnapshotPresenter.savedDate(savedAt, timeZone: losAngeles, now: savedAt) == "Feb 23")
    }

    @Test("The app's date path ignores the device's time zone")
    func datesIgnoreDeviceZone() throws {
        // The first and the last second of the same UTC day must both read that day. A formatter that followed the
        // device's zone moves one of the two into another day on any device whose zone is not UTC: the last second
        // east of UTC (this Mac and its simulators are in Central Europe), the first second west of it (a US user).
        // No process-wide default zone is changed, so tests that run in parallel are not affected.
        let first = try #require(SECDate.parse("2026-02-24"))
        let last = first.addingTimeInterval(86_399)
        let device = TimeZone.current
        var deviceCalendar = Calendar(identifier: .gregorian)
        deviceCalendar.timeZone = device
        if device.secondsFromGMT(for: first) != 0 {
            // The trap is real on this device: the two instants fall on different local days.
            #expect(deviceCalendar.component(.day, from: first) != deviceCalendar.component(.day, from: last))
        }
        let unitedStates = [TimeZone(identifier: "America/Los_Angeles")!, TimeZone(identifier: "America/New_York")!]
        for zone in unitedStates {
            let naive = first.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
                                                         locale: Locale(identifier: "en_US"), timeZone: zone))
            #expect(naive == "Feb 23, 2026", "a device-zone formatter in \(zone.identifier)")
        }
        for instant in [first, last] {
            #expect(SECDate.format(instant) == "Feb 24, 2026")
            #expect(Copy.SnapshotScreen.reportLine(fiscalYear: 2025, filed: instant)
                    == "Annual report 2025 \u{00B7} filed Feb 24, 2026")
            #expect(Copy.SnapshotScreen.footerFiling(form: "10-K", fiscalYear: 2025, filed: instant)
                    == "Form 10-K \u{00B7} fiscal year 2025 \u{00B7} filed Feb 24, 2026")
            #expect(Copy.Detail.instant(instant) == "On Feb 24, 2026")
            #expect(Copy.Detail.revised(form: "10-K/A", filed: instant) == "Revised in Form 10-K/A filed Feb 24, 2026")
            #expect(Copy.Detail.period(start: instant, end: instant) == "Feb 24, 2026 \u{2013} Feb 24, 2026")
        }
        let header = SnapshotPresenter.header(for: S.snapshot(), isSaved: false)
        #expect(header.reportLine == "Annual report 2025 \u{00B7} filed Feb 24, 2026")
    }

    @Test("The fiscal-year label fallback reads a report date of 2023-01-01 as 2023")
    func labelFallback() throws {
        let reportDate = try #require(SECDate.parse("2023-01-01"))
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        #expect(losAngeles.component(.year, from: reportDate) == 2022)
        #expect(SECDate.year(of: reportDate) == 2023)
    }

    // MARK: Every string: plain years and no advice

    /// Every user-facing string this module can produce for the samples.
    static func allStrings() -> [String] {
        var strings = Copy.allConstants
        for stage in [LoadStage.findingReport, .readingNumbers, .readingDescription, .writingSummary, .done] {
            strings += [Copy.SnapshotScreen.stage(stage)].compactMap { $0 }
        }
        for group in MetricGroup.allCases { strings.append(Copy.SnapshotScreen.groupTitle(group)) }
        for error in S.buildErrors {
            let state = Copy.Edge.state(for: error, companyName: "Northwick Biolabs")
            strings += [state.title, state.message, state.actionTitle].compactMap { $0 }
        }
        strings += [Copy.Offline.message(companyName: "Quillon Health")]
        strings += [1, 3].compactMap { Copy.Offline.savedCompaniesStillWork(count: $0) }
        let reasons: [WriterAvailability.Reason] = [.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .other]
        strings += reasons.map(Copy.Sections.availabilityNote)
        for key in MetricKey.allCases {
            strings.append(key.label)
            for reason in S.missingReasons { strings.append(Copy.Numbers.missingReason(reason, key: key)) }
        }
        for metrics in [S.metrics, S.sparseMetrics] {
            let snapshot = S.snapshot(metrics: metrics)
            for availability in S.availabilities {
                for text in S.sectionTexts {
                    let display = SnapshotPresenter.display(
                        for: CompanySnapshot(schemaVersion: 1, cik: snapshot.cik, name: snapshot.name,
                                             tickers: snapshot.tickers, exchange: snapshot.exchange,
                                             industry: snapshot.industry, fiscalYear: 2025, filing: snapshot.filing,
                                             metrics: metrics, businessText: nil,
                                             texts: CompanyTexts(overview: text, business: text),
                                             savedAt: snapshot.savedAt),
                        isSaved: true, availability: availability, isRunning: false, isOnline: false)
                    strings += sectionStrings(display.overview) + sectionStrings(display.business)
                    strings += [display.header.name, display.header.reportLine, display.keyNumbersTitle,
                                display.moreNumbersTitle, display.seeAllTitle]
                    strings += [display.header.detailLine, display.header.offlineBadge, display.legend?.better,
                                display.legend?.worse].compactMap { $0 }
                    strings += display.footerLines
                }
            }
            for card in SnapshotPresenter.keyCards(for: snapshot) {
                strings += [card.label, card.accessibilityLabel]
                strings += [card.valueText, card.extraLine, card.missingLabel, card.missingReason, card.pill?.combinedText,
                            card.pill?.accessibilityLabel].compactMap { $0 }
            }
            for group in SnapshotPresenter.allNumbers(for: snapshot) {
                strings.append(group.title)
                for row in group.rows {
                    strings += [row.label, row.valueText, row.accessibilityLabel]
                    strings += [row.subtitle, row.missingReason, row.change?.combinedText].compactMap { $0 }
                }
            }
            for key in MetricKey.allCases {
                let detail = SnapshotPresenter.detail(key, in: snapshot)
                strings += [detail.title, detail.subtitle, detail.valueAccessibilityLabel, detail.sourceHeading]
                strings += [detail.valueText, detail.pill?.combinedText, detail.pill?.accessibilityLabel,
                            detail.noPriorLine, detail.missingLabel, detail.missingReason, detail.chart?.heading,
                            detail.chart?.breakNote, detail.chart?.accessibilityLabel].compactMap { $0 }
                strings += detail.sourceRows.flatMap { [$0.label, $0.value] } + detail.notes
                strings += detail.chart?.slots.flatMap { [$0.yearLabel, $0.valueText, $0.accessibilityLabel] } ?? []
            }
        }
        strings.append(SnapshotPresenter.savedRow(for: S.snapshot(), timeZone: TimeZone(identifier: "UTC")!).text)
        strings += [1, 3].map(Copy.Saved.summary)
        for row in [SnapshotPresenter.recentRow(name: "Larkspur Software", ticker: "LKSW", fiscalYear: 2025),
                    SnapshotPresenter.searchRow(for: CompanyListing(cik: 9_876_543, name: "Northvale Instruments",
                                                                    tickers: ["NVLI"], exchange: "Nasdaq"),
                                                isSaved: true)] {
            strings += [row.title, row.accessibilityLabel] + [row.subtitle, row.savedMark].compactMap { $0 }
        }
        // The lines that only some metrics produce: a revised source, computed and basic values with no prior year.
        let revisedSource = S.source("Revenues", accession: "0009876543-26-000011", form: "10-K/A",
                                     filed: S.date("2026-03-03"))
        let revised = S.reported(.revenue, 4_215_000_000, 3_859_000_000, tag: "Revenues", source: revisedSource)
        strings += SnapshotPresenter.detail(.revenue, in: S.snapshot(replacing: revised)).sourceRows.map(\.value)
        for metric in [S.computed(.debtToEquity, 0.40, nil),
                       S.reported(.epsDiluted, 0.35, nil, tag: "EarningsPerShareBasic", isBasicEPS: true)] {
            let card = MetricPresenter.card(metric, fiscalYear: 2025, metrics: S.metrics)
            strings += [card.accessibilityLabel] + [card.extraLine].compactMap { $0 }
        }
        strings += Theme.pairs.map(\.name)
        return strings
    }

    static func sectionStrings(_ card: SectionCardDisplay) -> [String] {
        [card.title, card.accessibilityLabel] + [card.headline, card.body, card.note].compactMap { $0 }
    }

    /// The advice words of spec D9 and the canvas's false privacy claim, matched as substrings, ignoring case, so every
    /// inflection is caught ("selling", "recommended", "cheaper").
    static let adviceTerms = [
        "buy", "sell", "invest in", "recommend", "undervalued", "overvalued", "cheap", "expensive", "strong buy",
        "nothing sent",
    ]

    /// The one allowed use of a term: the canvas's "not stated" line, copied word for word, describes what a company
    /// sells, not a sale of shares. Only this exact phrase is removed before the scan.
    static let allowedPhrases = ["what the company sells"]

    static func adviceWords(in text: String) -> [String] {
        var lower = text.lowercased()
        for phrase in allowedPhrases { lower = lower.replacingOccurrences(of: phrase, with: "") }
        return adviceTerms.filter { lower.contains($0) }
    }

    /// "FY" as a year label ("FY2025", "FY25", "FY 2025"), which the copy never uses; "FYI" is not one.
    static func usesFY(_ text: String) -> Bool {
        text.range(of: "\\bFY(?![A-Za-z])", options: .regularExpression) != nil
    }

    @Test("The FY check catches every form of the label")
    func fyCheckWorks() {
        for text in ["FY2025", "FY25", "FY 2025", "Revenue, FY2024: $3.86B", "(FY2025)"] {
            #expect(Self.usesFY(text), "\(text)")
        }
        for text in ["fiscal year 2025", "Annual report 2025", "FYI", "Key numbers \u{00B7} 2025"] {
            #expect(!Self.usesFY(text), "\(text)")
        }
    }

    @Test("The advice-word check catches advice and lets the canvas's description through")
    func adviceCheckWorks() {
        #expect(Self.adviceWords(in: "Strong Buy") == ["buy", "strong buy"])
        #expect(Self.adviceWords(in: "We recommended this one.") == ["recommend"])
        #expect(Self.adviceWords(in: "It looks cheaper.") == ["cheap"])
        #expect(Self.adviceWords(in: "Time to SELL.") == ["sell"])
        #expect(Self.adviceWords(in: "The shares are Undervalued") == ["undervalued"])
        #expect(Self.adviceWords(in: "Invest in Northvale") == ["invest in"])
        #expect(Self.adviceWords(in: "Everything runs on your iPhone. No account, nothing sent.") == ["nothing sent"])
        #expect(Self.adviceWords(in: "The company sells sensors.") == ["sell"])
        #expect(Self.adviceWords(in: Copy.Sections.notStatedDetail).isEmpty)
        #expect(Self.adviceWords(in: "Not investment advice").isEmpty)
    }

    /// Every string literal written in `Snapshot/Presentation/`, read from the source files (comment lines skipped): a
    /// backstop for a constant that `Copy.allConstants` might miss.
    static func presentationLiterals() throws -> [String] {
        let folder = RepoFiles.url("Snapshot/Presentation")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let literal = #/"((?:[^"\\\n]|\\.)*)"/#
        var strings: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for line in source.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                strings += line.matches(of: literal).map { String($0.output.1) }
            }
        }
        return strings
    }

    @Test("No string literal in Presentation's sources gives advice, says nothing is sent, or uses FY")
    func noAdviceInSources() throws {
        let literals = try Self.presentationLiterals()
        #expect(literals.count > 100)
        #expect(literals.contains(Copy.SnapshotScreen.footerAdvice))
        #expect(literals.contains(Copy.Sections.notStatedDetail))
        for text in literals {
            #expect(Self.adviceWords(in: text).isEmpty, "advice wording in: \(text)")
            #expect(!Self.usesFY(text), "FY in: \(text)")
        }
    }

    @Test("No string gives advice, says nothing is sent, or uses FY")
    func noAdvice() {
        let strings = Self.allStrings()
        #expect(strings.count > 500)
        for text in strings {
            #expect(Self.adviceWords(in: text).isEmpty, "advice wording in: \(text)")
            #expect(!Self.usesFY(text), "FY in: \(text)")
            #expect(text.range(of: "\\bbad\\b|\\bgood investment\\b", options: [.regularExpression, .caseInsensitive])
                    == nil, "a judgement in: \(text)")
        }
    }
}
