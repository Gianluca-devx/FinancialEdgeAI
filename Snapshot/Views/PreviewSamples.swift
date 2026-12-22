//
//  PreviewSamples.swift
//  Snapshot
//
//  Made-up companies for the previews and the render test of the snapshot, the number detail and All numbers: the
//  canvas's fictional Northvale Instruments and Quillon Health. Every name, ticker, CIK, accession and number here is
//  invented; none is a real company or a real reported number. No preview touches the network.
//

#if DEBUG
import Foundation

nonisolated enum PreviewSamples {

    // MARK: - Dates and the filing

    /// A UTC calendar day ("2026-02-24").
    static func date(_ string: String) -> Date {
        SECDate.parse(string) ?? Date(timeIntervalSince1970: 0)
    }

    static let fiscalYear = 2025
    static let northvaleCIK = 9_900_101
    static let quillonCIK = 9_900_102

    static let accession = "0009900101-26-000004"
    /// A made-up amendment, so one detail shows "Revised in Form 10-K/A filed Mar 3, 2026".
    static let amendmentAccession = "0009900101-26-000009"
    static let periodStart = date("2024-09-29")
    static let periodEnd = date("2025-09-27")
    static let filed = date("2026-02-24")

    static let filing = AnnualFiling(form: "10-K", accession: accession, filingDate: filed, reportDate: periodEnd,
                                     primaryDocument: "nvli-20250927.htm", isXBRL: true)

    /// A whole second, as the store round-trips it.
    static let savedAt = Date(timeIntervalSince1970: 1_797_400_000)

    // MARK: - Building metrics

    static func source(_ tag: String, instant: Bool = false, accession: String = accession, form: String = "10-K",
                       filed: Date = filed) -> MetricSource {
        MetricSource(tags: [tag], accession: accession, form: form, filed: filed,
                     periodStart: instant ? nil : periodStart, periodEnd: periodEnd)
    }

    /// Points keyed by fiscal year, oldest first.
    static func history(_ values: [Int: Double]) -> [AnnualPoint] {
        values.keys.sorted().map { year in
            AnnualPoint(fiscalYear: year, periodEnd: date("\(year)-09-27"), value: values[year] ?? 0)
        }
    }

    /// The current and prior points, when there is no longer history.
    private static func points(_ current: Double?, _ previous: Double?) -> [Int: Double] {
        var points: [Int: Double] = [:]
        if let current { points[fiscalYear] = current }
        if let previous { points[fiscalYear - 1] = previous }
        return points
    }

    static func reported(_ key: MetricKey, _ current: Double?, _ previous: Double?, tag: String,
                         instant: Bool = false, missing: MissingReason = .notInFiling, isBasicEPS: Bool = false,
                         includesRestrictedCash: Bool = false, source: MetricSource? = nil,
                         history: [Int: Double]? = nil, historyBroken: Bool = false) -> MetricResult {
        MetricResult(
            key: key, current: current, previous: previous, missing: current == nil ? missing : nil,
            previousMissing: current != nil && previous == nil ? .notInFiling : nil, isComputed: false,
            isBasicEPS: isBasicEPS, includesRestrictedCash: includesRestrictedCash,
            source: current == nil ? nil : (source ?? self.source(tag, instant: instant)),
            history: self.history(history ?? points(current, previous)), historyBroken: historyBroken)
    }

    static func computed(_ key: MetricKey, _ current: Double?, _ previous: Double?, missing: MissingReason? = nil,
                         history: [Int: Double]? = nil, historyBroken: Bool = false) -> MetricResult {
        MetricResult(
            key: key, current: current, previous: previous,
            missing: current == nil ? (missing ?? .inputMissing(key.inputs)) : nil,
            previousMissing: current != nil && previous == nil ? .inputMissing(key.inputs) : nil, isComputed: true,
            isBasicEPS: false, includesRestrictedCash: false, source: nil,
            history: self.history(history ?? points(current, previous)), historyBroken: historyBroken)
    }

    // MARK: - Northvale Instruments (NVLI), all 18 metrics

    /// The key cards show every tone: revenue, net income, EPS and debt to equity better; current ratio worse; free
    /// cash flow a change that rounds to zero. Operating income and operating margin have no prior year; interest
    /// expense is missing, so interest coverage is missing too. Revenue has 5 years, net income a negative year, EPS a
    /// history break, operating cash flow a missing middle year, and equity comes from a made-up amendment.
    static let northvaleMetrics: [MetricResult] = [
        reported(.revenue, 4_210_000_000, 3_859_000_000, tag: "Revenues",
                 history: [2021: 3_120_000_000, 2022: 3_410_000_000, 2023: 3_580_000_000, 2024: 3_859_000_000,
                           2025: 4_210_000_000]),
        reported(.operatingIncome, 589_400_000, nil, tag: "OperatingIncomeLoss"),
        reported(.netIncome, 421_000_000, 360_800_000, tag: "NetIncomeLoss",
                 history: [2021: -45_000_000, 2022: 120_000_000, 2023: 250_000_000, 2024: 360_800_000,
                           2025: 421_000_000]),
        reported(.epsDiluted, 2.66, 2.27, tag: "EarningsPerShareDiluted",
                 history: [2023: 1.98, 2024: 2.27, 2025: 2.66], historyBroken: true),
        reported(.operatingCashFlow, 680_000_000, 680_200_000, tag: "NetCashProvidedByUsedInOperatingActivities",
                 history: [2021: 510_000_000, 2022: 560_000_000, 2024: 680_200_000, 2025: 680_000_000]),
        // Stored as a magnitude, as MetricEngine stores capital spending and interest expense.
        reported(.capitalSpending, 210_000_000, 190_000_000, tag: "PaymentsToAcquirePropertyPlantAndEquipment",
                 history: [2023: 170_000_000, 2024: 190_000_000, 2025: 210_000_000]),
        reported(.interestExpense, nil, nil, tag: "InterestExpense"),
        reported(.cash, 520_000_000, 504_000_000,
                 tag: "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents", instant: true,
                 includesRestrictedCash: true),
        reported(.currentAssets, 1_660_000_000, 1_566_000_000, tag: "AssetsCurrent", instant: true),
        reported(.currentLiabilities, 1_000_000_000, 900_000_000, tag: "LiabilitiesCurrent", instant: true),
        reported(.shareholdersEquity, 2_500_000_000, 2_200_000_000, tag: "StockholdersEquity", instant: true,
                 source: source("StockholdersEquity", instant: true, accession: amendmentAccession, form: "10-K/A",
                                filed: date("2026-03-03"))),
        reported(.totalDebt, 1_000_000_000, 1_078_000_000, tag: "LongTermDebt", instant: true),
        computed(.freeCashFlow, 470_000_000, 470_200_000),
        computed(.operatingMargin, 14.0, nil),
        computed(.netMargin, 10.0, 9.35),
        computed(.debtToEquity, 0.40, 0.49),
        computed(.currentRatio, 1.66, 1.74),
        computed(.interestCoverage, nil, nil, missing: .inputMissing([.interestExpense])),
    ]

    // MARK: - The two texts

    static let overviewText = "Northvale Instruments makes sensors, test equipment and monitoring software that check "
        + "that machines, pipelines and power grids work safely. It is based in Ohio and employs about 9,800 people. "
        + "Most of its revenue comes from industrial customers in North America and Europe."

    static let businessText = "Northvale has two segments. Measurement Systems provides sensors, gauges and test "
        + "equipment to factories, utilities and energy companies. Software & Services offers monitoring software by "
        + "subscription, plus repair and calibration contracts, which bring recurring revenue."

    static let openingLinesText = "Northvale Instruments designs and manufactures sensing and test equipment for "
        + "industrial customers. Its products measure pressure, vibration and temperature in plants and power grids."

    /// Every state a text card can be in, with the availability and running flag that produce it.
    nonisolated enum TextState: String, CaseIterable, Sendable {
        case written, shortened, notStated, openingLines, waiting, descriptionNotFound, failed, notWrittenRunning,
             notWrittenIdle

        var texts: CompanyTexts {
            switch self {
            case .written:
                CompanyTexts(overview: .written(overviewText, shortened: false),
                             business: .written(businessText, shortened: false))
            case .shortened:
                CompanyTexts(overview: .written(overviewText, shortened: false),
                             business: .written(businessText, shortened: true))
            case .notStated:
                CompanyTexts(overview: .written(overviewText, shortened: false), business: .notStated)
            case .openingLines:
                CompanyTexts(overview: .openingLines(openingLinesText), business: .waitingForAppleIntelligence)
            case .waiting:
                CompanyTexts(overview: .waitingForAppleIntelligence, business: .waitingForAppleIntelligence)
            case .descriptionNotFound:
                CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound)
            case .failed:
                CompanyTexts(overview: .failed, business: .failed)
            case .notWrittenRunning, .notWrittenIdle:
                .pending
            }
        }

        var availability: WriterAvailability {
            switch self {
            case .openingLines: .unavailable(.appleIntelligenceNotEnabled)
            case .waiting: .unavailable(.deviceNotEligible)
            default: .available
            }
        }

        var isRunning: Bool { self == .notWrittenRunning }
    }

    // MARK: - Snapshots

    static func northvale(texts: CompanyTexts = TextState.shortened.texts,
                          metrics: [MetricResult] = northvaleMetrics) -> CompanySnapshot {
        CompanySnapshot(schemaVersion: CompanySnapshot.currentSchemaVersion, cik: northvaleCIK,
                        name: "Northvale Instruments", tickers: ["NVLI"], exchange: "Nasdaq",
                        industry: "Industrial instruments", fiscalYear: fiscalYear, filing: filing, metrics: metrics,
                        businessText: nil, texts: texts, savedAt: savedAt)
    }

    /// The snapshot while it loads: the numbers are ready, the texts are not written yet.
    static let loading = northvale(texts: .pending)

    /// A small made-up company with missing numbers: revenue with no prior year, net income in another currency,
    /// basic EPS from a loss, free cash flow missing an input, a negative equity and a zero divisor.
    static let quillonMetrics: [MetricResult] = [
        reported(.revenue, 48_200_000, nil, tag: "Revenues"),
        reported(.netIncome, nil, nil, tag: "NetIncomeLoss", missing: .otherCurrency("CAD")),
        reported(.epsDiluted, 0.35, -0.12, tag: "EarningsPerShareBasic", isBasicEPS: true),
        reported(.operatingCashFlow, 6_100_000, 4_900_000, tag: "NetCashProvidedByUsedInOperatingActivities"),
        reported(.capitalSpending, nil, nil, tag: "PaymentsToAcquirePropertyPlantAndEquipment"),
        reported(.cash, 12_400_000, 9_800_000, tag: "CashAndCashEquivalentsAtCarryingValue", instant: true),
        computed(.freeCashFlow, nil, nil, missing: .inputMissing([.capitalSpending])),
        computed(.debtToEquity, nil, nil, missing: .negativeEquity),
        computed(.currentRatio, nil, nil, missing: .divisorZero(.currentLiabilities)),
    ]

    /// Northvale with a long made-up name, for the header at large text sizes.
    static let longNameDisplay = SnapshotPresenter.display(
        for: CompanySnapshot(schemaVersion: CompanySnapshot.currentSchemaVersion, cik: northvaleCIK,
                             name: "Northvale Instrumentation Laboratories", tickers: ["NVLI"], exchange: "Nasdaq",
                             industry: "Industrial instruments", fiscalYear: fiscalYear, filing: filing,
                             metrics: northvaleMetrics, businessText: nil, texts: TextState.written.texts,
                             savedAt: savedAt),
        isSaved: true, availability: .available, isRunning: false, isOnline: true)

    static let quillonOpeningLines = "Quillon Health develops home test kits for people with chronic conditions. "
        + "Its kits are available in pharmacies and online in the United States."

    static let quillon = CompanySnapshot(
        schemaVersion: CompanySnapshot.currentSchemaVersion, cik: quillonCIK, name: "Quillon Health",
        tickers: ["QLHC"], exchange: "Nasdaq", industry: "Medical devices", fiscalYear: fiscalYear,
        filing: AnnualFiling(form: "10-K", accession: "0009900102-26-000002", filingDate: date("2026-03-12"),
                             reportDate: date("2025-12-31"), primaryDocument: "qlhc-20251231.htm", isXBRL: true),
        metrics: quillonMetrics, businessText: nil,
        texts: CompanyTexts(overview: .openingLines(quillonOpeningLines), business: .notStated),
        savedAt: savedAt)

    // MARK: - Displays, built with the real presenters

    static func display(_ state: TextState = .shortened, isSaved: Bool = true) -> SnapshotDisplay {
        SnapshotPresenter.display(for: northvale(texts: state.texts), isSaved: isSaved,
                                  availability: state.availability, isRunning: state.isRunning, isOnline: true)
    }

    /// The loading snapshot: numbers shown, both texts "Writing…", not saved yet.
    static let loadingDisplay = SnapshotPresenter.display(for: loading, isSaved: false, availability: .available,
                                                          isRunning: true, isOnline: true)

    static let loadingStage = Copy.SnapshotScreen.stage(.readingDescription)

    static let quillonDisplay = SnapshotPresenter.display(for: quillon, isSaved: true,
                                                          availability: .unavailable(.appleIntelligenceNotEnabled),
                                                          isRunning: false, isOnline: false)

    /// The card for one text state.
    static func sectionCard(_ state: TextState, section: SectionLength.Section) -> SectionCardDisplay {
        let texts = state.texts
        return SectionPresenter.card(section == .overview ? texts.overview : texts.business, section: section,
                                     availability: state.availability, isRunning: state.isRunning, isOnline: true)
    }

    static func detail(_ key: MetricKey, in snapshot: CompanySnapshot = northvale()) -> MetricDetailDisplay {
        SnapshotPresenter.detail(key, in: snapshot)
    }

    static let northvaleKeyCards = SnapshotPresenter.keyCards(for: northvale())
    static let quillonKeyCards = SnapshotPresenter.keyCards(for: quillon)

    static func card(_ key: MetricKey, in snapshot: CompanySnapshot = northvale()) -> MetricCardDisplay {
        MetricPresenter.card(MetricPresenter.result(key, in: snapshot.metrics), fiscalYear: snapshot.fiscalYear,
                             metrics: snapshot.metrics)
    }

    static func row(_ key: MetricKey, in snapshot: CompanySnapshot = northvale()) -> MetricRowDisplay {
        MetricPresenter.row(MetricPresenter.result(key, in: snapshot.metrics), fiscalYear: snapshot.fiscalYear)
    }

    static let allNumbers = SnapshotPresenter.allNumbers(for: northvale())
    static let quillonAllNumbers = SnapshotPresenter.allNumbers(for: quillon)
}
#endif
