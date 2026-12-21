//
//  StateViews.swift
//  Snapshot
//
//  The small state views shared by the screens (spec, UI and UX: Search's list states, Edge states, the loading stage
//  line): EdgeStateView, ListStateView, LoadingStageView and SavedMarkView. They take plain values only; every string
//  comes from Copy and every colour from Theme or the system's grouped backgrounds.
//

import SwiftUI

// MARK: - Edge state

/// A company that can't be shown: offline and not saved, no annual report, a foreign filer, a fund, numbers not ready,
/// the SEC limiting requests, or another network error. Styled like the canvas's EdgeStates board: a centred card with
/// a symbol, a title, the message, a full-width action (Retry or OK) and an optional footnote.
struct EdgeStateView: View {

    /// `.screen` fills the screen (grouped background, scrolls, the card centred when it fits); `.card` is the card
    /// alone, for a caller that already scrolls.
    enum Layout: Equatable {
        case screen, card
    }

    let state: Copy.EdgeState
    let systemImage: String
    let footnote: String?
    let layout: Layout
    let onAction: (() -> Void)?

    /// - Parameters:
    ///   - state: the copy, from `Copy.Edge.state(for:companyName:)` or `Copy.Edge.offline(companyName:)`.
    ///   - systemImage: an SF Symbol; nil picks the symbol of the state.
    ///   - footnote: a line under the action, such as `Copy.Offline.savedCompaniesStillWork(count:)`.
    ///   - onAction: the Retry or OK action. The button shows only when the state has an action and this is not nil.
    init(state: Copy.EdgeState, systemImage: String? = nil, footnote: String? = nil, layout: Layout = .screen,
         onAction: (() -> Void)?) {
        self.state = state
        self.systemImage = systemImage ?? Self.symbol(for: state)
        self.footnote = footnote
        self.layout = layout
        self.onAction = onAction
    }

    /// A failed build (spec, Edge states): its copy, its symbol and, when the phone was offline, the canvas's line
    /// "Your N saved companies still work offline." under OK.
    /// - Parameters:
    ///   - error: the build's error.
    ///   - companyName: the company that was opened, for the offline text.
    ///   - savedCount: the number of saved companies, for the offline footnote (none when 0).
    ///   - onAction: Retry (numbers not ready, the SEC limiting requests, other network errors) or OK (offline).
    init(error: BuildError, companyName: String, savedCount: Int = 0, layout: Layout = .screen,
         onAction: (() -> Void)?) {
        let isOffline = error == .network(.offline)
        self.init(state: Copy.Edge.state(for: error, companyName: companyName),
                  systemImage: Self.symbol(for: error),
                  footnote: isOffline ? Copy.Offline.savedCompaniesStillWork(count: savedCount) : nil,
                  layout: layout, onAction: onAction)
    }

    /// Opening a company that is not saved while offline (no build starts): the canvas's offline text, OK, and the
    /// saved-companies footnote.
    init(offlineCompanyName companyName: String, savedCount: Int = 0, layout: Layout = .screen,
         onAction: (() -> Void)?) {
        self.init(error: .network(.offline), companyName: companyName, savedCount: savedCount, layout: layout,
                  onAction: onAction)
    }

    /// The title of the button (Retry or OK): shown only when the state has an action and the caller gave one.
    var actionTitle: String? {
        onAction == nil ? nil : state.actionTitle
    }

    var body: some View {
        switch layout {
        case .card:
            card
        case .screen:
            ScrollView {
                card
                    .padding(16)
                    .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(.systemGroupedBackground))
            .tint(Color(Theme.accent))
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(state.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            Text(state.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            if let actionTitle, let onAction {
                Button(action: onAction) {
                    Text(actionTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 12))
                .tint(Color(Self.prominentButtonTint))
                .padding(.top, 16)
            }
            if let footnote {
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The fill of the prominent buttons of these views (Retry, OK, Get started, Search for a company): the light
    /// accent in both modes, so the white label keeps at least 4.5:1 in dark mode too. On the dark accent (#4DA3FF) a
    /// white label has only about 2.6:1. Built from `Theme.accent`, so no new colour value.
    nonisolated static let prominentButtonTint = ThemeColor(
        light: Theme.accent.light.hex, dark: Theme.accent.light.hex,
        lightIncreasedContrast: Theme.accent.lightIncreasedContrast.hex,
        darkIncreasedContrast: Theme.accent.lightIncreasedContrast.hex)

    /// The symbol of a build error.
    static func symbol(for error: BuildError) -> String {
        switch error {
        case .network(.offline): "wifi.slash"
        case .noAnnualReport: "doc.text.magnifyingglass"
        case .foreignFiler, .unsupportedFiler: "doc.questionmark"
        case .numbersNotReady: "clock.arrow.circlepath"
        case .network(.blocked): "hourglass"
        case .network: "wifi.exclamationmark"
        }
    }

    /// The symbol of a state given as copy, matched by its title (the copy carries no other kind).
    static func symbol(for state: Copy.EdgeState) -> String {
        switch state.title {
        case Copy.Offline.title: symbol(for: .network(.offline))
        case Copy.Edge.noAnnualReportTitle: symbol(for: .noAnnualReport)
        case Copy.Edge.notSupportedTitle: symbol(for: .unsupportedFiler)
        case Copy.Edge.numbersNotReadyTitle: symbol(for: .numbersNotReady)
        case Copy.Edge.blockedTitle: symbol(for: .network(.blocked))
        case Copy.Edge.networkTitle: symbol(for: .network(.badData))
        default: fallbackSymbol
        }
    }

    /// The symbol of a state whose title matches no known kind.
    static let fallbackSymbol = "exclamationmark.circle"
}

// MARK: - Company list state (Search)

/// The state of the SEC's company list while it can't be searched: loading, offline with no cached copy, or failed
/// with Retry. Drawn as a line of text on the screen's background, like the canvas's caption.
struct ListStateView: View {

    enum State: Equatable {
        case loading, offlineNoList, failed
    }

    let state: State
    let onRetry: (() -> Void)?

    init(state: State, onRetry: (() -> Void)? = nil) {
        self.state = state
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(message)
            } icon: {
                icon
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(message)

            if showsRetry, let onRetry {
                // The frame and the shape sit inside the label: a frame outside a button does not widen what can
                // be tapped, and the target must be at least 44 x 44 points.
                Button(action: onRetry) {
                    Text(Copy.retry)
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(Color(Theme.accent))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Retry shows only in the failed state, and only when the caller gave the action.
    var showsRetry: Bool {
        state == .failed && onRetry != nil
    }

    private var message: String {
        switch state {
        case .loading: Copy.Search.loading
        case .offlineNoList: Copy.Search.offlineNoCache
        case .failed: Copy.Search.failed
        }
    }

    /// The symbol of a state; nil while loading, which shows a spinner.
    static func systemImage(for state: State) -> String? {
        switch state {
        case .loading: nil
        case .offlineNoList: "wifi.slash"
        case .failed: "exclamationmark.triangle"
        }
    }

    @ViewBuilder private var icon: some View {
        if let name = Self.systemImage(for: state) {
            Image(systemName: name)
        } else {
            ProgressView().tint(Color.secondary)
        }
    }
}

// MARK: - Loading stage

/// The stage line while a snapshot loads ("Reading the numbers…"): a small spinner and the text.
struct LoadingStageView: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            ProgressView()
                .tint(Color.secondary)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

// MARK: - Saved mark

/// The "Saved" mark of a search row: accent text on the accent tint, sized by its padding.
struct SavedMarkView: View {
    let text: String

    @ScaledMetric(relativeTo: .caption) private var horizontalPadding = 8
    @ScaledMetric(relativeTo: .caption) private var verticalPadding = 3

    init(text: String = Copy.Search.savedMark) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(Theme.accent))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(Color(Theme.accentTint), in: Capsule())
    }
}

// MARK: - Previews

#if DEBUG
extension EdgeStateView {
    /// Made-up states for the previews and the render test (the canvas's fictional companies).
    enum PreviewData {
        static let companyName = "Northwick Biolabs"

        /// The canvas's "Your 3 saved companies still work offline."
        static let savedCount = 3

        struct Sample: Identifiable {
            let name: String
            let error: BuildError
            var id: String { name }
        }

        /// Every edge state of the spec, with a name for each. "Offline" stands for both offline cases: a company
        /// opened offline that is not saved, and `network(.offline)` during a build (the same copy).
        static let states: [Sample] = [
            Sample(name: "Offline", error: .network(.offline)),
            Sample(name: "NoAnnualReport", error: .noAnnualReport),
            Sample(name: "ForeignFiler", error: .foreignFiler("20-F")),
            Sample(name: "UnsupportedFiler", error: .unsupportedFiler),
            Sample(name: "NumbersNotReady", error: .numbersNotReady),
            Sample(name: "Blocked", error: .network(.blocked)),
            Sample(name: "Network", error: .network(.http(500))),
        ]

        /// The screen of one state, by its name in `states`.
        static func screen(_ name: String) -> EdgeStateView {
            let error = states.first { $0.name == name }?.error ?? states[0].error
            return EdgeStateView(error: error, companyName: companyName, savedCount: savedCount, onAction: {})
        }

        /// Every state as a card, one under the other.
        static var gallery: some View {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(states) { item in
                        EdgeStateView(error: item.error, companyName: companyName, savedCount: savedCount,
                                      layout: .card, onAction: {})
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
        }
    }
}

extension ListStateView {
    /// The three list states and the other small views, stacked, for the previews and the render test.
    enum PreviewData {
        static var gallery: some View {
            List {
                Section {
                    ListStateView(state: .loading)
                    ListStateView(state: .offlineNoList)
                    ListStateView(state: .failed, onRetry: {})
                }
                Section {
                    LoadingStageView(text: Copy.SnapshotScreen.stage(.findingReport) ?? "")
                    LoadingStageView(text: Copy.SnapshotScreen.stage(.readingNumbers) ?? "")
                    LoadingStageView(text: Copy.SnapshotScreen.stage(.readingDescription) ?? "")
                    LoadingStageView(text: Copy.SnapshotScreen.stage(.writingSummary) ?? "")
                }
                Section {
                    HStack {
                        Text(verbatim: "Northvale Instruments")
                        Spacer()
                        SavedMarkView()
                    }
                }
            }
        }
    }
}

#Preview("Edge · offline") { EdgeStateView.PreviewData.screen("Offline") }
#Preview("Edge · offline · dark") { EdgeStateView.PreviewData.screen("Offline").preferredColorScheme(.dark) }
#Preview("Edge · offline · AX5") {
    EdgeStateView.PreviewData.screen("Offline").environment(\.dynamicTypeSize, .accessibility5)
}
#Preview("Edge · numbers not ready") { EdgeStateView.PreviewData.screen("NumbersNotReady") }
#Preview("Edge · numbers not ready · dark") {
    EdgeStateView.PreviewData.screen("NumbersNotReady").preferredColorScheme(.dark)
}
#Preview("Edge · numbers not ready · AX5") {
    EdgeStateView.PreviewData.screen("NumbersNotReady").environment(\.dynamicTypeSize, .accessibility5)
}
#Preview("Edge · every state") { EdgeStateView.PreviewData.gallery }
#Preview("Edge · every state · dark") { EdgeStateView.PreviewData.gallery.preferredColorScheme(.dark) }
#Preview("Edge · every state · AX5") {
    EdgeStateView.PreviewData.gallery.environment(\.dynamicTypeSize, .accessibility5)
}
#Preview("List states") { ListStateView.PreviewData.gallery }
#Preview("List states · dark") { ListStateView.PreviewData.gallery.preferredColorScheme(.dark) }
#Preview("List states · AX5") {
    ListStateView.PreviewData.gallery.environment(\.dynamicTypeSize, .accessibility5)
}
#endif
