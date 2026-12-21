//
//  ViewsBTests.swift
//  SnapshotTests
//
//  The rules of the snapshot, number detail and All numbers views that hold without rendering: the contrast of the
//  secondary text the views draw, one column of key cards at accessibility sizes, the chart's audio graph, the pieces a
//  value line can break between, and no literal English or advice in the views' sources. Always run.
//

import Accessibility
import Foundation
import SwiftUI
import Testing
@testable import Snapshot

// MARK: - Contrast of the views' secondary text

@Suite("Views B, secondary text contrast")
struct ViewsBContrastTests {

    /// Theme.pairs covers the pills, the accent and the graphics. The views also draw Theme.neutralText as secondary
    /// text on the cards and on the screen (labels, notes, footers, axis labels), so those pairs need 4.5:1 too.
    @Test("The neutral text keeps 4.5:1 on the cards and the screen", arguments: Appearance.allCases)
    func neutralTextOnSurfaces(appearance: Appearance) {
        let text = Theme.neutralText.resolved(appearance)
        for surface in [Theme.cardBackground, Theme.groupedBackground] {
            let background = surface.resolved(appearance)
            let ratio = Theme.contrastRatio(text, background)
            #expect(ratio >= Theme.textMinimum,
                    "\(appearance): \(text.hexString) on \(background.hexString) is \(ratio)")
        }
    }

    @Test("The neutral text is the canvas's secondary text colour")
    func canvasSecondaryText() {
        #expect(Theme.neutralText.resolved(.light).hexString == "#5E5E66")
        #expect(Theme.neutralText.resolved(.dark).hexString == "#A1A1A8")
    }
}

// MARK: - Layout rules

@Suite("Views B, key card layout")
struct ViewsBLayoutTests {

    @Test("Key cards use two columns, and one at every accessibility size", arguments: DynamicTypeSize.allCases)
    func keyCardColumns(size: DynamicTypeSize) {
        #expect(SnapshotContentView.keyCardColumns(for: size) == (size.isAccessibilitySize ? 1 : 2))
    }

    @Test("The cards are put in rows in order, the last row shorter")
    func rows() {
        let six = Array(1...6)
        #expect(SnapshotContentView.rows(six, columns: 2) == [[1, 2], [3, 4], [5, 6]])
        #expect(SnapshotContentView.rows(six, columns: 1) == [[1], [2], [3], [4], [5], [6]])
        #expect(SnapshotContentView.rows(Array(1...5), columns: 2) == [[1, 2], [3, 4], [5]])
        #expect(SnapshotContentView.rows([Int](), columns: 2).isEmpty)
        #expect(SnapshotContentView.rows(six, columns: 0) == [[1], [2], [3], [4], [5], [6]])
    }

    @Test("The six key cards of the sample give three rows of two, or six rows of one")
    func sampleRows() {
        let cards = PreviewSamples.display().keyCards
        #expect(cards.count == 6)
        let standard = SnapshotContentView.rows(cards, columns: SnapshotContentView.keyCardColumns(for: .large))
        #expect(standard.map(\.count) == [2, 2, 2])
        let large = SnapshotContentView.rows(cards, columns: SnapshotContentView.keyCardColumns(for: .accessibility1))
        #expect(large.map(\.count) == [1, 1, 1, 1, 1, 1])
        #expect(large.flatMap { $0 }.map(\.key) == MetricKey.keyCards)
    }
}

// MARK: - The chart's audio graph

@Suite("Views B, the chart's audio graph")
struct ViewsBAudioGraphTests {

    static func descriptor(_ key: MetricKey) throws -> (ChartDisplay, AXChartDescriptor) {
        let detail = PreviewSamples.detail(key)
        let chart = try #require(detail.chart)
        let graph = MetricChartView.AudioGraph(chart: chart, metricLabel: detail.title, valueKind: key.valueKind)
        return (chart, graph.makeChartDescriptor())
    }

    @Test("Every year is a category in order; a year with no value has no point; each point is spoken as its bar")
    func missingYear() throws {
        let (chart, descriptor) = try Self.descriptor(.operatingCashFlow)
        let axis = try #require(descriptor.xAxis as? AXCategoricalDataAxisDescriptor)
        #expect(axis.categoryOrder == ["2021", "2022", "2023", "2024", "2025"])
        #expect(axis.title == Copy.ChartAxis.fiscalYear)
        let series = try #require(descriptor.series.first)
        #expect(descriptor.series.count == 1)
        #expect(!series.isContinuous)
        let labels = series.dataPoints.map { $0.label ?? "" }
        #expect(labels == chart.slots.filter { $0.value != nil }.map(\.accessibilityLabel))
        #expect(labels.count == 4)
        #expect(!labels.contains(chart.slots[2].accessibilityLabel))
        #expect(descriptor.title == chart.accessibilityLabel)
        #expect(descriptor.summary == nil)
    }

    @Test("The value axis runs from below zero for a loss year, and up to the largest value")
    func negativeYear() throws {
        let (chart, descriptor) = try Self.descriptor(.netIncome)
        let yAxis = try #require(descriptor.yAxis)
        #expect(yAxis.title == "Net income")
        #expect(yAxis.range.lowerBound == chart.lowerBound)
        #expect(yAxis.range.lowerBound < 0)
        #expect(yAxis.range.upperBound == chart.upperBound)
        #expect(descriptor.series.first?.dataPoints.count == 5)
    }

    @Test("The history break note is the audio graph's summary")
    func breakNote() throws {
        let (chart, descriptor) = try Self.descriptor(.epsDiluted)
        #expect(chart.breakNote == Copy.Detail.historyBreak)
        #expect(descriptor.summary == Copy.Detail.historyBreak)
    }

    @Test("A positive-only chart starts its value axis at zero")
    func positiveOnly() throws {
        let (_, descriptor) = try Self.descriptor(.revenue)
        let range = try #require(descriptor.yAxis?.range)
        #expect(range.lowerBound == 0)
        #expect(range.upperBound == 4_210_000_000)
    }
}

// MARK: - The pieces of a value line

@Suite("Views B, unbreakable pieces")
struct ViewsBChunkTests {

    @Test("A date kept whole is one piece, even though Swift counts a no-break space as white space")
    func noBreakSpacesJoin() {
        let text = MetricCardView.keepingNumbersWhole("Revised in Form 10-K/A filed Mar 3, 2026")
        #expect(MetricCardView.FittingText.unbreakableChunks(text)
                == ["Revised", "in", "Form\u{00A0}10-\u{2060}K/A", "filed", "Mar\u{00A0}3,\u{00A0}2026"])
    }

    @Test("A period breaks only after its en dash, which stays with the first date")
    func period() {
        let text = MetricCardView.keepingNumbersWhole("Sep 29, 2024 \u{2013} Sep 27, 2025")
        #expect(MetricCardView.FittingText.unbreakableChunks(text)
                == ["Sep\u{00A0}29,\u{00A0}2024\u{00A0}\u{2013}", "Sep\u{00A0}27,\u{00A0}2025"])
    }

    @Test("Each piece is kept once, and empty text has none")
    func repeatsAndEmpty() {
        #expect(MetricCardView.FittingText.unbreakableChunks("n/a n/a") == ["n/a"])
        #expect(MetricCardView.FittingText.unbreakableChunks("").isEmpty)
        #expect(MetricCardView.FittingText.unbreakableChunks("a\nb") == ["a", "b"])
    }
}

// MARK: - The views' own strings

@Suite("Views B, strings")
struct ViewsBStringTests {

    /// The view files of this track (the previews' sample data is checked on its own below).
    static let viewFiles = ["SnapshotView", "MetricCardView", "SectionCardView", "MetricDetailView", "AllNumbersView"]

    /// The string literals of a source file, leaving out comment lines and preview names.
    static func literals(in file: String) throws -> [String] {
        let source = try String(contentsOf: RepoFiles.url("Snapshot/Views/\(file).swift"), encoding: .utf8)
        let literal = #/"((?:[^"\\\n]|\\.)*)"/#
        var strings: [String] = []
        for line in source.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("#Preview") { continue }
            strings += line.matches(of: literal).map { String($0.output.1) }
        }
        return strings
    }

    /// An SF Symbol name ("chevron.right", "arrow.down.circle.fill"), signs and invisible marks with no letter
    /// ("+\u{2212}-", "\u{00A0}"), or a string that is never shown.
    static func isAllowed(_ literal: String) -> Bool {
        if literal.wholeMatch(of: #/[a-z]+(\.[a-z]+)*/#) != nil { return true }
        if !literal.replacing(#/\\u\{[0-9A-Fa-f]+\}/#, with: "").contains(where: \.isLetter) { return true }
        // A coordinate space's name, a locale identifier, and the word the copy puts before a form number (matched to
        // keep "Form 10-K" whole, never shown by the views).
        return ["SnapshotContentView.ScrollTitle.content", "en_US_POSIX", "Form"].contains(literal)
    }

    @Test("The views hold no literal English: every word they show comes from Copy or the displays")
    func noLiteralEnglish() throws {
        var count = 0
        for file in Self.viewFiles {
            for literal in try Self.literals(in: file) {
                count += 1
                #expect(Self.isAllowed(literal), "a literal string in \(file): \(literal)")
            }
        }
        #expect(count > 5)
    }

    @Test("The literal check catches a shown string")
    func literalCheckWorks() {
        #expect(!Self.isAllowed("Writing…"))
        #expect(!Self.isAllowed("See all numbers"))
        #expect(!Self.isAllowed("Revenue"))
        #expect(!Self.isAllowed("Fiscal year"))
        #expect(!Self.isAllowed("\\u{2212}Better"))
        #expect(Self.isAllowed("info.circle.fill"))
        #expect(Self.isAllowed("+\\u{2212}-"))
    }

    @Test("The views' own copy and the preview texts give no advice and never use FY")
    func noAdvice() {
        let strings = [Copy.ChartAxis.fiscalYear, PreviewSamples.overviewText, PreviewSamples.businessText,
                       PreviewSamples.openingLinesText, PreviewSamples.quillonOpeningLines]
        for text in strings {
            #expect(PresentationCopyTests.adviceWords(in: text).isEmpty, "advice wording in: \(text)")
            #expect(!PresentationCopyTests.usesFY(text), "FY in: \(text)")
        }
    }
}
