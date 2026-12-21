//
//  MetricEngine.swift
//  Snapshot
//
//  Applies the reading rules of spec D3 to every reported metric, then the computed ones (D4).
//

import Foundation

nonisolated enum MetricEngine {

    /// Every metric, reported and computed, for the filing's fiscal year, in `MetricKey.allCases` order.
    /// No value is non-finite.
    static func report(facts: CompanyFacts, filing: AnnualFiling) -> MetricReport {
        let label = fiscalYearLabel(facts: facts, filing: filing)
        let reader = FactReader(facts: facts, filing: filing)
        let reported = MetricKey.reported.map { reader.result(for: $0, fiscalYear: label) }
        let all = reported + MetricCalculator.results(from: reported)
        let ordered = MetricKey.allCases.compactMap { key in all.first { $0.key == key } }
        return MetricReport(fiscalYear: label, metrics: ordered)
    }

    /// D3 rule 8: the most common `fy` of the entries that carry the filing's accession, across every us-gaap fact
    /// (a tie goes to the later year); the UTC year of `reportDate` when there is none.
    static func fiscalYearLabel(facts: CompanyFacts, filing: AnnualFiling) -> Int {
        var counts: [Int: Int] = [:]
        for units in facts.usGaap.values {
            for entries in units.values {
                for entry in entries where entry.accession == filing.accession {
                    if let fy = entry.fiscalYear { counts[fy, default: 0] += 1 }
                }
            }
        }
        guard let best = counts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else {
            return SECDate.year(of: filing.reportDate)
        }
        return best.key
    }
}

/// The finite-value guard of spec D4: nil for an infinite or NaN value, and 0 for -0.
nonisolated enum MetricValue {
    static func finite(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return value == 0 ? 0 : value
    }
}

/// The five periods of D3 rule 4: the current one (k = 0) and up to four earlier years.
nonisolated struct ReportingPeriods: Sendable {
    /// k = 0 to 4.
    static let range = 0...4
    static let day: TimeInterval = 86_400
    static let yearInDays = 365.2425

    /// E0, the latest 10-K's `reportDate`.
    let e0: Date

    /// E0 for the current period; E0 − k × 365.2425 days for the others.
    func target(_ k: Int) -> Date {
        e0.addingTimeInterval(-Double(k) * Self.yearInDays * Self.day)
    }

    /// ±3 days for the current period, ±8 days for the others.
    func tolerance(_ k: Int) -> TimeInterval {
        (k == 0 ? 3 : 8) * Self.day
    }

    /// How far `end` is from period k's target, or nil when it falls outside the window.
    func distance(of end: Date, toPeriod k: Int) -> TimeInterval? {
        let distance = abs(end.timeIntervalSince(target(k)))
        return distance <= tolerance(k) ? distance : nil
    }
}

/// One value chosen for one period: the value as used, and the entry it comes from.
nonisolated struct PeriodReading: Sendable {
    /// The value as used (absolute for a magnitude metric; the total for total debt).
    let value: Double
    /// The value the history link rule compares: the long-term part for total debt, the value otherwise.
    let linkValue: Double
    /// The entry whose accession, form, filed date, start and end describe the value (the long-term part's for
    /// total debt).
    let anchor: FactEntry
    /// The tags the value comes from.
    let tags: [String]
    /// The index of the chain tag or total-debt branch that gave the value.
    let branch: Int
}

/// Reads the reported metrics of one filing by the rules of spec D3.
nonisolated struct FactReader: Sendable {
    let facts: CompanyFacts
    let filing: AnnualFiling
    let periods: ReportingPeriods

    init(facts: CompanyFacts, filing: AnnualFiling) {
        self.facts = facts
        self.filing = filing
        self.periods = ReportingPeriods(e0: filing.reportDate)
    }

    // MARK: - A reported metric

    func result(for key: MetricKey, fiscalYear label: Int) -> MetricResult {
        let branches = Self.branches(for: key)
        // Rule 5: for the current period, the chain in order (with the exceptions of Amendment 1, in `choose`).
        guard let current = choose(key, order: Array(branches.indices), period: 0) else {
            return MetricResult(
                key: key, current: nil, previous: nil, missing: otherCurrency(key) ?? .notInFiling,
                previousMissing: nil, isComputed: false, isBasicEPS: false, includesRestrictedCash: false,
                source: nil, history: [], historyBroken: false)
        }

        // Rule 5: for periods 1 to 4, the current value's tag or branch first, then the others in chain order
        // (EPS: only tags of the current value's kind; interest expense: this order only breaks a tie).
        let order = [current.branch] + branches.indices.filter { index in
            guard index != current.branch else { return false }
            guard key == .epsDiluted else { return true }
            return MetricCatalog.epsKind(of: branches[index][0]) == MetricCatalog.epsKind(of: branches[current.branch][0])
        }

        var kept: [(period: Int, reading: PeriodReading)] = [(0, current)]
        var historyBroken = false
        for k in ReportingPeriods.range.dropFirst() {
            guard let found = choose(key, order: order, period: k) else {
                continue  // no value for this year: a gap, linked across by the next year found
            }
            // Rule 7, against the nearest kept period (period k − 1 unless that year has no value).
            let prior = kept[kept.count - 1]
            guard isLinked(found, key: key, to: prior.reading, atPeriod: prior.period) else {
                historyBroken = true
                break
            }
            kept.append((k, found))
        }

        let previous = kept.first { $0.period == 1 }?.reading.value
        let tags = current.tags
        return MetricResult(
            key: key, current: current.value, previous: previous, missing: nil,
            previousMissing: previous == nil ? .notInFiling : nil,
            isComputed: false,
            isBasicEPS: key == .epsDiluted && tags == [MetricCatalog.basicEPSTag],
            includesRestrictedCash: key == .cash && tags == [MetricCatalog.restrictedCashTag],
            source: MetricSource(tags: tags, accession: current.anchor.accession, form: current.anchor.form,
                                 filed: current.anchor.filed, periodStart: current.anchor.start,
                                 periodEnd: current.anchor.end),
            history: kept.reversed().map { AnnualPoint(fiscalYear: label - $0.period,
                                                       periodEnd: $0.reading.anchor.end, value: $0.reading.value) },
            historyBroken: historyBroken)
    }

    /// The chain's tags as one-tag branches; the long-term branches for total debt.
    static func branches(for key: MetricKey) -> [[String]] {
        key == .totalDebt ? MetricCatalog.TotalDebt.branches : MetricCatalog.chain(for: key).map { [$0] }
    }

    // MARK: - Rule 7, the history link

    /// The reading kept for period k links to the nearest kept period j: same accession, or that accession's entry
    /// for period j, under the same tag or branch, agrees with the value used for j.
    func isLinked(_ reading: PeriodReading, key: MetricKey, to prior: PeriodReading, atPeriod j: Int) -> Bool {
        if reading.anchor.accession == prior.anchor.accession { return true }
        guard let sameFiling = linkReading(key, branch: reading.branch, period: j,
                                           accession: reading.anchor.accession)
        else { return false }
        return Self.agrees(sameFiling.linkValue, with: prior.linkValue)
    }

    /// Within 0.5% of the used value's magnitude, or exactly equal when it is 0.
    static func agrees(_ value: Double, with used: Double) -> Bool {
        if used == 0 { return value == 0 }
        return abs(value - used) <= 0.005 * abs(used)
    }

    // MARK: - One period

    /// The value for period k from the branches in `order` (rule 5): the first that has one, with the two exceptions
    /// of Amendment 1.
    /// - Interest expense: every tag of the chain that has a value (rules 1 to 4 and 6) is read, and the largest
    ///   magnitude wins; rule 5 does not choose. On a tie the first in `order` is kept, so the years stay linked.
    /// - Total debt: a long-term alternative whose long-term part is zero moves on to the next. That zero is used only
    ///   when no alternative in the order has a nonzero long-term part; a combined total counts as it is.
    func choose(_ key: MetricKey, order: [Int], period k: Int) -> PeriodReading? {
        switch key {
        case .interestExpense:
            var largest: PeriodReading?
            for index in order {
                guard let found = reading(key, branch: index, period: k) else { continue }
                if found.value > largest?.value ?? -.infinity { largest = found }   // strictly larger: a tie keeps the first
            }
            return largest
        case .totalDebt:
            break
        default:
            return order.lazy.compactMap { reading(key, branch: $0, period: k) }.first
        }
        var firstZero: PeriodReading?
        for index in order {
            guard let found = reading(key, branch: index, period: k) else { continue }
            if MetricCatalog.TotalDebt.isCombined(branch: index) || found.linkValue != 0 { return found }
            if firstZero == nil { firstZero = found }
        }
        return firstZero
    }

    /// The value of one tag or branch for period k (rules 1 to 4 and 6), with the total-debt additions.
    func reading(_ key: MetricKey, branch: Int, period k: Int) -> PeriodReading? {
        guard let part = linkReading(key, branch: branch, period: k, accession: nil) else { return nil }
        guard key == .totalDebt, !MetricCatalog.TotalDebt.isCombined(branch: branch) else {
            return part
        }
        return totalDebt(longTerm: part, period: k)
    }

    /// The value of one tag, or of total debt's long-term part, for period k; only entries of `accession` when given.
    func linkReading(_ key: MetricKey, branch: Int, period k: Int, accession: String?) -> PeriodReading? {
        let tags = Self.branches(for: key)[branch]
        guard let anchor = pick(tags[0], key: key, period: k, accession: accession) else { return nil }
        var value = anchor.value
        var used = [tags[0]]
        for tag in tags.dropFirst() {
            if let entry = pick(tag, key: key, period: k, accession: accession) {
                value += entry.value
                used.append(tag)
            }
        }
        if key.isMagnitude { value = abs(value) }
        guard let value = MetricValue.finite(value) else { return nil }
        return PeriodReading(value: value, linkValue: value, anchor: anchor, tags: used, branch: branch)
    }

    /// The long-term part plus `ShortTermBorrowings` when present, plus `CommercialPaper` only when
    /// `ShortTermBorrowings` has no value for the period or is smaller (then it cannot be part of it).
    func totalDebt(longTerm part: PeriodReading, period k: Int) -> PeriodReading? {
        let shortTerm = pick(MetricCatalog.TotalDebt.shortTermBorrowings, key: .totalDebt, period: k, accession: nil)
        let paper = pick(MetricCatalog.TotalDebt.commercialPaper, key: .totalDebt, period: k, accession: nil)
        var total = part.value
        var tags = part.tags
        if let shortTerm {
            total += shortTerm.value
            tags.append(MetricCatalog.TotalDebt.shortTermBorrowings)
        }
        if let paper, shortTerm.map({ paper.value > $0.value }) ?? true {
            total += paper.value
            tags.append(MetricCatalog.TotalDebt.commercialPaper)
        }
        guard let total = MetricValue.finite(total) else { return nil }
        return PeriodReading(value: total, linkValue: part.value, anchor: part.anchor, tags: tags,
                             branch: part.branch)
    }

    /// Rules 1 to 4 and 6 for one tag and one period: the USD entries of the annual forms and the metric's kind,
    /// in period k's window; the end closest to the target; then the latest filed.
    func pick(_ tag: String, key: MetricKey, period k: Int, accession: String?) -> FactEntry? {
        let unit = key == .epsDiluted ? MetricCatalog.perShareUnit : MetricCatalog.dollarUnit
        let inWindow: [(entry: FactEntry, distance: TimeInterval)] = (facts.usGaap[tag]?[unit] ?? []).compactMap {
            guard accession == nil || $0.accession == accession, Self.qualifies($0, key: key),
                  let distance = periods.distance(of: $0.end, toPeriod: k)
            else { return nil }
            return ($0, distance)
        }
        // Rule 4: two distinct ends in one window, the closest to the target wins (a tie goes to the later end).
        guard let closest = inWindow.min(by: {
            $0.distance < $1.distance || ($0.distance == $1.distance && $0.entry.end > $1.entry.end)
        }) else { return nil }
        return latestFiled(inWindow.map(\.entry).filter { $0.end == closest.entry.end })
    }

    /// Rule 6: the latest `filed`; on a tie, the entry of the filing's accession, otherwise the first in file order.
    func latestFiled(_ entries: [FactEntry]) -> FactEntry? {
        var best: FactEntry?
        for entry in entries {
            guard let chosen = best else {
                best = entry
                continue
            }
            if entry.filed > chosen.filed
                || (entry.filed == chosen.filed && entry.accession == filing.accession
                    && chosen.accession != filing.accession) {
                best = entry
            }
        }
        return best
    }

    /// Rules 1 and 2, and a finite value.
    static func qualifies(_ entry: FactEntry, key: MetricKey) -> Bool {
        guard MetricCatalog.annualForms.contains(entry.form), entry.value.isFinite else { return false }
        if key.isDuration {
            guard let start = entry.start else { return false }
            return MetricCatalog.annualDays.contains(SECDate.days(from: start, to: entry.end))
        }
        return entry.start == nil
    }

    // MARK: - Rule 3, another currency

    /// The currency of a non-USD unit with an entry that passes rules 1, 2 and 4 for the current period, in chain
    /// order and then by unit name; nil when there is none.
    func otherCurrency(_ key: MetricKey) -> MissingReason? {
        let tags = key == .totalDebt ? MetricCatalog.TotalDebt.branches.map { $0[0] } : MetricCatalog.chain(for: key)
        for tag in tags {
            for (unit, entries) in (facts.usGaap[tag] ?? [:]).sorted(by: { $0.key < $1.key }) {
                guard let code = Self.currencyCode(of: unit, perShare: key == .epsDiluted) else { continue }
                if entries.contains(where: {
                    Self.qualifies($0, key: key) && periods.distance(of: $0.end, toPeriod: 0) != nil
                }) {
                    return .otherCurrency(code)
                }
            }
        }
        return nil
    }

    /// A three-letter upper-case code other than USD, or `<code>/shares` for EPS; nil for any other unit.
    static func currencyCode(of unit: String, perShare: Bool) -> String? {
        let suffix = "/shares"
        let code: Substring
        if perShare {
            guard unit.hasSuffix(suffix) else { return nil }
            code = unit.dropLast(suffix.count)
        } else {
            code = Substring(unit)
        }
        guard code.count == 3, code.unicodeScalars.allSatisfy({ ("A"..."Z").contains($0) }), code != "USD"
        else { return nil }
        return String(code)
    }
}
