//
//  MetricDetailView.swift
//  Snapshot
//
//  The number detail's content (spec, UI and UX: "Number detail"; the canvas board "5 · Number detail"): the
//  subtitle, the label, the value and the pill, the chart of the last years, "Where this number comes from" and its
//  notes; or the missing label and its reason. Plus the chart (Swift Charts), with an audio graph for VoiceOver.
//

import Accessibility
import Charts
import SwiftUI

struct MetricDetailContentView: View {
    let display: MetricDetailDisplay

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Where the label ends in the scrolled content: the bar shows the label once it scrolls past this.
    @State private var titleBottom: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(display.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color(Theme.neutralText))
                    .fixedSize(horizontal: false, vertical: true)
                Text(display.title)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .named(SnapshotContentView.ScrollTitle.contentSpace)).maxY
                    } action: { bottom in
                        titleBottom = bottom
                    }
                if display.isMissing {
                    missing
                        .padding(.top, 8)
                } else {
                    value
                        .padding(.top, 6)
                }
                if let chart = display.chart {
                    MetricChartView(chart: chart, metricLabel: display.title, valueKind: display.key.valueKind)
                        .padding(16)
                        .background(Color(Theme.cardBackground), in: .rect(cornerRadius: 14, style: .continuous))
                        .padding(.top, 20)
                }
                source
                    .padding(.top, 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .coordinateSpace(.named(SnapshotContentView.ScrollTitle.contentSpace))
        }
        .modifier(SnapshotContentView.ScrollTitle(title: display.title, revealAfter: titleBottom))
        .background(Color(Theme.groupedBackground))
    }

    // MARK: Value and change

    private var value: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let valueText = display.valueText {
                MetricCardView.FittingText(valueText, styles: Self.valueStyles)
                    .monospacedDigit()
                    .accessibilityLabel(display.valueAccessibilityLabel)
            }
            if let pill = display.pill {
                ChangePillView(pill: pill, textStyle: .subheadline)
            }
            if let noPrior = display.noPriorLine {
                Text(noPrior)
                    .font(.subheadline)
                    .foregroundStyle(Color(Theme.neutralText))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label = display.missingLabel {
                Text(label)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color(Theme.neutralText))
            }
            if let reason = display.missingReason {
                Text(reason)
                    .font(.body)
                    .foregroundStyle(Color(Theme.neutralText))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The canvas's 40-point bold value, then smaller styles.
    static let valueStyles: [Font] = [
        .largeTitle.bold(), .title.bold(), .title2.bold(), .title3.bold(), .headline,
    ]

    // MARK: Where this number comes from

    private var source: some View {
        VStack(alignment: .leading, spacing: 8) {
            SnapshotContentView.SectionHeader(text: display.sourceHeading)
            if !display.sourceRows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(display.sourceRows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Divider().padding(.leading, 16)
                        }
                        SourceRow(row: row, stacked: dynamicTypeSize.isAccessibilitySize)
                    }
                }
                .background(Color(Theme.cardBackground), in: .rect(cornerRadius: 14, style: .continuous))
            }
            ForEach(display.notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "info.circle")
                        .accessibilityHidden(true)
                    Text(note)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Parts

extension MetricDetailContentView {

    /// "Report · Form 10-K · fiscal year 2025": the label, then the value on the trailing side, or under the label at
    /// accessibility sizes. A number in the value never breaks.
    struct SourceRow: View {
        let row: DetailRowDisplay
        let stacked: Bool

        var body: some View {
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.label)
                        valueText(alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(row.label)
                            .layoutPriority(1)
                        Spacer(minLength: 0)
                        valueText(alignment: .trailing)
                    }
                }
            }
            .font(.body)
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }

        private func valueText(alignment: HorizontalAlignment) -> some View {
            MetricCardView.FittingText(row.value, styles: [.body, .subheadline, .footnote, .caption],
                                       alignment: alignment)
                .foregroundStyle(Color(Theme.neutralText))
                .monospacedDigit()
        }
    }
}

// MARK: - Chart

/// The detail's bar chart: one bar per fiscal year, the current year in the accent colour, prior years lighter, a
/// missing year as an empty slot labelled "n/a", negative bars below a zero line, the heading above and the history
/// break note under it. At accessibility sizes the bars run across, one per row, with the year and value above.
struct MetricChartView: View {
    let chart: ChartDisplay
    /// The metric's label, the value axis of the audio graph.
    let metricLabel: String
    let valueKind: ValueKind

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var plotHeight: CGFloat = 184
    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .caption) private var barThickness: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(chart.heading)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color(Theme.neutralText))
                .accessibilityAddTraits(.isHeader)
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    acrossChart
                } else {
                    columnChart
                }
            }
            .accessibilityChartDescriptor(AudioGraph(chart: chart, metricLabel: metricLabel, valueKind: valueKind))
            if let breakNote = chart.breakNote {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "info.circle")
                        .accessibilityHidden(true)
                    Text(breakNote)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(Color(Theme.neutralText))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var years: [String] { chart.slots.map(\.yearLabel) }

    /// The canvas's bars: 60% of a year's slot with 4 or 5 years, and no wider than 44 points with fewer, so one or
    /// two bars do not fill the card.
    private var barWidth: MarkDimension {
        chart.slots.count >= 4 ? .ratio(0.6) : .fixed(44)
    }

    private func barColor(_ slot: ChartSlotDisplay) -> Color {
        Color(slot.isCurrent ? Theme.currentBar : Theme.priorBar)
    }

    // MARK: Columns (the canvas)

    private var columnChart: some View {
        Chart {
            ForEach(chart.slots) { slot in
                let value = slot.value ?? 0
                BarMark(x: .value(Copy.ChartAxis.fiscalYear, slot.yearLabel), y: .value(metricLabel, value),
                        width: barWidth)
                    .foregroundStyle(barColor(slot))
                    .cornerRadius(5)
                    .annotation(position: value < 0 ? .bottom : .top, spacing: 4) {
                        Text(MetricCardView.keepingNumbersWhole(slot.valueText))
                            .font(slot.isCurrent ? .caption.weight(.semibold) : .caption)
                            .foregroundStyle(slot.isCurrent ? Color.primary : Color(Theme.neutralText))
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .accessibilityLabel(slot.accessibilityLabel)
                    .accessibilityValue(Text(verbatim: ""))
            }
            if chart.hasNegativeValues {
                RuleMark(y: .value(metricLabel, 0))
                    .foregroundStyle(Color(Theme.neutralText))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: years)
        .chartYScale(domain: valueDomain(headroom: 0.24))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: years) { axisValue in
                AxisValueLabel {
                    if let year = axisValue.as(String.self) {
                        let isCurrent = chart.slots.last?.yearLabel == year
                        Text(year)
                            .font(isCurrent ? .footnote.weight(.semibold) : .footnote)
                            .foregroundStyle(isCurrent ? Color.primary : Color(Theme.neutralText))
                    }
                }
            }
        }
        .frame(height: plotHeight)
    }

    // MARK: Rows (accessibility sizes)

    private var acrossChart: some View {
        Chart {
            if chart.hasNegativeValues {
                RuleMark(x: .value(metricLabel, 0))
                    .foregroundStyle(Color(Theme.neutralText))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
            ForEach(chart.slots) { slot in
                BarMark(x: .value(metricLabel, slot.value ?? 0), y: .value(Copy.ChartAxis.fiscalYear, slot.yearLabel),
                        height: .fixed(barThickness))
                    .foregroundStyle(barColor(slot))
                    .cornerRadius(4)
                    .annotation(position: .top, alignment: .leading, spacing: 4) {
                        Text(MetricCardView.keepingNumbersWhole(slot.yearLabel + Copy.separator + slot.valueText))
                            .font(slot.isCurrent ? .caption.weight(.semibold) : .caption)
                            .foregroundStyle(slot.isCurrent ? Color.primary : Color(Theme.neutralText))
                            .monospacedDigit()
                            .fixedSize()
                            .padding(.trailing, 4)
                            .padding(.vertical, 2)
                            .background(Color(Theme.cardBackground))
                    }
                    .accessibilityLabel(slot.accessibilityLabel)
                    .accessibilityValue(Text(verbatim: ""))
            }
        }
        .chartYScale(domain: years)
        .chartXScale(domain: valueDomain(headroom: 0.02))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: rowHeight * CGFloat(max(chart.slots.count, 1)))
    }

    /// The value scale: the drawn values with 0, plus room for the labels past the longest bars.
    private func valueDomain(headroom: Double) -> ClosedRange<Double> {
        let lower = min(chart.lowerBound, 0)
        let upper = max(chart.upperBound, 0)
        let span = upper - lower
        guard span > 0, span.isFinite else { return 0...1 }
        let top = upper > 0 ? upper + span * headroom : span * 0.06
        let bottom = lower < 0 ? lower - span * headroom : 0
        return bottom...top
    }
}

extension MetricChartView {

    /// The audio graph VoiceOver plays: the fiscal years across, the values up, each point labelled as its bar is.
    nonisolated struct AudioGraph: AXChartDescriptorRepresentable {
        let chart: ChartDisplay
        let metricLabel: String
        let valueKind: ValueKind

        func makeChartDescriptor() -> AXChartDescriptor {
            let xAxis = AXCategoricalDataAxisDescriptor(title: Copy.ChartAxis.fiscalYear,
                                                        categoryOrder: chart.slots.map(\.yearLabel))
            let kind = valueKind
            let lower = min(chart.lowerBound, 0)
            let upper = max(chart.upperBound, lower)
            let yAxis = AXNumericDataAxisDescriptor(title: metricLabel, range: lower...upper, gridlinePositions: []) {
                MoneyFormatter.spoken($0, kind: kind)
            }
            let points = chart.slots.compactMap { slot -> AXDataPoint? in
                guard let value = slot.value else { return nil }
                return AXDataPoint(x: slot.yearLabel, y: value, additionalValues: [], label: slot.accessibilityLabel)
            }
            let series = AXDataSeriesDescriptor(name: metricLabel, isContinuous: false, dataPoints: points)
            return AXChartDescriptor(title: chart.accessibilityLabel, summary: chart.breakNote, xAxis: xAxis,
                                     yAxis: yAxis, additionalAxes: [], series: [series])
        }

        func updateChartDescriptor(_ descriptor: AXChartDescriptor) {}
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Revenue, 5 years") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.revenue))
    }
}

#Preview("Negative year") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.netIncome))
    }
}

#Preview("History break") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.epsDiluted))
    }
}

#Preview("Missing year (n/a), zero change") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.operatingCashFlow))
    }
}

#Preview("Computed, no prior") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.operatingMargin))
    }
}

#Preview("Revised, instant") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.shareholdersEquity))
    }
}

#Preview("Neutral change") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.cash))
    }
}

#Preview("Missing") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.debtToEquity, in: PreviewSamples.quillon))
    }
}

#Preview("Dark") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.netIncome))
    }
    .preferredColorScheme(.dark)
}

#Preview("AX5") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.revenue))
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Negative year, AX5") {
    NavigationStack {
        MetricDetailContentView(display: PreviewSamples.detail(.netIncome))
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
