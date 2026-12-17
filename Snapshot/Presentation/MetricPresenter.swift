//
//  MetricPresenter.swift
//  Snapshot
//
//  Turns a metric into what a key card, a row and the number detail show (spec, UI and UX). Plain values only: the
//  views draw them, the tests read them.
//

import Foundation

// MARK: - Display values

/// The change pill: the arrow, the change text, the tone and the visible word ("+9.1% · Better").
nonisolated struct PillDisplay: Equatable, Sendable {
    let arrow: ChangeArrow
    /// "+9.1%" on a card; "+$351M (+9.1%) vs 2024" on the detail.
    let text: String
    /// "Better" or "Worse"; nil for a neutral change.
    let word: String?
    let tone: Tone
    /// What VoiceOver reads: "up 9.1 percent, better than fiscal year 2024".
    let accessibilityLabel: String

    /// "+9.1% · Better"; the text alone when there is no word.
    var combinedText: String { word.map { "\(text)\(Copy.separator)\($0)" } ?? text }
}

/// A key card of the snapshot.
nonisolated struct MetricCardDisplay: Equatable, Sendable, Identifiable {
    let key: MetricKey
    let label: String
    /// Nil when the value is missing.
    let valueText: String?
    /// Nil when the value or the prior value is missing.
    let pill: PillDisplay?
    /// "2024: $3.86B", "Computed · 2024: 1.12", "Margin 18.2% · computed", "No 2024 value"; nil when missing.
    let extraLine: String?
    let isComputed: Bool
    let isMissing: Bool
    /// "Not reported" or "Not available".
    let missingLabel: String?
    let missingReason: String?
    /// "Revenue, 4.21 billion dollars, up 9.1 percent, better than fiscal year 2024".
    let accessibilityLabel: String

    var id: MetricKey { key }
    var tone: Tone { pill?.tone ?? .neutral }
}

/// A row of "More numbers" and "All numbers". Every row opens the number detail.
nonisolated struct MetricRowDisplay: Equatable, Sendable, Identifiable {
    let key: MetricKey
    let label: String
    /// "Computed by the app", "Basic EPS" or "Includes restricted cash"; nil otherwise.
    let subtitle: String?
    /// The value, or the missing label.
    let valueText: String
    /// The change from the prior year; nil when either value is missing.
    let change: PillDisplay?
    let isMissing: Bool
    let missingReason: String?
    let accessibilityLabel: String

    var id: MetricKey { key }
}

/// One fiscal year of the detail's chart.
nonisolated struct ChartSlotDisplay: Equatable, Sendable, Identifiable {
    let fiscalYear: Int
    /// "2025".
    let yearLabel: String
    /// Nil for a year with no value inside the range (drawn as an empty slot).
    let value: Double?
    /// "$4.21B", or "n/a".
    let valueText: String
    let isCurrent: Bool
    /// "fiscal year 2023, 4.21 billion dollars" or "fiscal year 2022, not reported".
    let accessibilityLabel: String

    var id: Int { fiscalYear }
}

/// The detail's bar chart: the fiscal years ending at the current one, at most 5.
nonisolated struct ChartDisplay: Equatable, Sendable {
    /// "Last 5 years".
    let heading: String
    /// Oldest first, the current year last.
    let slots: [ChartSlotDisplay]
    /// "Earlier years were reported on a different basis" when the history link rule stopped the history.
    let breakNote: String?
    /// "Revenue over the last 5 years".
    let accessibilityLabel: String
    /// The smallest and largest drawn values, with 0 always included, for the chart's scale.
    let lowerBound: Double
    let upperBound: Double

    var hasNegativeValues: Bool { lowerBound < 0 }
}

/// A row of "Where this number comes from".
nonisolated struct DetailRowDisplay: Equatable, Sendable, Identifiable {
    let label: String
    let value: String

    var id: String { label }
}

/// The number detail.
nonisolated struct MetricDetailDisplay: Equatable, Sendable {
    let key: MetricKey
    let title: String
    /// "Northvale Instruments · fiscal year 2025".
    let subtitle: String
    let valueText: String?
    let valueAccessibilityLabel: String
    /// "+$351M (+9.1%) vs 2024 · Better" (its `combinedText`); nil when either value is missing.
    let pill: PillDisplay?
    /// "No 2024 value" when the current value exists and the prior one does not.
    let noPriorLine: String?
    let isMissing: Bool
    let missingLabel: String?
    let missingReason: String?
    /// Nil when the current value is missing.
    let chart: ChartDisplay?
    /// "Where this number comes from".
    let sourceHeading: String
    /// Report, Period, and Exact value (every digit, or "Computed from ...").
    let sourceRows: [DetailRowDisplay]
    /// "Includes restricted cash", the basic-EPS note.
    let notes: [String]
}

// MARK: - Presenter

nonisolated enum MetricPresenter {

    /// The metric of `key`, or a missing placeholder when the list has none (the screen always shows a reason).
    static func result(_ key: MetricKey, in metrics: [MetricResult]) -> MetricResult {
        if let metric = metrics.first(where: { $0.key == key }) { return metric }
        return MetricResult(key: key, current: nil, previous: nil, missing: defaultReason(for: key), previousMissing: nil,
                            isComputed: key.isComputed, isBasicEPS: false, includesRestrictedCash: false, source: nil,
                            history: [], historyBroken: false)
    }

    // MARK: Card

    /// A key card. `metrics` is the snapshot's list, read for the net-income margin line.
    static func card(_ metric: MetricResult, fiscalYear: Int, metrics: [MetricResult]) -> MetricCardDisplay {
        let key = metric.key
        let previousYear = fiscalYear - 1
        let computed = isComputed(metric)
        guard let current = metric.current else {
            let missing = missingTexts(metric)
            return MetricCardDisplay(key: key, label: key.label, valueText: nil, pill: nil, extraLine: nil,
                                     isComputed: computed, isMissing: true, missingLabel: missing.label,
                                     missingReason: missing.reason, accessibilityLabel: missing.spoken)
        }
        let shown = ChangeCalculator.displayed(current, for: key)
        var spokenParts = [key.label, MoneyFormatter.spoken(shown, kind: key.valueKind)]
        var pill: PillDisplay?
        let extraLine: String
        if let previous = metric.previous {
            let change = ChangeCalculator.change(for: key, current: current, previous: previous, previousYear: previousYear)
            pill = PillDisplay(arrow: change.arrow, text: change.text, word: change.word, tone: change.tone,
                               accessibilityLabel: change.spoken)
            spokenParts.append(change.spoken)
            let priorText = MoneyFormatter.value(ChangeCalculator.displayed(previous, for: key), kind: key.valueKind)
            if key == .netIncome, let margin = result(.netMargin, in: metrics).current {
                extraLine = Copy.Numbers.marginLine(margin: MoneyFormatter.percent(margin))
            } else if computed {
                extraLine = Copy.Numbers.computedPriorLine(previousYear: previousYear, value: priorText)
            } else if metric.isBasicEPS {
                extraLine = Copy.Numbers.basicPriorLine(previousYear: previousYear, value: priorText)
            } else {
                extraLine = Copy.Numbers.priorLine(previousYear: previousYear, value: priorText)
            }
        } else {
            spokenParts.append(Copy.Numbers.spokenNoPrior(previousYear: previousYear))
            if computed {
                extraLine = Copy.Numbers.computedNoPrior(previousYear: previousYear)
            } else if metric.isBasicEPS {
                extraLine = Copy.Numbers.basicNoPrior(previousYear: previousYear)
            } else {
                extraLine = Copy.Numbers.noPrior(previousYear: previousYear)
            }
        }
        spokenParts += qualifiers(metric)
        return MetricCardDisplay(key: key, label: key.label, valueText: MoneyFormatter.value(shown, kind: key.valueKind),
                                 pill: pill, extraLine: extraLine, isComputed: computed, isMissing: false,
                                 missingLabel: nil, missingReason: nil,
                                 accessibilityLabel: spokenParts.joined(separator: ", "))
    }

    // MARK: Row

    /// A row of "More numbers" or "All numbers".
    static func row(_ metric: MetricResult, fiscalYear: Int) -> MetricRowDisplay {
        let key = metric.key
        let previousYear = fiscalYear - 1
        let subtitle: String? =
            if isComputed(metric) { Copy.Numbers.computedSubtitle }
            else if metric.isBasicEPS { Copy.Numbers.basicSubtitle }
            else if metric.includesRestrictedCash { Copy.Numbers.restrictedCashSubtitle }
            else { nil }
        guard let current = metric.current else {
            let missing = missingTexts(metric)
            return MetricRowDisplay(key: key, label: key.label, subtitle: subtitle, valueText: missing.label, change: nil,
                                    isMissing: true, missingReason: missing.reason, accessibilityLabel: missing.spoken)
        }
        let shown = ChangeCalculator.displayed(current, for: key)
        var spokenParts = [key.label, MoneyFormatter.spoken(shown, kind: key.valueKind)]
        var pill: PillDisplay?
        if let previous = metric.previous {
            let change = ChangeCalculator.change(for: key, current: current, previous: previous, previousYear: previousYear)
            pill = PillDisplay(arrow: change.arrow, text: change.text, word: change.word, tone: change.tone,
                               accessibilityLabel: change.spoken)
            spokenParts.append(change.spoken)
        } else {
            spokenParts.append(Copy.Numbers.spokenNoPrior(previousYear: previousYear))
        }
        spokenParts += qualifiers(metric)
        return MetricRowDisplay(key: key, label: key.label, subtitle: subtitle,
                                valueText: MoneyFormatter.value(shown, kind: key.valueKind), change: pill,
                                isMissing: false, missingReason: nil, accessibilityLabel: spokenParts.joined(separator: ", "))
    }

    // MARK: Detail

    /// The number detail of a metric of `snapshot`.
    static func detail(_ metric: MetricResult, snapshot: CompanySnapshot) -> MetricDetailDisplay {
        let key = metric.key
        let fiscalYear = snapshot.fiscalYear
        let previousYear = fiscalYear - 1
        let subtitle = Copy.Detail.subtitle(companyName: snapshot.name, fiscalYear: fiscalYear)
        let rows = sourceRows(metric, snapshot: snapshot)
        let notes = [
            metric.includesRestrictedCash ? Copy.Detail.restrictedCash : nil,
            metric.isBasicEPS ? Copy.Detail.basicEPS : nil,
        ].compactMap { $0 }
        guard let current = metric.current else {
            let missing = missingTexts(metric)
            return MetricDetailDisplay(key: key, title: key.label, subtitle: subtitle, valueText: nil,
                                       valueAccessibilityLabel: missing.spoken, pill: nil, noPriorLine: nil,
                                       isMissing: true, missingLabel: missing.label, missingReason: missing.reason,
                                       chart: nil, sourceHeading: Copy.Detail.sourceHeading, sourceRows: rows,
                                       notes: notes)
        }
        let shown = ChangeCalculator.displayed(current, for: key)
        var pill: PillDisplay?
        var noPriorLine: String?
        if let previous = metric.previous {
            let change = ChangeCalculator.change(for: key, current: current, previous: previous, previousYear: previousYear)
            pill = PillDisplay(arrow: change.arrow, text: change.detailText, word: change.word, tone: change.tone,
                               accessibilityLabel: change.detailSpoken)
        } else {
            noPriorLine = Copy.Numbers.noPrior(previousYear: previousYear)
        }
        return MetricDetailDisplay(key: key, title: key.label, subtitle: subtitle,
                                   valueText: MoneyFormatter.value(shown, kind: key.valueKind),
                                   valueAccessibilityLabel: MoneyFormatter.spoken(shown, kind: key.valueKind),
                                   pill: pill, noPriorLine: noPriorLine, isMissing: false, missingLabel: nil,
                                   missingReason: nil, chart: chart(metric, fiscalYear: fiscalYear),
                                   sourceHeading: Copy.Detail.sourceHeading, sourceRows: rows, notes: notes)
    }

    /// The chart: the fiscal years from the earliest kept point (at most 4 years back) to the current one. A year with
    /// no value inside that range is an "n/a" slot; years before a history break are not drawn (the engine keeps no
    /// point before it), and the break note is shown. Nil when the current value is missing.
    static func chart(_ metric: MetricResult, fiscalYear: Int) -> ChartDisplay? {
        guard let current = metric.current else { return nil }
        let key = metric.key
        var byYear: [Int: Double] = [:]
        for point in metric.history where point.value.isFinite && point.fiscalYear <= fiscalYear {
            byYear[point.fiscalYear] = ChangeCalculator.displayed(point.value, for: key)
        }
        byYear[fiscalYear] = ChangeCalculator.displayed(current, for: key)
        let earliest = max(fiscalYear - 4, byYear.keys.min() ?? fiscalYear)
        let slots = (earliest...fiscalYear).map { year -> ChartSlotDisplay in
            let value = byYear[year]
            return ChartSlotDisplay(
                fiscalYear: year, yearLabel: String(year), value: value,
                valueText: value.map { MoneyFormatter.value($0, kind: key.valueKind) } ?? Copy.Detail.notAvailableSlot,
                isCurrent: year == fiscalYear,
                accessibilityLabel: Copy.Detail.barLabel(
                    fiscalYear: year, spokenValue: value.map { MoneyFormatter.spoken($0, kind: key.valueKind) }))
        }
        let values = slots.compactMap(\.value)
        return ChartDisplay(heading: Copy.Detail.chartHeading(years: slots.count, fiscalYear: fiscalYear), slots: slots,
                            breakNote: metric.historyBroken ? Copy.Detail.historyBreak : nil,
                            accessibilityLabel: Copy.Detail.chartLabel(metric: key.label, years: slots.count,
                                                                       fiscalYear: fiscalYear),
                            lowerBound: min(0, values.min() ?? 0), upperBound: max(0, values.max() ?? 0))
    }

    /// Report, Period, and Exact value: every digit, or "Computed from <input> <value> and <input> <value>".
    static func sourceRows(_ metric: MetricResult, snapshot: CompanySnapshot) -> [DetailRowDisplay] {
        let filing = snapshot.filing
        let computed = isComputed(metric)
        let inputs = metric.key.inputs.map { result($0, in: snapshot.metrics) }
        let sources = computed ? inputs.compactMap(\.source) : [metric.source].compactMap { $0 }

        var rows: [DetailRowDisplay] = []
        let report: String
        if let revised = sources.first(where: { $0.accession != filing.accession }) {
            report = Copy.Detail.revised(form: revised.form, filed: revised.filed)
        } else {
            report = Copy.Detail.report(form: filing.form, fiscalYear: snapshot.fiscalYear)
        }
        rows.append(DetailRowDisplay(label: Copy.Detail.reportLabel, value: report))

        if let source = sources.first {
            let period = source.periodStart.map { Copy.Detail.period(start: $0, end: source.periodEnd) }
                ?? Copy.Detail.instant(source.periodEnd)
            rows.append(DetailRowDisplay(label: Copy.Detail.periodLabel, value: period))
        }

        guard let current = metric.current else { return rows }
        if computed {
            let parts = inputs.compactMap { input -> (label: String, value: String)? in
                guard let value = input.current else { return nil }
                return (Copy.Numbers.lowercasedLabel(input.key),
                        MoneyFormatter.exact(ChangeCalculator.displayed(value, for: input.key), kind: input.key.valueKind))
            }
            if parts.count == inputs.count, !parts.isEmpty {
                rows.append(DetailRowDisplay(label: Copy.Detail.exactValueLabel, value: Copy.Detail.computedFrom(parts)))
            }
        } else {
            rows.append(DetailRowDisplay(
                label: Copy.Detail.exactValueLabel,
                value: MoneyFormatter.exact(ChangeCalculator.displayed(current, for: metric.key),
                                            kind: metric.key.valueKind)))
        }
        return rows
    }

    // MARK: Helpers

    /// The reason shown when a metric has none: "not in the filing", or its inputs for a computed one.
    static func defaultReason(for key: MetricKey) -> MissingReason {
        key.isComputed ? .inputMissing(key.inputs) : .notInFiling
    }

    private static func isComputed(_ metric: MetricResult) -> Bool { metric.isComputed || metric.key.isComputed }

    /// The words spoken after the change: ", basic" and ", computed".
    private static func qualifiers(_ metric: MetricResult) -> [String] {
        [metric.isBasicEPS ? Copy.Numbers.basicWord : nil, isComputed(metric) ? Copy.Numbers.computedWord : nil]
            .compactMap { $0 }
    }

    /// The missing label, the reason, and what VoiceOver reads: "<label>, not reported, <reason>".
    private static func missingTexts(_ metric: MetricResult) -> (label: String, reason: String, spoken: String) {
        let reason = metric.missing ?? defaultReason(for: metric.key)
        let label = Copy.Numbers.missingLabel(reason)
        let text = Copy.Numbers.missingReason(reason, key: metric.key)
        return (label, text, "\(metric.key.label), \(label.lowercased()), \(text)")
    }
}
