//
//  Copy.swift
//  Snapshot
//
//  Every user-facing string that comes from logic (spec, UI and UX, and its copy tables). The strings the spec takes
//  from the design canvas are copied word for word; where the spec gives its own string, the spec's wins. Years read
//  "2025" in labels and the legend, "fiscal year 2025" in subtitles, footers and spoken strings; "FY" is never used.
//  No string gives advice (spec D9): the only judgement words are "Better" and "Worse".
//

import Foundation

nonisolated enum Copy {

    static let appName = "Snapshot"
    static let retry = "Retry"
    static let ok = "OK"
    static let separator = " · "

    // MARK: - Company

    nonisolated enum Company {
        /// The name in an edge state when nothing is known of the company yet ("This company isn't on this iPhone yet…").
        static let unknownName = "This company"
    }

    // MARK: - Welcome

    nonisolated enum Welcome {
        nonisolated struct Feature: Equatable, Sendable {
            let title: String
            let detail: String
        }

        /// The canvas's title and subtitle, word for word.
        static let title = "Understand any US company in a minute"
        static let subtitle =
            "Pick any company that files with the SEC. See what it does, how it makes money and its key numbers."

        /// The spec's three feature lines (the privacy line changed from the canvas's, which was false).
        static let features: [Feature] = [
            Feature(title: "Exact numbers", detail: "Taken from the company's official filing, never guessed by AI."),
            Feature(title: "Works offline", detail: "Companies you open are saved automatically. Read them anywhere."),
            Feature(title: "Private",
                    detail: "No account. Summaries are written on your iPhone. The app only downloads public filings from the SEC."),
        ]

        static let appleIntelligence = "Summaries are written by Apple Intelligence on your iPhone, with nothing to download. "
            + "Without it, you see the company's own description instead."
        static let getStarted = "Get started"
    }

    // MARK: - Tabs

    nonisolated enum Tabs {
        static let search = "Search"
        static let saved = "Saved"
    }

    // MARK: - Search

    nonisolated enum Search {
        static let title = "Search"
        static let prompt = "Company name or ticker"
        static let fieldLabel = "Search companies"
        /// Shown only once the company list is cached.
        static let caption = "Every company that files with the SEC. Search works offline."
        /// The canvas's empty hint and no-results text, word for word.
        static let emptyHint = "Type a company name or a ticker, like \u{201C}north\u{201D}."
        static let noResults = "No company found. Check the spelling, or try the ticker."
        static let resultsHeading = "Companies"
        static let savedHeading = "Saved on this iPhone"
        static let savedMark = "Saved"
        static let loading = "Loading the company list\u{2026}"
        static let offlineNoCache = "Connect to the internet once to load the company list."
        static let failed = "Couldn't load the company list."
    }

    // MARK: - Offline (the canvas's offline alert, word for word)

    nonisolated enum Offline {
        static let title = "You're offline"

        static func message(companyName: String) -> String {
            "\(companyName) isn't on this iPhone yet. Open it once while online: it's saved automatically, and after that it works offline."
        }

        /// The canvas's line under the alert; nil when nothing is saved.
        static func savedCompaniesStillWork(count: Int) -> String? {
            switch count {
            case ..<1: nil
            case 1: "Your saved company still works offline."
            default: "Your \(count) saved companies still work offline."
            }
        }
    }

    // MARK: - Snapshot screen

    nonisolated enum SnapshotScreen {
        static let offlineBadge = "Available offline"
        static let overviewTitle = "In short"
        static let businessTitle = "How it makes money"
        static let moreNumbers = "More numbers"
        static let seeAllNumbers = "See all numbers"
        static let allNumbersTitle = "All numbers"
        static let footerComputed = "Computed values are calculated by the app from the filing's numbers."
        static let footerAdvice = "Not investment advice"
        static let refreshFailed = "Couldn't update. Showing the saved copy."
        static let refreshOffline = "You're offline. Showing the saved copy."

        /// "Annual report 2025 · filed Feb 24, 2026".
        static func reportLine(fiscalYear: Int, filed: Date) -> String {
            "Annual report \(fiscalYear)\(separator)filed \(SECDate.format(filed))"
        }

        /// "Key numbers · 2025".
        static func keyNumbersTitle(fiscalYear: Int) -> String { "Key numbers\(separator)\(fiscalYear)" }

        /// The legend: "Better than 2024", "Worse than 2024".
        static func legendBetter(previousYear: Int) -> String { "Better than \(previousYear)" }
        static func legendWorse(previousYear: Int) -> String { "Worse than \(previousYear)" }

        /// "Form 10-K · fiscal year 2025 · filed Feb 24, 2026".
        static func footerFiling(form: String, fiscalYear: Int, filed: Date) -> String {
            "Form \(form)\(separator)fiscal year \(fiscalYear)\(separator)filed \(SECDate.format(filed))"
        }

        /// The stage line while a company loads; nil when done.
        static func stage(_ stage: LoadStage) -> String? {
            switch stage {
            case .findingReport: "Finding the annual report\u{2026}"
            case .readingNumbers: "Reading the numbers\u{2026}"
            case .readingDescription: "Reading the company's description\u{2026}"
            case .writingSummary: "Writing the summary\u{2026}"
            case .done: nil
            }
        }

        static func groupTitle(_ group: MetricGroup) -> String {
            switch group {
            case .income: "Income"
            case .cashFlow: "Cash flow"
            case .balanceSheet: "Balance sheet"
            case .ratios: "Ratios"
            }
        }
    }

    // MARK: - Text cards (the spec's copy table)

    nonisolated enum Sections {
        static let writing = "Writing\u{2026}"
        static let aiNote = "Written by Apple Intelligence on this iPhone from the annual report. It can miss details."
        static let aiNoteShortened =
            "Written by Apple Intelligence on this iPhone from the annual report, then shortened to fit. It can miss details."
        /// The canvas's two lines for "not stated", word for word.
        static let notStatedTitle = "Not stated in the report text"
        static let notStatedDetail =
            "The report's business section doesn't say what the company sells. The AI writes only what the report states."
        static let openingLines = "The opening lines of the company's own description, from its annual report."
        static let descriptionNotFound = "The company's description could not be found in its annual report."
        static let failed = "The summary couldn't be written for this report."
        static let notWrittenYet = "Not written yet. It is written the next time you open this company online."

        static func title(_ section: SectionLength.Section) -> String {
            switch section {
            case .overview: SnapshotScreen.overviewTitle
            case .business: SnapshotScreen.businessTitle
            }
        }

        static func aiNote(shortened: Bool) -> String { shortened ? aiNoteShortened : aiNote }

        /// The note for a reason Apple Intelligence can't write now.
        static func availabilityNote(_ reason: WriterAvailability.Reason) -> String {
            switch reason {
            case .deviceNotEligible: "Written summaries need an iPhone that supports Apple Intelligence."
            case .appleIntelligenceNotEnabled: "Turn on Apple Intelligence in Settings for a written summary."
            case .modelNotReady, .other: "Apple Intelligence is getting ready. The summary is written once it is."
            }
        }
    }

    // MARK: - Numbers: changes, extra lines, missing values

    nonisolated enum Numbers {
        static let better = "Better"
        static let worse = "Worse"
        static let computedSubtitle = "Computed by the app"
        static let basicSubtitle = "Basic EPS"
        static let restrictedCashSubtitle = "Includes restricted cash"
        static let notReported = "Not reported"
        static let notAvailable = "Not available"
        static let computedWord = "computed"
        static let basicWord = "basic"

        static func word(for tone: Tone) -> String? {
            switch tone {
            case .better: better
            case .worse: worse
            case .neutral: nil
            }
        }

        /// "2024: $3.86B".
        static func priorLine(previousYear: Int, value: String) -> String { "\(previousYear): \(value)" }
        /// "Computed · 2024: 1.12".
        static func computedPriorLine(previousYear: Int, value: String) -> String {
            "Computed\(separator)\(previousYear): \(value)"
        }
        /// "Basic · 2024: $2.27".
        static func basicPriorLine(previousYear: Int, value: String) -> String {
            "Basic\(separator)\(previousYear): \(value)"
        }
        /// "Margin 18.2% · computed".
        static func marginLine(margin: String) -> String { "Margin \(margin)\(separator)computed" }
        /// "No 2024 value".
        static func noPrior(previousYear: Int) -> String { "No \(previousYear) value" }
        /// "Computed · no 2024 value".
        static func computedNoPrior(previousYear: Int) -> String { "Computed\(separator)no \(previousYear) value" }
        /// "Basic · no 2024 value".
        static func basicNoPrior(previousYear: Int) -> String { "Basic\(separator)no \(previousYear) value" }

        // Spoken parts.
        static func spokenNoPrior(previousYear: Int) -> String { "no value for fiscal year \(previousYear)" }
        static func spokenSame(previousYear: Int) -> String { "same as fiscal year \(previousYear)" }
        static func spokenJudgement(_ tone: Tone, previousYear: Int) -> String? {
            switch tone {
            case .better: "better than fiscal year \(previousYear)"
            case .worse: "worse than fiscal year \(previousYear)"
            case .neutral: nil
            }
        }

        /// "Not reported" when the filing lacks the value or an input; "Not available" when a divisor blocks it.
        static func missingLabel(_ reason: MissingReason) -> String {
            switch reason {
            case .notInFiling, .otherCurrency, .inputMissing: notReported
            case .divisorZero, .negativeEquity: notAvailable
            }
        }

        /// The reason a value is missing, in plain words.
        static func missingReason(_ reason: MissingReason, key: MetricKey) -> String {
            switch reason {
            case .notInFiling:
                return "The SEC's data for this filing doesn't include \(lowercasedLabel(key))."
            case .otherCurrency(let code):
                return "The filing reports this in \(currencyCode(code)), not US dollars."
            case .inputMissing(let inputs):
                let names = (inputs.isEmpty ? key.inputs : inputs).map(lowercasedLabel)
                let list = names.isEmpty ? "the numbers it needs" : joined(names, with: Spoken.or)
                return "The SEC's data for this filing doesn't include \(list), so \(lowercasedLabel(key)) can't be "
                    + "computed. The app never estimates a missing number."
            case .divisorZero(let divisor):
                return "The filing reports \(lowercasedLabel(divisor)) as zero, so this can't be computed."
            case .negativeEquity:
                return "Shareholders' equity is below zero, so this ratio has no meaning."
            }
        }

        /// A label in lower case for a sentence; an acronym such as "EPS" keeps its capitals.
        static func lowercasedLabel(_ key: MetricKey) -> String {
            key.label.split(separator: " ", omittingEmptySubsequences: false).map { word in
                let letters = word.filter(\.isLetter)
                if letters.count > 1 && letters.allSatisfy(\.isUppercase) { return String(word) }
                return word.lowercased()
            }.joined(separator: " ")
        }

        /// "a", "a or b", "a, b or c".
        static func joined(_ items: [String], with conjunction: String) -> String {
            switch items.count {
            case 0: return ""
            case 1: return items[0]
            default: return items.dropLast().joined(separator: ", ") + " \(conjunction) " + items[items.count - 1]
            }
        }

        /// Said of a unit with no currency code in front ("", "/shares").
        static let anotherCurrency = "another currency"

        /// "CAD" from "CAD" or "CAD/shares"; "another currency" when no code comes before the slash.
        private static func currencyCode(_ unit: String) -> String {
            let code = unit.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return code.isEmpty ? anotherCurrency : code
        }
    }

    // MARK: - Words of the changes and the spoken values

    nonisolated enum Change {
        /// After a margin's change: "+1.2 pts".
        static let pointsSuffix = "pts"
        /// Between an absolute change and the prior value: "+$200M from −$80.0M".
        static let from = "from"
    }

    /// The words VoiceOver reads for numbers and changes.
    nonisolated enum Spoken {
        static let up = "up"
        static let down = "down"
        static let minus = "minus"
        static let or = "or"
        static let and = "and"
        static let from = "from"
        static let dollar = "dollar"
        static let dollars = "dollars"
        static let perShare = "per share"
        static let percent = "percent"
        static let point = "point"
        static let points = "points"
        static let thousand = "thousand"
        static let million = "million"
        static let billion = "billion"
        static let trillion = "trillion"

        static let all = [up, down, minus, or, and, from, dollar, dollars, perShare, percent, point, points, thousand,
                          million, billion, trillion]
    }

    // MARK: - Chart axes

    /// The axes of the number detail's chart, read by VoiceOver's audio graph.
    nonisolated enum ChartAxis {
        /// The categories of the chart: one bar per fiscal year.
        static let fiscalYear = "Fiscal year"
    }

    // MARK: - Number detail

    nonisolated enum Detail {
        static let sourceHeading = "Where this number comes from"
        static let reportLabel = "Report"
        static let periodLabel = "Period"
        static let exactValueLabel = "Exact value"
        static let restrictedCash = "Includes restricted cash"
        static let basicEPS = "Basic EPS: this filing doesn't report diluted EPS."
        static let historyBreak = "Earlier years were reported on a different basis"
        static let notAvailableSlot = "n/a"

        /// "Northvale Instruments · fiscal year 2025".
        static func subtitle(companyName: String, fiscalYear: Int) -> String {
            "\(companyName)\(separator)fiscal year \(fiscalYear)"
        }

        /// "Last 5 years"; a single year reads "Fiscal year 2025".
        static func chartHeading(years: Int, fiscalYear: Int) -> String {
            years > 1 ? "Last \(years) years" : "Fiscal year \(fiscalYear)"
        }

        /// "Revenue over the last 5 years".
        static func chartLabel(metric: String, years: Int, fiscalYear: Int) -> String {
            years > 1 ? "\(metric) over the last \(years) years" : "\(metric) in fiscal year \(fiscalYear)"
        }

        /// "fiscal year 2023, 4.21 billion dollars" or "fiscal year 2022, not reported".
        static func barLabel(fiscalYear: Int, spokenValue: String?) -> String {
            "fiscal year \(fiscalYear), \(spokenValue ?? "not reported")"
        }

        /// "vs 2024", after the change in the detail's pill.
        static func versus(previousYear: Int) -> String { "vs \(previousYear)" }
        /// "in 2024", after "from <prior>" in the detail's pill.
        static func inYear(_ year: Int) -> String { "in \(year)" }

        /// "Form 10-K · fiscal year 2025".
        static func report(form: String, fiscalYear: Int) -> String { "Form \(form)\(separator)fiscal year \(fiscalYear)" }
        /// "Revised in Form 10-K/A filed Mar 3, 2026".
        static func revised(form: String, filed: Date) -> String { "Revised in Form \(form) filed \(SECDate.format(filed))" }
        /// "Sep 29, 2024 – Sep 27, 2025".
        static func period(start: Date, end: Date) -> String {
            "\(SECDate.format(start)) \u{2013} \(SECDate.format(end))"
        }
        /// "On Sep 27, 2025".
        static func instant(_ end: Date) -> String { "On \(SECDate.format(end))" }

        /// "Computed from operating cash flow $680,000,000 and capital spending $210,000,000".
        static func computedFrom(_ inputs: [(label: String, value: String)]) -> String {
            "Computed from " + Numbers.joined(inputs.map { "\($0.label) \($0.value)" }, with: Spoken.and)
        }
    }

    // MARK: - Saved

    nonisolated enum Saved {
        static let title = "Saved"
        static let emptyTitle = "No saved companies yet"
        static let emptyMessage = "Companies you open in Search are saved here automatically. They work offline."
        static let emptyAction = "Search for a company"
        static let delete = "Delete"

        /// "Annual report 2025 · saved Dec 16".
        static func rowSubtitle(fiscalYear: Int, savedDate: String) -> String {
            "Annual report \(fiscalYear)\(separator)saved \(savedDate)"
        }

        /// "1 company · available offline", "3 companies · all available offline".
        static func summary(count: Int) -> String {
            count == 1 ? "1 company\(separator)available offline" : "\(count) companies\(separator)all available offline"
        }

        /// The subtitle of a saved company in Search: "LKSW · Annual report 2025".
        static func recentSubtitle(ticker: String?, fiscalYear: Int) -> String {
            [ticker, "Annual report \(fiscalYear)"].compactMap { $0 }.joined(separator: separator)
        }
    }

    // MARK: - Edge states

    nonisolated struct EdgeState: Equatable, Sendable {
        nonisolated enum Action: Equatable, Sendable { case retry, ok }

        let title: String
        let message: String
        let action: Action?

        var actionTitle: String? {
            switch action {
            case .retry: Copy.retry
            case .ok: Copy.ok
            case nil: nil
            }
        }
    }

    nonisolated enum Edge {
        static let noAnnualReportTitle = "No annual report yet"
        static let noAnnualReport = "This company hasn't filed an annual report (Form 10-K) with the SEC yet."
        static let notSupportedTitle = "Not supported yet"
        static let unsupportedFiler = "Snapshot can't read this filer yet. Funds and trusts report in a different way."
        static let numbersNotReadyTitle = "Numbers not ready yet"
        static let numbersNotReady = "The numbers for this report are not available yet. Try again later."
        static let blockedTitle = "The SEC is busy"
        static let blocked = "The SEC is limiting requests right now. Try again in a minute."
        static let networkTitle = "Connection problem"
        static let network = "Couldn't reach the SEC. Try again."

        static func foreignFiler(form: String) -> String {
            "This company files its annual report on Form \(form), as companies based outside the US do. "
                + "Snapshot reads Form 10-K only, for now."
        }

        /// Opening a company that is not saved while offline: the canvas's offline text.
        static func offline(companyName: String) -> EdgeState {
            EdgeState(title: Offline.title, message: Offline.message(companyName: companyName), action: .ok)
        }

        /// The state for a failed build.
        static func state(for error: BuildError, companyName: String) -> EdgeState {
            switch error {
            case .noAnnualReport:
                EdgeState(title: noAnnualReportTitle, message: noAnnualReport, action: nil)
            case .foreignFiler(let form):
                EdgeState(title: notSupportedTitle, message: foreignFiler(form: form), action: nil)
            case .unsupportedFiler:
                EdgeState(title: notSupportedTitle, message: unsupportedFiler, action: nil)
            case .numbersNotReady:
                EdgeState(title: numbersNotReadyTitle, message: numbersNotReady, action: .retry)
            case .network(.offline):
                offline(companyName: companyName)
            case .network(.blocked):
                EdgeState(title: blockedTitle, message: blocked, action: .retry)
            case .network:
                EdgeState(title: networkTitle, message: network, action: .retry)
            }
        }
    }

    // MARK: - Every fixed string (for the advice-word test)

    /// Every constant string above. The tests add the outputs of the functions over every case.
    static var allConstants: [String] {
        var strings: [String] = [
            appName, retry, ok, separator,
            Company.unknownName,
            Welcome.title, Welcome.subtitle, Welcome.appleIntelligence, Welcome.getStarted,
            Tabs.search, Tabs.saved,
            Search.title, Search.prompt, Search.fieldLabel, Search.caption, Search.emptyHint, Search.noResults,
            Search.resultsHeading, Search.savedHeading, Search.savedMark, Search.loading, Search.offlineNoCache, Search.failed,
            Offline.title,
            SnapshotScreen.offlineBadge, SnapshotScreen.overviewTitle, SnapshotScreen.businessTitle,
            SnapshotScreen.moreNumbers, SnapshotScreen.seeAllNumbers, SnapshotScreen.allNumbersTitle,
            SnapshotScreen.footerComputed, SnapshotScreen.footerAdvice, SnapshotScreen.refreshFailed,
            SnapshotScreen.refreshOffline,
            Sections.writing, Sections.aiNote, Sections.aiNoteShortened, Sections.notStatedTitle, Sections.notStatedDetail,
            Sections.openingLines, Sections.descriptionNotFound, Sections.failed, Sections.notWrittenYet,
            Numbers.better, Numbers.worse, Numbers.computedSubtitle, Numbers.basicSubtitle, Numbers.restrictedCashSubtitle,
            Numbers.notReported, Numbers.notAvailable, Numbers.computedWord, Numbers.basicWord, Numbers.anotherCurrency,
            Detail.sourceHeading, Detail.reportLabel, Detail.periodLabel, Detail.exactValueLabel,
            Detail.restrictedCash, Detail.basicEPS, Detail.historyBreak, Detail.notAvailableSlot,
            ChartAxis.fiscalYear,
            Saved.title, Saved.emptyTitle, Saved.emptyMessage, Saved.emptyAction, Saved.delete,
            Edge.noAnnualReportTitle, Edge.noAnnualReport, Edge.notSupportedTitle, Edge.unsupportedFiler,
            Edge.numbersNotReadyTitle, Edge.numbersNotReady, Edge.blockedTitle, Edge.blocked, Edge.networkTitle, Edge.network,
        ]
        strings += [Change.pointsSuffix, Change.from] + Spoken.all
        for feature in Welcome.features { strings += [feature.title, feature.detail] }
        return strings
    }
}
