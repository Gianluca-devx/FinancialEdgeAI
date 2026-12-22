//
//  SnapshotView.swift
//  Snapshot
//
//  The snapshot screen's content (spec, UI and UX: "Snapshot"; the canvas board "4 · Snapshot"): the header with the
//  "Available offline" badge, "In short" and "How it makes money", the six key cards with their legend, More numbers,
//  "See all numbers" and the footer. It takes plain values only; the wiring step adds the screen that reads the view
//  model. Pull to refresh calls `refresh`, whose message (if any) shows briefly as a banner.
//

import SwiftUI

struct SnapshotContentView: View {
    /// Pull to refresh: returns a message to show briefly ("Couldn't update. Showing the saved copy."), or nil.
    typealias Refresh = @MainActor () async -> String?

    let display: SnapshotDisplay
    /// The stage line while the company loads ("Reading the numbers…"); nil once it is done.
    var stageText: String?
    /// Nil: no pull to refresh (the company is not saved).
    var refresh: Refresh?
    var onSelectMetric: (MetricKey) -> Void
    var onSeeAll: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var bannerMessage: String?
    /// Where the company name ends in the scrolled content: the bar shows the name once it scrolls past this.
    @State private var nameBottom: CGFloat = 0

    /// - Parameter bannerMessage: a message already showing (for previews and the render test).
    init(display: SnapshotDisplay, stageText: String? = nil, bannerMessage: String? = nil,
         refresh: Refresh? = { nil }, onSelectMetric: @escaping (MetricKey) -> Void = { _ in },
         onSeeAll: @escaping () -> Void = {}) {
        self.display = display
        self.stageText = stageText
        self.refresh = refresh
        self.onSelectMetric = onSelectMetric
        self.onSeeAll = onSeeAll
        _bannerMessage = State(initialValue: bannerMessage)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let stageText {
                    StageLine(text: stageText)
                        .padding(.bottom, 12)
                }
                header
                SectionCardView(card: display.overview)
                    .padding(.top, 24)
                SectionCardView(card: display.business)
                    .padding(.top, 24)
                keyNumbers
                    .padding(.top, 24)
                moreNumbers
                    .padding(.top, 24)
                footer
                    .padding(.top, 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .coordinateSpace(.named(ScrollTitle.contentSpace))
        }
        .modifier(ScrollTitle(title: display.header.name, revealAfter: nameBottom))
        .background(Color(Theme.groupedBackground))
        .modifier(PullToRefresh(isOn: refresh != nil) { await runRefresh() })
        // At the bottom, above the tab bar: at the top it covered the company's name while it showed.
        .overlay(alignment: .bottom) {
            if let bannerMessage {
                Banner(text: bannerMessage)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task(id: bannerMessage) {
            guard bannerMessage != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation { bannerMessage = nil }
        }
    }

    private func runRefresh() async {
        guard let refresh else { return }
        let message = await refresh()
        withAnimation { bannerMessage = message }
        if let message {
            AccessibilityNotification.Announcement(message).post()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A long word of a company name ("Pharmaceuticals") steps down a text style instead of breaking.
            MetricCardView.FittingText(display.header.name, styles: Self.titleStyles)
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named(ScrollTitle.contentSpace)).maxY
                } action: { bottom in
                    nameBottom = bottom
                }
            if let detail = display.header.detailLine {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color(Theme.neutralText))
                    .padding(.top, 4)
            }
            WholeNumbersText(display.header.reportLine)
                .font(.footnote)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.top, 8)
            if let badge = display.header.offlineBadge {
                OfflineBadgeView(text: badge)
                    .padding(.top, 10)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Key numbers

    private var keyNumbers: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(text: display.keyNumbersTitle)
            if let legend = display.legend {
                Legend(legend: legend)
                    .padding(.horizontal, 4)
                    .padding(.top, 6)
            }
            cards
                .padding(.top, 10)
        }
    }

    /// The key cards in rows: two columns, or one at accessibility sizes. Cards of a row share its height.
    private var cards: some View {
        let rows = Self.rows(display.keyCards, columns: Self.keyCardColumns(for: dynamicTypeSize))
        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { card in
                        MetricCardView(card: card) { onSelectMetric(card.key) }
                    }
                }
            }
        }
    }

    /// The large title of the snapshot and the number detail (the canvas's 28-point bold), then smaller styles, so
    /// that a word too long for a line at large text sizes is never broken inside.
    static let titleStyles: [Font] = [
        .title.bold(), .title2.bold(), .title3.bold(), .headline.bold(), .body.bold(), .subheadline.bold(),
        .footnote.bold(),
    ]

    /// The key cards' columns (spec, Accessibility): two, or one at accessibility sizes.
    nonisolated static func keyCardColumns(for size: DynamicTypeSize) -> Int {
        size.isAccessibilitySize ? 1 : 2
    }

    /// The items in rows of `columns`, in order; the last row may be shorter.
    nonisolated static func rows<Item>(_ items: [Item], columns: Int) -> [[Item]] {
        let width = max(columns, 1)
        return stride(from: 0, to: items.count, by: width).map { Array(items[$0..<min($0 + width, items.count)]) }
    }

    // MARK: More numbers

    private var moreNumbers: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: display.moreNumbersTitle)
            VStack(spacing: 0) {
                ForEach(Array(display.moreNumbers.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider().padding(.leading, 16)
                    }
                    Button {
                        onSelectMetric(row.key)
                    } label: {
                        MoreNumberRowView(row: row)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Divider().padding(.leading, 16)
                Button(action: onSeeAll) {
                    HStack(spacing: 12) {
                        Text(display.seeAllTitle)
                            .foregroundStyle(Color(Theme.accent))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .font(.body)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .background(Color(Theme.cardBackground), in: .rect(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(display.footerLines, id: \.self) { line in
                WholeNumbersText(line)
            }
        }
        .font(.footnote)
        .foregroundStyle(Color(Theme.neutralText))
        .padding(.horizontal, 4)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Parts

extension SnapshotContentView {

    /// The navigation title of a screen whose own header shows the title in large type (the snapshot, the number
    /// detail): the title is set for the back button and VoiceOver, and the bar shows it inline only once the header
    /// has scrolled past `revealAfter` (in the content's `contentSpace` coordinates), so it is never shown twice.
    struct ScrollTitle: ViewModifier {
        let title: String
        let revealAfter: CGFloat

        /// The coordinate space of the scrolled content, where `revealAfter` is measured.
        nonisolated static let contentSpace = "SnapshotContentView.ScrollTitle.content"

        @State private var isRevealed = false

        func body(content: Content) -> some View {
            let threshold = revealAfter
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > threshold
                } action: { _, revealed in
                    isRevealed = revealed
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(.headline)
                            .lineLimit(1)
                            .opacity(isRevealed ? 1 : 0)
                            .animation(.easeInOut(duration: 0.2), value: isRevealed)
                            .accessibilityHidden(!isRevealed)
                    }
                }
        }
    }

    /// A line whose dates and numbers never break across lines ("filed Feb 24, 2026"); VoiceOver reads the line as
    /// given.
    struct WholeNumbersText: View {
        let text: String

        init(_ text: String) {
            self.text = text
        }

        var body: some View {
            Text(MetricCardView.keepingNumbersWhole(text))
                .accessibilityLabel(text)
        }
    }

    /// An uppercase section title, as on the canvas ("KEY NUMBERS · 2025").
    struct SectionHeader: View {
        let text: String

        var body: some View {
            Text(text)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color(Theme.neutralText))
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// "Better than 2024" and "Worse than 2024", each after its dot; stacked when they do not fit on one line.
    struct Legend: View {
        let legend: LegendDisplay

        @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 10

        var body: some View {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { items }
                VStack(alignment: .leading, spacing: 6) { items }
            }
            .font(.caption)
            .foregroundStyle(Color(Theme.neutralText))
        }

        @ViewBuilder
        private var items: some View {
            item(legend.better, color: Theme.betterDot)
            item(legend.worse, color: Theme.worseDot)
        }

        private func item(_ text: String, color: ThemeColor) -> some View {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(color))
                    .frame(width: dotSize, height: dotSize)
                    .accessibilityHidden(true)
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The stage line while a company loads: a spinner and "Reading the numbers…".
    struct StageLine: View {
        let text: String

        var body: some View {
            HStack(spacing: 8) {
                ProgressView()
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote)
            .foregroundStyle(Color(Theme.neutralText))
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
        }
    }

    /// Pull to refresh, only when `isOn`: with it off the scroll view has no refresh control at all.
    struct PullToRefresh: ViewModifier {
        let isOn: Bool
        let action: @MainActor () async -> Void

        func body(content: Content) -> some View {
            if isOn {
                content.refreshable { @MainActor in
                    await action()
                }
            } else {
                content
            }
        }
    }

    /// The short message after a pull to refresh.
    struct Banner: View {
        let text: String

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color(Theme.accent))
                    .accessibilityHidden(true)
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - The "Available offline" badge

/// The canvas's badge under the header, shown while the company's file exists.
struct OfflineBadgeView: View {
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.down.circle.fill")
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color(Theme.accent))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color(Theme.accentTint), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Snapshot") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display())
    }
}

#Preview("Loading") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.loadingDisplay, stageText: PreviewSamples.loadingStage)
    }
}

#Preview("Loading, dark") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.loadingDisplay, stageText: PreviewSamples.loadingStage)
    }
    .preferredColorScheme(.dark)
}

#Preview("Missing numbers, opening lines") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.quillonDisplay)
    }
}

#Preview("Refresh banner") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(), bannerMessage: Copy.SnapshotScreen.refreshFailed)
    }
}

#Preview("Not stated") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(.notStated))
    }
}

#Preview("Waiting for Apple Intelligence") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(.waiting))
    }
}

#Preview("Description not found") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(.descriptionNotFound))
    }
}

#Preview("Failed") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(.failed))
    }
}

#Preview("Not written yet") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display(.notWrittenIdle, isSaved: false))
    }
}

#Preview("Dark") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display())
    }
    .preferredColorScheme(.dark)
}

#Preview("AX5") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.display())
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Loading, AX5") {
    NavigationStack {
        SnapshotContentView(display: PreviewSamples.loadingDisplay, stageText: PreviewSamples.loadingStage)
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
