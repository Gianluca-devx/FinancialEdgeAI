//
//  MetricEngineTests.swift
//  SnapshotTests
//
//  The reading rules of spec D3 and the reported metrics of D4 (Tests > MetricEngine). Every filer, accession and
//  number is made up; the facts are built in Swift in the companyfacts shape (MetricFixturesTests.swift).
//

import Foundation
@testable import Snapshot
import Testing

/// The latest 10-K (fy 2025) and the four before it, each filed Feb 24 of the next year.
private let a = TestFiling.tenK(2025)
private let b = TestFiling.tenK(2024)
private let c = TestFiling.tenK(2023)
private let d = TestFiling.tenK(2022)
private let e = TestFiling.tenK(2021)

private let revenue = "Revenues"
private let netIncome = "NetIncomeLoss"
private let diluted = "EarningsPerShareDiluted"
private let basic = "EarningsPerShareBasic"
private let perShare = "USD/shares"

// MARK: - Rule 4, periods

@Suite("MetricEngine: periods (rule 4)")
struct MetricEnginePeriodsTests {

    @Test("Current, prior and history: five years linked across filings, oldest first")
    func currentPriorAndHistory() {
        var facts = FactsBuilder()
        facts.history(revenue, [2020: 300, 2021: 320, 2022: 350, 2023: 380, 2024: 410, 2025: 450])
        let result = Northvale.metric(.revenue, facts)

        #expect(result.current == 450)
        #expect(result.previous == 410)
        #expect(result.missing == nil)
        #expect(result.previousMissing == nil)
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [320, 350, 380, 410, 450])
        #expect(result.history.map(\.periodEnd) == (2021...2025).map { secDay("\($0)-12-31") })
        #expect(!result.historyBroken)
        #expect(result.source == MetricSource(tags: [revenue], accession: a.accession, form: "10-K",
                                              filed: secDay("2026-02-24"), periodStart: secDay("2025-01-01"),
                                              periodEnd: secDay("2025-12-31")))
    }

    @Test("The current period is within ±3 days of the report date: ±3 kept, ±4 not",
          arguments: [(-3, true), (3, true), (-4, false), (4, false)])
    func currentWindow(offset: Int, kept: Bool) {
        var facts = FactsBuilder()
        facts.add(revenue, a.year(secDay(Northvale.reportDate, plus: offset), 500))
        let result = Northvale.metric(.revenue, facts)
        if kept {
            #expect(result.current == 500)
            #expect(result.missing == nil)
        } else {
            #expect(result.current == nil)
            #expect(result.missing == .notInFiling)
            #expect(result.history.isEmpty)
        }
    }

    /// Period k's window is ±8 days around E0 − k × 365.2425 days: the farthest calendar day inside on each side,
    /// and the nearest outside.
    @Test("Periods 1 to 4 are within ±8 days of E0 − k × 365.2425 days",
          arguments: [
            (1, 373, true), (1, 374, false), (1, 358, true), (1, 357, false),
            (2, 738, true), (2, 739, false), (2, 723, true), (2, 722, false),
            (3, 1103, true), (3, 1104, false), (3, 1088, true), (3, 1087, false),
            (4, 1468, true), (4, 1469, false), (4, 1453, true), (4, 1452, false),
          ])
    func earlierWindows(k: Int, daysBefore: Int, kept: Bool) {
        var facts = FactsBuilder()
        // One filing holds both values, so the link rule always holds and only the window decides.
        facts.add(revenue, a.year("2025-12-31", 500), a.year(secDay(Northvale.reportDate, plus: -daysBefore), 100))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 500)
        #expect(Northvale.years(result)[2025 - k] == (kept ? 100 : nil))
        #expect(result.history.count == (kept ? 2 : 1))
    }

    @Test("Two distinct ends in one window: the one closest to its target wins, even if filed earlier")
    func closestEndWins() {
        let amendment = TestFiling.tenK(2025, form: "10-K/A", sequence: 20, filed: "2026-06-01")
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500), a.year("2024-12-31", 450),
                  amendment.year(secDay("2025-12-31", plus: -371), 999))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.previous == 450)
        #expect(result.history.map(\.periodEnd) == [secDay("2024-12-31"), secDay("2025-12-31")])
    }
}

// MARK: - Fiscal years and labels (rule 8)

@Suite("MetricEngine: fiscal years and labels (rule 8)")
struct MetricEngineYearsTests {

    /// A 10-K for `fy` filed in November, as a September filer's would be.
    private static func septemberFiling(_ fy: Int) -> TestFiling {
        TestFiling(accession: String(format: "0009900202-%02d-000005", fy % 100), fy: fy, form: "10-K",
                   filed: secDay("\(fy)-11-07"))
    }

    @Test("52 and 53-week years: 363 and 370-day durations and drifting year ends all count")
    func weekYears() {
        // Fiscal years ending on the last Saturday of September; 2023 has 53 weeks.
        let years: [(fy: Int, start: String, end: String, value: Double)] = [
            (2020, "2019-09-29", "2020-09-26", 200), (2021, "2020-09-27", "2021-09-25", 210),
            (2022, "2021-09-26", "2022-09-24", 220), (2023, "2022-09-25", "2023-09-30", 240),
            (2024, "2023-10-01", "2024-09-28", 250), (2025, "2024-09-29", "2025-09-27", 260),
        ]
        var facts = FactsBuilder()
        for (index, year) in years.enumerated() {
            let filing = Self.septemberFiling(year.fy)
            if index > 0 {
                let prior = years[index - 1]
                facts.add(revenue, filing.duration(from: prior.start, to: prior.end, prior.value))
            }
            facts.add(revenue, filing.duration(from: year.start, to: year.end, year.value))
        }
        let latest = Self.septemberFiling(2025)
        let report = Northvale.report(facts, filing: latest, reportDate: "2025-09-27")
        let result = Northvale.metric(.revenue, in: report)

        #expect(report.fiscalYear == 2025)
        #expect(result.current == 260)
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [210, 220, 240, 250, 260])
        #expect(result.history.map(\.periodEnd) == ["2021-09-25", "2022-09-24", "2023-09-30", "2024-09-28",
                                                    "2025-09-27"].map { secDay($0) })
        #expect(!result.historyBroken)
    }

    @Test("A year ending in early January keeps the filing's fiscal year, not the calendar year of its end")
    func earlyJanuaryYearEnd() {
        // Fiscal years ending on the Saturday closest to Dec 31; fiscal 2025 ends Jan 3, 2026 (53 weeks).
        let years: [(fy: Int, start: String, end: String, value: Double)] = [
            (2021, "2021-01-03", "2022-01-01", 610), (2022, "2022-01-02", "2022-12-31", 640),
            (2023, "2023-01-01", "2023-12-30", 660), (2024, "2023-12-31", "2024-12-28", 700),
            (2025, "2024-12-29", "2026-01-03", 750),
        ]
        var facts = FactsBuilder()
        for (index, year) in years.enumerated() {
            let filing = TestFiling.tenK(year.fy, filed: "\(year.fy + 1)-03-01")
            if index > 0 {
                let prior = years[index - 1]
                facts.add(revenue, filing.duration(from: prior.start, to: prior.end, prior.value))
            }
            facts.add(revenue, filing.duration(from: year.start, to: year.end, year.value))
        }
        let latest = TestFiling.tenK(2025, filed: "2026-03-01")
        let report = Northvale.report(facts, filing: latest, reportDate: "2026-01-03")
        let result = Northvale.metric(.revenue, in: report)

        #expect(report.fiscalYear == 2025)
        #expect(result.current == 750)
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [610, 640, 660, 700, 750])
        #expect(result.history.first?.periodEnd == secDay("2022-01-01"))
    }

    @Test("A missing middle year leaves a gap; the next year found links to the nearest kept one")
    func missingMiddleYear() {
        var facts = FactsBuilder()
        // The 2024 10-K's three-year statement has no tagged 2023 column, and no filing tags 2023.
        facts.add(revenue, a.year("2025-12-31", 500), a.year("2024-12-31", 450),
                  b.year("2024-12-31", 450), b.year("2022-12-31", 380),
                  d.year("2022-12-31", 380), d.year("2021-12-31", 350))
        let result = Northvale.metric(.revenue, facts)

        #expect(result.previous == 450)
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2024, 2025])
        #expect(result.history.map(\.value) == [350, 380, 450, 500])
        #expect(!result.historyBroken)
    }

    @Test("Labels count back from the filing's fy, never from an entry's own fy (comparatives carry the filing's)")
    func labelsFromFilingFY() {
        // A retailer: fiscal 2025 ends Jan 31, 2026, and its filing says fy 2025.
        func value(_ fy: Int) -> Double { Double(1000 + 10 * (fy - 2000)) }  // fiscal 2025: 1,250
        var facts = FactsBuilder()
        for fy in 2021...2025 {
            let filing = TestFiling.tenK(fy, filed: "\(fy + 1)-03-20")
            facts.add(revenue, filing.year("\(fy)-01-31", value(fy - 1)), filing.year("\(fy + 1)-01-31", value(fy)))
        }
        let latest = TestFiling.tenK(2025, filed: "2026-03-20")
        let report = Northvale.report(facts, filing: latest, reportDate: "2026-01-31")
        let result = Northvale.metric(.revenue, in: report)

        #expect(report.fiscalYear == 2025)
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [1210, 1220, 1230, 1240, 1250])
        // The prior year's entry is the 2025 filing's comparative: its own fy is 2025, its label 2024.
        let prior = facts.facts.usGaap[revenue]?["USD"]?.first { $0.accession == latest.accession && $0.value == 1240 }
        #expect(prior?.fiscalYear == 2025)
        #expect(result.history.first { $0.value == 1240 }?.fiscalYear == 2024)
    }

    @Test("The label is the most common fy among the filing's entries")
    func mostCommonFY() {
        var facts = FactsBuilder()
        facts.history(revenue, [2024: 410, 2025: 450])
        facts.add("AssetsCurrent", a.withFY(2024).instant("2025-12-31", 90))  // one stray fy
        #expect(Northvale.report(facts).fiscalYear == 2025)
    }

    @Test("With no fy on the filing's entries, the label is the UTC year of the report date (2023-01-01 → 2023)")
    func labelFallback() {
        let filing = TestFiling.tenK(2022, filed: "2023-03-01").withFY(nil)
        var facts = FactsBuilder()
        facts.add(revenue, filing.year("2022-01-01", 70), filing.year("2023-01-01", 80))
        let report = Northvale.report(facts, filing: filing, reportDate: "2023-01-01")
        #expect(report.fiscalYear == 2023)
        #expect(Northvale.metric(.revenue, in: report).history.map(\.fiscalYear) == [2022, 2023])
    }
}

// MARK: - Rule 1, forms

@Suite("MetricEngine: forms (rule 1)")
struct MetricEngineFormsTests {

    @Test("An annual-length entry from a 10-Q, 8-K or S-1 is ignored, even when filed later",
          arguments: ["10-Q", "8-K", "S-1"])
    func otherFormsIgnored(form: String) {
        let other = TestFiling(accession: "0009900201-26-000030", fy: 2025, form: form, filed: secDay("2026-05-01"))
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500), a.year("2024-12-31", 450),
                  other.year("2025-12-31", 999), other.year("2024-12-31", 888))
        facts.add("AssetsCurrent", a.instant("2025-12-31", 90), other.instant("2025-12-31", 99))
        let report = Northvale.report(facts)
        let result = Northvale.metric(.revenue, in: report)
        #expect(result.current == 500)
        #expect(result.previous == 450)
        #expect(result.source?.accession == a.accession)
        #expect(report.metrics.first { $0.key == .currentAssets }?.current == 90)
    }

    @Test("A metric found only in another form is not in the filing", arguments: ["10-Q", "8-K", "S-1"])
    func otherFormOnly(form: String) {
        let other = TestFiling(accession: "0009900201-26-000030", fy: 2025, form: form, filed: secDay("2026-05-01"))
        var facts = FactsBuilder()
        facts.add(revenue, other.year("2025-12-31", 999))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == nil)
        #expect(result.missing == .notInFiling)
    }

    @Test("10-K/A, 10-KT and 10-KT/A count: a later one restates the value", arguments: ["10-K/A", "10-KT", "10-KT/A"])
    func annualForms(form: String) {
        let later = TestFiling.tenK(2025, form: form, sequence: 20, filed: "2026-04-15")
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500), later.year("2025-12-31", 510))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 510)
        #expect(result.source?.form == form)
        #expect(result.source?.accession == later.accession)
    }
}

// MARK: - Rule 2, kinds

@Suite("MetricEngine: kinds (rule 2)")
struct MetricEngineKindsTests {

    @Test("A quarter-long entry is ignored, even in a later 10-K/A ending on the report date")
    func quarterIgnored() {
        let amendment = TestFiling.tenK(2025, form: "10-K/A", sequence: 20, filed: "2026-05-01")
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500), amendment.duration("2025-12-31", days: 91, 130))
        #expect(Northvale.metric(.revenue, facts).current == 500)
    }

    @Test("A duration counts from 350 to 380 days", arguments: [(349, false), (350, true), (380, true), (381, false)])
    func durationBounds(days: Int, kept: Bool) {
        var facts = FactsBuilder()
        facts.add(revenue, a.duration("2025-12-31", days: days, 500))
        #expect(Northvale.metric(.revenue, facts).current == (kept ? 500 : nil))
    }

    @Test("Instant metrics use entries with no start; duration metrics ignore instants")
    func instants() {
        let amendment = TestFiling.tenK(2025, form: "10-K/A", sequence: 20, filed: "2026-05-01")
        var facts = FactsBuilder()
        facts.add("AssetsCurrent", a.instant("2025-12-31", 90), amendment.year("2025-12-31", 99))
        facts.add(revenue, a.year("2025-12-31", 500), amendment.instant("2025-12-31", 999))
        facts.add("OperatingIncomeLoss", a.instant("2025-12-31", 77))
        let report = Northvale.report(facts)
        #expect(report.metrics.first { $0.key == .currentAssets }?.current == 90)
        #expect(report.metrics.first { $0.key == .revenue }?.current == 500)
        #expect(report.metrics.first { $0.key == .operatingIncome }?.missing == .notInFiling)
    }
}

// MARK: - Rule 3, units

@Suite("MetricEngine: units (rule 3)")
struct MetricEngineUnitsTests {

    @Test("A CAD-only metric gives otherCurrency(CAD)")
    func cadOnly() {
        var facts = FactsBuilder()
        facts.add(revenue, unit: "CAD", a.year("2025-12-31", 500))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == nil)
        #expect(result.missing == .otherCurrency("CAD"))
        #expect(result.history.isEmpty)
    }

    @Test("EPS in CAD/shares only gives otherCurrency(CAD)")
    func cadPerShare() {
        var facts = FactsBuilder()
        facts.add(diluted, unit: "CAD/shares", a.year("2025-12-31", 1.25))
        #expect(Northvale.metric(.epsDiluted, facts).missing == .otherCurrency("CAD"))
    }

    @Test("A USD entry under a later tag wins over another currency under an earlier one")
    func usdWins() {
        var facts = FactsBuilder()
        facts.add(revenue, unit: "CAD", a.year("2025-12-31", 640))
        facts.add("RevenueFromContractWithCustomerExcludingAssessedTax", a.year("2025-12-31", 500))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 500)
        #expect(result.missing == nil)
    }

    @Test("otherCurrency needs an entry that passes rules 1, 2 and 4", arguments: ["10-Q form", "quarter", "prior year"])
    func otherCurrencyNeedsQualifyingEntry(failing: String) {
        let quarterly = TestFiling(accession: "0009900201-26-000030", fy: 2025, form: "10-Q",
                                   filed: secDay("2026-05-01"))
        let entry = switch failing {
        case "10-Q form": quarterly.year("2025-12-31", 640)
        case "quarter": a.duration("2025-12-31", days: 91, 160)
        default: a.year("2024-12-31", 600)
        }
        var facts = FactsBuilder()
        facts.add(revenue, unit: "CAD", entry)
        #expect(Northvale.metric(.revenue, facts).missing == .notInFiling)
    }

    @Test("Units that are not currencies are ignored", arguments: ["pure", "shares", "usd", "USDollars", "EUR/shares"])
    func nonCurrencyUnits(unit: String) {
        var facts = FactsBuilder()
        facts.add(revenue, unit: unit, a.year("2025-12-31", 500))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == nil)
        #expect(result.missing == .notInFiling)
    }
}

// MARK: - Rule 5, the tag per period

@Suite("MetricEngine: the tag per period (rule 5)")
struct MetricEngineTagsTests {

    @Test("The current period tries the chain in order")
    func currentChainOrder() {
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500))
        facts.add("RevenueFromContractWithCustomerExcludingAssessedTax", a.year("2025-12-31", 490))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 500)
        #expect(result.source?.tags == [revenue])
    }

    @Test("A chain switching tags across years (the live case): each period finds its tag")
    func liveTagSwitch() {
        let old = "InterestExpense", new = "InterestExpenseNonoperating"
        var facts = FactsBuilder()
        facts.add(old, d.year("2021-12-31", 25), d.year("2022-12-31", 28),
                  c.year("2022-12-31", 28), c.year("2023-12-31", 30))
        facts.add(new, b.year("2023-12-31", 30), b.year("2024-12-31", 35),
                  a.year("2024-12-31", 35), a.year("2025-12-31", 40))
        let result = Northvale.metric(.interestExpense, facts)

        #expect(result.current == 40)
        #expect(result.source?.tags == [new])
        #expect(result.history.map(\.fiscalYear) == [2021, 2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [25, 28, 30, 35, 40])
        #expect(!result.historyBroken)
    }

    @Test("For the prior year the current value's tag comes first: the restated comparative wins")
    func restatedComparativeWins() {
        var facts = FactsBuilder()
        facts.add(revenue, b.year("2023-12-31", 400), b.year("2024-12-31", 440))
        facts.add("RevenueFromContractWithCustomerExcludingAssessedTax",
                  a.year("2024-12-31", 450), a.year("2025-12-31", 500))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 500)
        #expect(result.previous == 450)
        #expect(Northvale.years(result)[2024] == 450)
    }

    @Test("EPS kinds are not mixed: a diluted history never takes basic values")
    func epsKindsNotMixed() {
        var facts = FactsBuilder()
        facts.add(diluted, unit: perShare, a.year("2024-12-31", 1.90), a.year("2025-12-31", 2.10))
        facts.history(basic, [2021: 1.40, 2022: 1.55, 2023: 1.70, 2024: 1.90, 2025: 2.15], unit: perShare)
        let result = Northvale.metric(.epsDiluted, facts)

        #expect(result.current == 2.10)
        #expect(!result.isBasicEPS)
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
        #expect(result.history.map(\.value) == [1.90, 2.10])
        #expect(!result.historyBroken)
    }

    @Test("The diluted kind includes EarningsPerShareBasicAndDiluted for older years")
    func dilutedKindIncludesBasicAndDiluted() {
        let both = "EarningsPerShareBasicAndDiluted"
        var facts = FactsBuilder()
        facts.add(diluted, unit: perShare, a.year("2024-12-31", 1.90), a.year("2025-12-31", 2.10))
        facts.add(both, unit: perShare, c.year("2022-12-31", 1.55), c.year("2023-12-31", 1.70),
                  b.year("2023-12-31", 1.70), b.year("2024-12-31", 1.90))
        let result = Northvale.metric(.epsDiluted, facts)
        #expect(result.history.map(\.fiscalYear) == [2022, 2023, 2024, 2025])
        #expect(result.history.map(\.value) == [1.55, 1.70, 1.90, 2.10])
    }

    @Test("A basic current EPS is marked basic, and its history stays basic")
    func basicStaysBasic() {
        var facts = FactsBuilder()
        facts.add(basic, unit: perShare, a.year("2024-12-31", 1.90), a.year("2025-12-31", 2.15))
        facts.add(diluted, unit: perShare, b.year("2023-12-31", 1.70), b.year("2024-12-31", 1.90))
        let result = Northvale.metric(.epsDiluted, facts)
        #expect(result.current == 2.15)
        #expect(result.isBasicEPS)
        #expect(result.source?.tags == [basic])
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
    }
}

// MARK: - Rule 6, latest filed

@Suite("MetricEngine: latest filed wins (rule 6)")
struct MetricEngineLatestFiledTests {

    @Test("A restatement: the latest filed wins, wherever it sits in the file", arguments: [false, true])
    func restatement(restatedFirst: Bool) {
        let amendment = TestFiling.tenK(2025, form: "10-K/A", sequence: 20, filed: "2026-05-15")
        var facts = FactsBuilder()
        let original = [a.year("2024-12-31", 450), a.year("2025-12-31", 500)]
        let restated = [amendment.year("2024-12-31", 450), amendment.year("2025-12-31", 520)]
        facts.add(revenue, b.year("2024-12-31", 450))
        for entry in restatedFirst ? restated + original : original + restated { facts.add(revenue, entry) }
        let result = Northvale.metric(.revenue, facts)

        #expect(result.current == 520)
        #expect(result.previous == 450)
        #expect(result.source?.accession == amendment.accession)
        #expect(result.source?.form == "10-K/A")
        #expect(result.source?.filed == secDay("2026-05-15"))
    }

    @Test("The prior year: the later filing's restated comparative wins over the older filing's value",
          arguments: [false, true])
    func restatedPriorYear(newestFirst: Bool) {
        var facts = FactsBuilder()
        let older = b.year("2024-12-31", 440), newer = a.year("2024-12-31", 450)
        facts.add(revenue, a.year("2025-12-31", 500))
        if newestFirst { facts.add(revenue, newer, older) } else { facts.add(revenue, older, newer) }
        #expect(Northvale.metric(.revenue, facts).previous == 450)
    }

    @Test("A tie on the filed date goes to the latest 10-K's accession")
    func tieGoesToFilingAccession() {
        let sameDay = TestFiling(accession: "0009900201-26-000015", fy: 2025, form: "10-K/A", filed: a.filed)
        var facts = FactsBuilder()
        facts.add(revenue, sameDay.year("2025-12-31", 505), a.year("2025-12-31", 500))
        let result = Northvale.metric(.revenue, facts)
        #expect(result.current == 500)
        #expect(result.source?.accession == a.accession)
    }

    @Test("A tie with neither from the latest 10-K goes to the first in file order")
    func tieGoesToFirstInFile() {
        let first = TestFiling(accession: "0009900201-26-000021", fy: 2025, form: "10-K/A",
                               filed: secDay("2026-05-01"))
        let second = TestFiling(accession: "0009900201-26-000022", fy: 2025, form: "10-K/A",
                                filed: secDay("2026-05-01"))
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 500), first.year("2025-12-31", 510), second.year("2025-12-31", 515))
        #expect(Northvale.metric(.revenue, facts).current == 510)
    }
}

// MARK: - Rule 7, the history link

@Suite("MetricEngine: the history link (rule 7)")
struct MetricEngineLinkTests {

    @Test("A reverse split: older filings' unadjusted EPS breaks the history")
    func reverseSplit() {
        var facts = FactsBuilder()
        facts.add(diluted, unit: perShare,
                  d.year("2021-12-31", 0.60), d.year("2022-12-31", 0.70),
                  c.year("2022-12-31", 0.70), c.year("2023-12-31", 0.80),
                  b.year("2023-12-31", 0.80), b.year("2024-12-31", 0.95),
                  a.year("2024-12-31", 9.50), a.year("2025-12-31", 12.00))
        let result = Northvale.metric(.epsDiluted, facts)

        #expect(result.current == 12.00)
        #expect(result.previous == 9.50)
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
        #expect(result.history.map(\.value) == [9.50, 12.00])
        #expect(result.historyBroken)
    }

    @Test("A discontinued-operations restatement: years before the restated ones are dropped")
    func discontinuedOperations() {
        var facts = FactsBuilder()
        facts.add(revenue, c.year("2021-12-31", 720), c.year("2022-12-31", 780), c.year("2023-12-31", 840),
                  b.year("2022-12-31", 780), b.year("2023-12-31", 840), b.year("2024-12-31", 900),
                  a.year("2023-12-31", 650), a.year("2024-12-31", 700), a.year("2025-12-31", 800))
        let result = Northvale.metric(.revenue, facts)

        #expect(result.history.map(\.fiscalYear) == [2023, 2024, 2025])
        #expect(result.history.map(\.value) == [650, 700, 800])
        #expect(result.historyBroken)
    }

    @Test("The history stops at the first year that fails, even when an older year would link again")
    func stopsAtFirstFailure() {
        var facts = FactsBuilder()
        // 2023 comes only from the 2024 10-K, whose 2024 value (440) disagrees with the one used (450): the link
        // fails there. The latest 10-K also tags 2022, which would link again by its accession; it is not kept.
        facts.add(revenue, a.year("2025-12-31", 500), a.year("2024-12-31", 450), a.year("2022-12-31", 380),
                  b.year("2023-12-31", 400), b.year("2024-12-31", 440))
        let result = Northvale.metric(.revenue, facts)

        #expect(result.previous == 450)
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
        #expect(result.history.map(\.value) == [450, 500])
        #expect(result.historyBroken)
    }

    @Test("An older filing links when its value for the next year agrees within 0.5%",
          arguments: [(1.0, 1004.0, true), (1.0, 996.0, true), (1.0, 1006.0, false), (1.0, 994.0, false),
                      (-1.0, 1004.0, true), (-1.0, 1006.0, false)])
    func agreementWithinHalfPercent(sign: Double, olderValue: Double, kept: Bool) {
        var facts = FactsBuilder()
        facts.add(netIncome, b.year("2023-12-31", sign * 900), b.year("2024-12-31", sign * olderValue),
                  a.year("2024-12-31", sign * 1000), a.year("2025-12-31", sign * 1100))
        let result = Northvale.metric(.netIncome, facts)
        #expect(result.previous == sign * 1000)
        #expect(Northvale.years(result)[2023] == (kept ? sign * 900 : nil))
        #expect(result.historyBroken == !kept)
    }

    @Test("A zero links only to an exact zero", arguments: [(0.0, true), (0.001, false), (1.0, false)])
    func zeroNeedsExactZero(olderValue: Double, kept: Bool) {
        var facts = FactsBuilder()
        facts.add(netIncome, b.year("2023-12-31", 30), b.year("2024-12-31", olderValue),
                  a.year("2024-12-31", 0), a.year("2025-12-31", 50))
        let result = Northvale.metric(.netIncome, facts)
        #expect(result.previous == 0)
        #expect(Northvale.years(result)[2023] == (kept ? 30 : nil))
        #expect(result.historyBroken == !kept)
    }
}

// MARK: - Magnitude, special tags and the report

@Suite("MetricEngine: magnitude and special tags")
struct MetricEngineSpecialTagsTests {

    @Test("Capital spending and interest expense are magnitudes; other negative values keep their sign")
    func magnitudeSigns() {
        var facts = FactsBuilder()
        facts.history("PaymentsToAcquirePropertyPlantAndEquipment", [2023: -90, 2024: -100, 2025: -120])
        facts.history("InterestExpense", [2023: -30, 2024: -35, 2025: -40])
        facts.history(netIncome, [2023: 10, 2024: -20, 2025: -50])
        let report = Northvale.report(facts)
        let capex = report.metrics.first { $0.key == .capitalSpending }
        let interest = report.metrics.first { $0.key == .interestExpense }
        let income = report.metrics.first { $0.key == .netIncome }

        #expect(capex?.current == 120)
        #expect(capex?.previous == 100)
        #expect(capex?.history.map(\.value) == [90, 100, 120])
        #expect(interest?.current == 40)
        #expect(interest?.history.map(\.value) == [30, 35, 40])
        #expect(income?.current == -50)
        #expect(income?.previous == -20)
        #expect(income?.history.map(\.value) == [10, -20, -50])
    }

    @Test("Interest expense is read from InterestExpenseOperating, the chain's last tag")
    func interestExpenseOperating() {
        var facts = FactsBuilder()
        facts.history("InterestExpenseOperating", [2024: 14, 2025: 16])
        let result = Northvale.metric(.interestExpense, facts)
        #expect(result.current == 16)
        #expect(result.previous == 14)
        #expect(result.source?.tags == ["InterestExpenseOperating"])
    }

    @Test("Interest expense: the largest magnitude among the chain's tags wins, not the first in the chain")
    func interestLargestWins() {
        var facts = FactsBuilder()
        facts.add("InterestExpense", a.year("2025-12-31", 12))
        facts.add("InterestExpenseNonoperating", a.year("2025-12-31", 40))
        facts.add("InterestExpenseDebt", a.year("2025-12-31", 31))
        let result = Northvale.metric(.interestExpense, facts)
        #expect(result.current == 40)
        #expect(result.source?.tags == ["InterestExpenseNonoperating"])

        // Magnitudes: a negative value is compared by its size.
        var negative = FactsBuilder()
        negative.add("InterestExpense", a.year("2025-12-31", -12))
        negative.add("InterestAndDebtExpense", a.year("2025-12-31", -45))
        let sized = Northvale.metric(.interestExpense, negative)
        #expect(sized.current == 45)
        #expect(sized.source?.tags == ["InterestAndDebtExpense"])
    }

    @Test("Interest expense: the prior year also takes the largest, not the current value's tag (no rule 5)")
    func interestPriorLargest() {
        var facts = FactsBuilder()
        facts.add("InterestExpenseNonoperating", a.year("2025-12-31", 40), a.year("2024-12-31", 30))
        facts.add("InterestExpense", a.year("2025-12-31", 10), a.year("2024-12-31", 35))
        let result = Northvale.metric(.interestExpense, facts)
        #expect(result.current == 40)
        #expect(result.previous == 35)
        #expect(result.history.map(\.value) == [35, 40])
        #expect(!result.historyBroken)
    }

    @Test("Interest expense: a tie keeps the first in order (the chain for the current year, then the current tag)")
    func interestTieKeepsFirst() {
        // The current year: two tags of the same size in one filing, the chain's first is kept.
        var same = FactsBuilder()
        same.add("InterestExpenseNonoperating", a.year("2025-12-31", 40))
        same.add("InterestExpense", a.year("2025-12-31", 40))
        #expect(Northvale.metric(.interestExpense, same).source?.tags == ["InterestExpense"])

        // The prior year: the current value's tag (from the latest filing) ties with an earlier chain tag from the
        // older filing. The current tag is kept, so 2024 links by accession; the older filing's tag would not link,
        // because that filing has no value for 2025.
        var facts = FactsBuilder()
        facts.add("InterestExpenseNonoperating", a.year("2025-12-31", 40), a.year("2024-12-31", 35))
        facts.add("InterestExpense", a.year("2025-12-31", 12), b.year("2024-12-31", 35), b.year("2023-12-31", 30))
        let result = Northvale.metric(.interestExpense, facts)
        #expect(result.source?.tags == ["InterestExpenseNonoperating"])
        #expect(result.previous == 35)
        #expect(result.history.map(\.fiscalYear) == [2023, 2024, 2025])
        #expect(result.history.map(\.value) == [30, 35, 40])
        #expect(!result.historyBroken)
    }

    @Test("Interest expense: rule 7 still links the years, so a largest value that does not link stops the history")
    func interestLinkStillApplies() {
        var facts = FactsBuilder()
        facts.add("InterestExpenseNonoperating", a.year("2025-12-31", 40), a.year("2024-12-31", 35),
                  b.year("2024-12-31", 35), b.year("2023-12-31", 30))
        // The older filing's other tag is larger for 2023, but its 2024 value (20) disagrees with the 35 used.
        facts.add("InterestExpense", b.year("2024-12-31", 20), b.year("2023-12-31", 50))
        let result = Northvale.metric(.interestExpense, facts)
        #expect(result.previous == 35)
        #expect(result.history.map(\.fiscalYear) == [2024, 2025])
        #expect(result.historyBroken)
    }

    @Test("Cash prefers Cash over the total with restricted cash, and is not marked restricted")
    func cashPreferred() {
        var facts = FactsBuilder()
        facts.add(MetricCatalog.restrictedCashTag, a.instant("2025-12-31", 85))
        facts.add("Cash", a.instant("2025-12-31", 70))
        let result = Northvale.metric(.cash, facts)
        #expect(result.current == 70)
        #expect(!result.includesRestrictedCash)
        #expect(result.source?.tags == ["Cash"])

        facts.add("CashAndCashEquivalentsAtCarryingValue", a.instant("2025-12-31", 68))
        #expect(Northvale.metric(.cash, facts).current == 68)
    }

    @Test("Cash: a bank's total with federal funds sold comes after Cash and before the restricted total, unmarked")
    func cashWithFederalFunds() {
        let fedFunds = "CashCashEquivalentsAndFederalFundsSold"
        var facts = FactsBuilder()
        facts.add(MetricCatalog.restrictedCashTag, a.instant("2025-12-31", 95), a.instant("2024-12-31", 88))
        facts.add(fedFunds, a.instant("2025-12-31", 82), a.instant("2024-12-31", 77))
        let bank = Northvale.metric(.cash, facts)
        #expect(bank.current == 82)
        #expect(bank.previous == 77)
        #expect(bank.source?.tags == [fedFunds])
        #expect(!bank.includesRestrictedCash)

        // Cash, and the carrying value before it, still come first.
        facts.add("Cash", a.instant("2025-12-31", 64))
        #expect(Northvale.metric(.cash, facts).source?.tags == ["Cash"])
        facts.add("CashAndCashEquivalentsAtCarryingValue", a.instant("2025-12-31", 61))
        #expect(Northvale.metric(.cash, facts).current == 61)
    }

    @Test("Cash from the restricted total alone is marked restricted")
    func restrictedCash() {
        var facts = FactsBuilder()
        facts.add(MetricCatalog.restrictedCashTag, a.instant("2025-12-31", 85))
        let result = Northvale.metric(.cash, facts)
        #expect(result.current == 85)
        #expect(result.includesRestrictedCash)
    }
}

@Suite("MetricEngine: total debt")
struct MetricEngineTotalDebtTests {
    private typealias Debt = MetricCatalog.TotalDebt

    private static func debt(_ build: (inout FactsBuilder) -> Void) -> MetricResult {
        var facts = FactsBuilder()
        build(&facts)
        return Northvale.metric(.totalDebt, facts)
    }

    @Test("Branch 1: the combined amount when present, with nothing added")
    func combined() {
        let result = Self.debt { facts in
            facts.history(Debt.combined, [2024: 800, 2025: 900], instant: true)
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 700))
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 100))
            facts.add(Debt.commercialPaper, a.instant("2025-12-31", 50))
        }
        #expect(result.current == 900)
        #expect(result.previous == 800)
        #expect(result.source?.tags == [Debt.combined])
    }

    @Test("Branch 2: LongTermDebt, before the noncurrent and current parts")
    func longTermDebt() {
        let result = Self.debt { facts in
            facts.history(Debt.longTermDebt, [2024: 650, 2025: 700], instant: true)
            facts.add(Debt.noncurrent, a.instant("2025-12-31", 600))
            facts.add(Debt.currentPortion, a.instant("2025-12-31", 80))
        }
        #expect(result.current == 700)
        #expect(result.previous == 650)
        #expect(result.source?.tags == [Debt.longTermDebt])
        #expect(result.source?.periodStart == nil)
        #expect(result.source?.periodEnd == secDay("2025-12-31"))
    }

    @Test("Branch 3: LongTermDebtNoncurrent plus LongTermDebtCurrent")
    func noncurrentPlusCurrent() {
        let result = Self.debt { facts in
            facts.history(Debt.noncurrent, [2024: 560, 2025: 600], instant: true)
            facts.history(Debt.currentPortion, [2024: 70, 2025: 80], instant: true)
        }
        #expect(result.current == 680)
        #expect(result.previous == 630)
        #expect(result.source?.tags == [Debt.noncurrent, Debt.currentPortion])
    }

    @Test("Branch 3 without a current part: the noncurrent part alone")
    func noncurrentAlone() {
        let result = Self.debt { facts in facts.add(Debt.noncurrent, a.instant("2025-12-31", 600)) }
        #expect(result.current == 600)
        #expect(result.source?.tags == [Debt.noncurrent])
    }

    @Test("ShortTermBorrowings is added to the long-term part")
    func shortTermAdded() {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 700))
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 100))
        }
        #expect(result.current == 800)
        #expect(result.source?.tags == [Debt.longTermDebt, Debt.shortTermBorrowings])
    }

    /// Equal → once; STB > CP → STB only; STB absent → CP; STB < CP → both.
    @Test("Commercial paper is added only when ShortTermBorrowings is absent or smaller",
          arguments: [(Optional(100.0), 100.0, 800.0), (Optional(150.0), 100.0, 850.0), (nil, 100.0, 800.0),
                      (Optional(60.0), 100.0, 860.0)])
    func commercialPaper(shortTerm: Double?, paper: Double, expected: Double) {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 700))
            if let shortTerm { facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", shortTerm)) }
            facts.add(Debt.commercialPaper, a.instant("2025-12-31", paper))
        }
        #expect(result.current == expected)
        let addsPaper = shortTerm.map { paper > $0 } ?? true
        #expect(result.source?.tags.contains(Debt.commercialPaper) == addsPaper)
        #expect(result.source?.tags.contains(Debt.shortTermBorrowings) == (shortTerm != nil))
    }

    @Test("Total debt is missing when no long-term tag has a value (a current portion alone is not one)")
    func missingWithoutLongTerm() {
        let result = Self.debt { facts in
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 100))
            facts.add(Debt.commercialPaper, a.instant("2025-12-31", 120))
            facts.add(Debt.currentPortion, a.instant("2025-12-31", 80))
            facts.add(Debt.withLeasesCurrent, a.instant("2025-12-31", 40))
        }
        #expect(result.current == nil)
        #expect(result.missing == .notInFiling)
    }

    @Test("Each component is chosen per period")
    func componentsPerPeriod() {
        let result = Self.debt { facts in
            facts.history(Debt.longTermDebt, [2024: 650, 2025: 700], instant: true)
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 100))
            facts.add(Debt.commercialPaper, a.instant("2024-12-31", 30))
        }
        #expect(result.current == 800)
        #expect(result.previous == 680)
    }

    @Test("For the prior year the composite branch of the current value comes first, before an earlier branch")
    func currentBranchFirst() {
        let result = Self.debt { facts in
            facts.history(Debt.noncurrent, [2024: 560, 2025: 600], instant: true)
            facts.history(Debt.currentPortion, [2024: 70, 2025: 80], instant: true)
            // An older filing's LongTermDebt for 2024: an earlier branch of the chain, with no current value.
            facts.add(Debt.longTermDebt, b.instant("2024-12-31", 640))
        }
        #expect(result.current == 680)
        #expect(result.previous == 630)
        #expect(result.source?.tags == [Debt.noncurrent, Debt.currentPortion])
        #expect(result.history.map(\.value) == [630, 680])
        #expect(!result.historyBroken)
    }

    @Test("The history link uses the long-term part, not the total")
    func linkUsesLongTermPart() {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, b.instant("2023-12-31", 600), b.instant("2024-12-31", 650),
                      a.instant("2024-12-31", 650), a.instant("2025-12-31", 700))
            facts.add(Debt.shortTermBorrowings, b.instant("2023-12-31", 80), b.instant("2024-12-31", 95),
                      a.instant("2024-12-31", 90), a.instant("2025-12-31", 100))
        }
        #expect(result.history.map(\.fiscalYear) == [2023, 2024, 2025])
        #expect(result.history.map(\.value) == [680, 740, 800])
        #expect(!result.historyBroken)
    }
}

/// Amendment 1: the combined total with leases, the new long-term alternatives, and a zero that moves on. Amendment 2:
/// `NotesPayable` is not one of them.
@Suite("MetricEngine: total debt, Amendment 1")
struct MetricEngineTotalDebtAmendmentTests {
    private typealias Debt = MetricCatalog.TotalDebt

    private static func debt(_ build: (inout FactsBuilder) -> Void) -> MetricResult {
        var facts = FactsBuilder()
        build(&facts)
        return Northvale.metric(.totalDebt, facts)
    }

    /// Every branch with its own made-up value, in the order of D4 as amended.
    static let ordered: [(tags: [String], value: Double)] = [
        ([Debt.combined], 910), ([Debt.combinedWithLeases], 880), ([Debt.longTermDebt], 700),
        ([Debt.noncurrent, Debt.currentPortion], 640), ([Debt.withLeasesIncludingCurrent], 620),
        ([Debt.withLeases, Debt.withLeasesCurrent], 590), ([Debt.homeLoanBankAdvances], 400),
    ]

    @Test("The branches are tried in the amended order: each one wins once the ones before it are gone",
          arguments: 0..<7)
    func amendedOrder(first: Int) {
        let result = Self.debt { facts in
            for branch in Self.ordered.dropFirst(first) {
                // A two-tag branch: its value split between the anchor and the second tag.
                let pair = branch.tags.count == 2
                facts.add(branch.tags[0], a.instant("2025-12-31", pair ? branch.value - 50 : branch.value))
                if pair { facts.add(branch.tags[1], a.instant("2025-12-31", 50)) }
            }
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 30))
        }
        let branch = Self.ordered[first]
        let combined = Debt.isCombined(branch: first)
        #expect(result.current == branch.value + (combined ? 0 : 30))
        #expect(result.source?.tags == branch.tags + (combined ? [] : [Debt.shortTermBorrowings]))
    }

    @Test("Each new alternative is read on its own, with short-term borrowings added to a long-term part",
          arguments: [Debt.combinedWithLeases, Debt.withLeasesIncludingCurrent, Debt.withLeases,
                      Debt.homeLoanBankAdvances])
    func newAlternativeAlone(tag: String) {
        let result = Self.debt { facts in
            facts.history(tag, [2024: 520, 2025: 560], instant: true)
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 40))
        }
        let combined = tag == Debt.combinedWithLeases
        #expect(result.current == (combined ? 560 : 600))
        #expect(result.previous == 520)
        #expect(result.source?.tags == (combined ? [tag] : [tag, Debt.shortTermBorrowings]))
        #expect(result.source?.accession == a.accession)
        #expect(result.history.map(\.value) == [520, combined ? 560 : 600])
    }

    @Test("NotesPayable is not read (Amendment 2): alone it leaves total debt and debt to equity missing, both years")
    func notesPayableNotRead() {
        var facts = FactsBuilder()
        facts.history("NotesPayable", [2024: 520, 2025: 560], instant: true)
        facts.history("StockholdersEquity", [2024: 2_000, 2025: 2_100], instant: true)
        let debt = Northvale.metric(.totalDebt, facts)
        #expect(debt.current == nil)
        #expect(debt.previous == nil)
        #expect(debt.missing == .notInFiling)
        #expect(debt.history.isEmpty)
        let ratio = Northvale.metric(.debtToEquity, facts)
        #expect(ratio.current == nil)
        #expect(ratio.missing == .inputMissing([.totalDebt]))

        // Beside a tag that is read, it is neither added nor preferred.
        facts.history(Debt.homeLoanBankAdvances, [2024: 90, 2025: 110], instant: true)
        #expect(Northvale.metric(.totalDebt, facts).current == 110)
        #expect(Northvale.metric(.totalDebt, facts).previous == 90)
    }

    @Test("LongTermDebtAndCapitalLeaseObligations plus its current part when present")
    func withLeasesPlusCurrent() {
        let result = Self.debt { facts in
            facts.history(Debt.withLeases, [2024: 500, 2025: 540], instant: true)
            facts.add(Debt.withLeasesCurrent, a.instant("2025-12-31", 60))
        }
        #expect(result.current == 600)
        #expect(result.previous == 500)
        #expect(result.source?.tags == [Debt.withLeases, Debt.withLeasesCurrent])
    }

    @Test("A hidden zero for the prior year moves on to the next alternative (the bank case)")
    func priorZeroMovesOn() {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 300), a.instant("2024-12-31", 0))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2024-12-31", 500))
        }
        #expect(result.current == 300)
        #expect(result.previous == 500)
        #expect(result.source?.tags == [Debt.longTermDebt])
        #expect(result.history.map(\.value) == [500, 300])
        #expect(!result.historyBroken)
    }

    @Test("A current zero moves on to the next alternative that is not zero")
    func currentZeroMovesOn() {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 0))
            facts.add(Debt.noncurrent, a.instant("2025-12-31", 0))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2025-12-31", 420))
        }
        #expect(result.current == 420)
        #expect(result.source?.tags == [Debt.homeLoanBankAdvances])
    }

    @Test("A two-tag alternative counts by its sum: a zero anchor with a current part is not a zero")
    func twoTagSum() {
        let result = Self.debt { facts in
            facts.add(Debt.noncurrent, a.instant("2025-12-31", 0))
            facts.add(Debt.currentPortion, a.instant("2025-12-31", 75))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2025-12-31", 420))
        }
        #expect(result.current == 75)
        #expect(result.source?.tags == [Debt.noncurrent, Debt.currentPortion])
    }

    @Test("The long-term part is zero only when every alternative that has a value is zero")
    func allZero() {
        let zero = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 0))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2025-12-31", 0))
        }
        #expect(zero.current == 0)
        #expect(zero.missing == nil)
        #expect(zero.source?.tags == [Debt.longTermDebt])

        // Short-term borrowings are still added to a zero long-term part.
        let shortOnly = Self.debt { facts in
            facts.add(Debt.homeLoanBankAdvances, a.instant("2025-12-31", 0))
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 90))
        }
        #expect(shortOnly.current == 90)
        #expect(shortOnly.source?.tags == [Debt.homeLoanBankAdvances, Debt.shortTermBorrowings])
    }

    @Test("A zero long-term part plus short-term borrowings still moves on: the zero is in the long-term part")
    func zeroJudgedOnLongTermPart() {
        let result = Self.debt { facts in
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 0))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2025-12-31", 250))
            facts.add(Debt.shortTermBorrowings, a.instant("2025-12-31", 90))
        }
        #expect(result.current == 340)
        #expect(result.source?.tags == [Debt.homeLoanBankAdvances, Debt.shortTermBorrowings])
    }

    @Test("Rule 3 reads the new alternatives too: one only in another currency gives otherCurrency",
          arguments: [Debt.combinedWithLeases, Debt.withLeasesIncludingCurrent, Debt.withLeases,
                      Debt.homeLoanBankAdvances])
    func newAlternativeOtherCurrency(tag: String) {
        let result = Self.debt { facts in
            facts.add(tag, unit: "CAD", a.instant("2025-12-31", 640))
        }
        #expect(result.current == nil)
        #expect(result.missing == .otherCurrency("CAD"))
    }

    @Test("A combined total counts as it is, a zero included (step 1 has no zero rule)")
    func combinedZeroCounts() {
        let result = Self.debt { facts in
            facts.add(Debt.combined, a.instant("2025-12-31", 0))
            facts.add(Debt.longTermDebt, a.instant("2025-12-31", 700))
        }
        #expect(result.current == 0)
        #expect(result.source?.tags == [Debt.combined])
    }

    @Test("For the prior year the current value's alternative comes first, and a zero there moves on in D4 order")
    func priorYearOrder() {
        // The current value's alternative has a value for 2024: it wins over an earlier alternative.
        let kept = Self.debt { facts in
            facts.add(Debt.withLeasesIncludingCurrent, a.instant("2025-12-31", 600), a.instant("2024-12-31", 550))
            facts.add(Debt.longTermDebt, b.instant("2024-12-31", 250))
        }
        #expect(kept.previous == 550)
        #expect(kept.history.map(\.value) == [550, 600])

        // Its 2024 value is zero: the order starts again from the top, and LongTermDebt wins over the advances.
        let movedOn = Self.debt { facts in
            facts.add(Debt.withLeasesIncludingCurrent, a.instant("2025-12-31", 600), a.instant("2024-12-31", 0))
            facts.add(Debt.longTermDebt, a.instant("2024-12-31", 250))
            facts.add(Debt.homeLoanBankAdvances, a.instant("2024-12-31", 330))
        }
        #expect(movedOn.previous == 250)
        #expect(movedOn.history.map(\.value) == [250, 600])
        #expect(!movedOn.historyBroken)
    }

    @Test("The history link compares the new alternative's long-term part across filings")
    func linkAcrossFilings() {
        let result = Self.debt { facts in
            facts.add(Debt.withLeasesIncludingCurrent, b.instant("2023-12-31", 480), b.instant("2024-12-31", 505),
                      a.instant("2024-12-31", 505), a.instant("2025-12-31", 530))
            facts.add(Debt.shortTermBorrowings, b.instant("2023-12-31", 20), a.instant("2024-12-31", 25),
                      a.instant("2025-12-31", 30))
        }
        #expect(result.history.map(\.fiscalYear) == [2023, 2024, 2025])
        #expect(result.history.map(\.value) == [500, 530, 560])
        #expect(!result.historyBroken)
    }
}

@Suite("MetricEngine: the report")
struct MetricEngineReportTests {

    @Test("The report lists the reported metrics, then the computed ones, in MetricKey order")
    func order() {
        var facts = FactsBuilder()
        facts.history(revenue, [2024: 410, 2025: 450])
        let report = Northvale.report(facts)
        #expect(report.metrics.map(\.key) == MetricKey.allCases)
        for result in report.metrics {
            #expect(result.isComputed == result.key.isComputed)
            if result.isComputed { #expect(result.source == nil) }
        }
    }

    @Test("A current value with no prior year: previousMissing is notInFiling; a missing current has none")
    func previousMissing() {
        var facts = FactsBuilder()
        facts.add(revenue, a.year("2025-12-31", 450))
        let report = Northvale.report(facts)
        let result = Northvale.metric(.revenue, in: report)
        #expect(result.previous == nil)
        #expect(result.previousMissing == .notInFiling)
        let missing = report.metrics.first { $0.key == .netIncome }
        #expect(missing?.missing == .notInFiling)
        #expect(missing?.previousMissing == nil)
    }

    @Test("Empty facts: every reported metric is not in the filing, every computed one lacks both inputs")
    func emptyFacts() {
        let report = Northvale.report(FactsBuilder())
        #expect(report.fiscalYear == 2025)
        for result in report.metrics {
            #expect(result.current == nil)
            #expect(result.history.isEmpty)
            #expect(result.missing == (result.isComputed ? .inputMissing(result.key.inputs) : .notInFiling))
        }
    }
}

// MARK: - The tag chains of D4

@Suite("MetricEngine: the tag chains of D4")
struct MetricEngineChainsTests {

    /// The D4 table, written out by hand: each reported metric's chain, in order.
    static let table: [MetricKey: [String]] = [
        .revenue: ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax",
                   "RevenueFromContractWithCustomerIncludingAssessedTax", "SalesRevenueNet", "SalesRevenueGoodsNet",
                   "SalesRevenueServicesNet", "RevenuesNetOfInterestExpense"],
        .operatingIncome: ["OperatingIncomeLoss"],
        .netIncome: ["NetIncomeLoss", "NetIncomeLossAvailableToCommonStockholdersBasic", "ProfitLoss"],
        .epsDiluted: ["EarningsPerShareDiluted", "EarningsPerShareBasicAndDiluted", "EarningsPerShareBasic"],
        .operatingCashFlow: ["NetCashProvidedByUsedInOperatingActivities",
                             "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations"],
        .capitalSpending: ["PaymentsToAcquirePropertyPlantAndEquipment", "PaymentsToAcquireProductiveAssets",
                           "PaymentsForCapitalImprovements", "PaymentsToAcquireOtherPropertyPlantAndEquipment",
                           "PaymentsToAcquireOilAndGasPropertyAndEquipment"],
        .interestExpense: ["InterestExpense", "InterestExpenseNonoperating", "InterestExpenseDebt",
                           "InterestAndDebtExpense", "InterestExpenseOperating"],
        .cash: ["CashAndCashEquivalentsAtCarryingValue", "Cash", "CashCashEquivalentsAndFederalFundsSold",
                "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents"],
        .currentAssets: ["AssetsCurrent"],
        .currentLiabilities: ["LiabilitiesCurrent"],
        .shareholdersEquity: ["StockholdersEquity",
                              "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"],
    ]

    /// Every (metric, tag) pair of the table.
    static let pairs: [(MetricKey, String)] = table.sorted { $0.key.rawValue < $1.key.rawValue }
        .flatMap { key, tags in tags.map { (key, $0) } }

    @Test("The catalog's chains are the D4 table, in order; total debt is a composite and computed metrics have none")
    func chainsMatchTable() {
        for key in MetricKey.allCases {
            #expect(MetricCatalog.chain(for: key) == (Self.table[key] ?? []), "\(key)")
        }
        // Amendments 1 and 2: the combined totals, then the long-term alternatives, in this order.
        #expect(MetricCatalog.TotalDebt.branches == [
            ["DebtLongtermAndShorttermCombinedAmount"], ["DebtAndCapitalLeaseObligations"],
            ["LongTermDebt"], ["LongTermDebtNoncurrent", "LongTermDebtCurrent"],
            ["LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities"],
            ["LongTermDebtAndCapitalLeaseObligations", "LongTermDebtAndCapitalLeaseObligationsCurrent"],
            ["FederalHomeLoanBankAdvancesLongTerm"],
        ])
        #expect((0..<7).map { MetricCatalog.TotalDebt.isCombined(branch: $0) }
                == [true, true, false, false, false, false, false])
        #expect(MetricCatalog.TotalDebt.shortTermBorrowings == "ShortTermBorrowings")
        #expect(MetricCatalog.TotalDebt.commercialPaper == "CommercialPaper")
        #expect(MetricCatalog.epsKind(of: "EarningsPerShareDiluted") == .diluted)
        #expect(MetricCatalog.epsKind(of: "EarningsPerShareBasicAndDiluted") == .diluted)
        #expect(MetricCatalog.epsKind(of: "EarningsPerShareBasic") == .basic)
        #expect(MetricCatalog.epsKind(of: "Revenues") == nil)
        #expect(MetricCatalog.annualForms == ["10-K", "10-K/A", "10-KT", "10-KT/A"])
    }

    @Test("Each tag of each chain is read on its own", arguments: pairs)
    func eachTagRead(key: MetricKey, tag: String) {
        let perShare = key == .epsDiluted
        let value = perShare ? 1.25 : 75.0
        let entry = key.isDuration ? a.year("2025-12-31", value) : a.instant("2025-12-31", value)
        var facts = FactsBuilder()
        facts.add(tag, unit: perShare ? "USD/shares" : "USD", entry)
        let result = Northvale.metric(key, facts)
        #expect(result.current == value)
        #expect(result.source?.tags == [tag])
        #expect(result.source?.accession == a.accession)
    }
}
