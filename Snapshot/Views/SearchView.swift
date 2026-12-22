//
//  SearchView.swift
//  Snapshot
//
//  The Search screen's content (spec, UI and UX: Search; the canvas's Search board). It takes plain values: the query,
//  the state of the company list, the rows and the actions. The wiring step's screen view reads the view model, wraps
//  this in a NavigationStack and supplies the destination through `onSelect`.
//

import SwiftUI

struct SearchContentView: View {

    /// The SEC's company list: loading, offline with no cached copy, failed (Retry), or ready. The caption shows only
    /// once the list is cached (`ready(caption: Copy.Search.caption)`).
    enum ListState: Equatable {
        case loading, offlineNoList, failed, ready(caption: String?)
    }

    /// A row and the company it opens (the CIK).
    struct Row: Identifiable, Equatable {
        let id: Int
        let display: SearchRowDisplay
    }

    /// What the screen shows for its inputs (spec, UI and UX: Search). Pure, so its rules are tested:
    /// - the caption only once the list is cached (`ready(caption:)` with a caption);
    /// - the list's state line while it can't be searched;
    /// - with an empty (or blank) query: the empty hint once the list is ready, and the saved companies;
    /// - with a query: the no-results text only when the list is ready and nothing was found, else the results.
    struct Parts: Equatable {
        let caption: String?
        let listStateLine: ListStateView.State?
        let showsEmptyHint: Bool
        let showsRecent: Bool
        let showsNoResults: Bool
        let showsResults: Bool

        init(query: String, listState: ListState, rowCount: Int, recentCount: Int, showsNoResults: Bool) {
            let isQueryEmpty = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let isReady: Bool
            switch listState {
            case .ready(let caption):
                isReady = true
                self.caption = caption
                listStateLine = nil
            case .loading:
                isReady = false
                caption = nil
                listStateLine = .loading
            case .offlineNoList:
                isReady = false
                caption = nil
                listStateLine = .offlineNoList
            case .failed:
                isReady = false
                caption = nil
                listStateLine = .failed
            }
            showsEmptyHint = isQueryEmpty && isReady
            showsRecent = isQueryEmpty && recentCount > 0
            self.showsNoResults = !isQueryEmpty && isReady && showsNoResults && rowCount == 0
            showsResults = !isQueryEmpty && rowCount > 0
        }
    }

    @Binding var query: String
    let listState: ListState
    /// The companies found for the query (`SnapshotPresenter.searchRow`).
    let rows: [Row]
    /// The saved companies, shown under "Saved on this iPhone" while the query is empty (`SnapshotPresenter.recentRow`).
    let recentRows: [Row]
    /// True when the query found no company: the canvas's no-results text.
    let showsNoResults: Bool
    /// A row was tapped, with its CIK; it opens the company.
    let onSelect: (Int) -> Void
    /// The list failed and Retry was tapped.
    let onRetry: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let parts = Parts(query: query, listState: listState, rowCount: rows.count, recentCount: recentRows.count,
                          showsNoResults: showsNoResults)
        List {
            if let caption = parts.caption {
                plainRow {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(Color(Theme.neutralText))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let line = parts.listStateLine {
                plainRow { ListStateView(state: line, onRetry: line == .failed ? onRetry : nil) }
            }
            if parts.showsEmptyHint {
                hint(Copy.Search.emptyHint)
            }
            if parts.showsRecent {
                Section {
                    ForEach(recentRows) { row in
                        rowButton(row)
                    }
                } header: {
                    // The canvas's secondary colour, which keeps 4.5:1 (the system header grey does not).
                    Text(Copy.Search.savedHeading)
                        .foregroundStyle(Color(Theme.neutralText))
                }
            }
            if parts.showsNoResults {
                hint(Copy.Search.noResults)
            }
            if parts.showsResults {
                Section {
                    ForEach(rows) { row in
                        rowButton(row)
                    }
                } header: {
                    // The canvas's secondary colour, which keeps 4.5:1 (the system header grey does not).
                    Text(Copy.Search.resultsHeading)
                        .foregroundStyle(Color(Theme.neutralText))
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 8, for: .scrollContent)
        .navigationTitle(Copy.Search.title)
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(Copy.Search.prompt))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .tint(Color(Theme.accent))
    }

    // MARK: Parts

    /// The empty hint or the no-results text, on the screen's background.
    private func hint(_ text: String) -> some View {
        plainRow {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color(Theme.neutralText))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A row with no card behind it, aligned with the section headers.
    private func plainRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Section {
            content()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        }
    }

    /// One company: the name, the ticker and exchange, the "Saved" mark and a disclosure chevron.
    private func rowButton(_ row: Row) -> some View {
        Button {
            onSelect(row.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.display.title)
                        .font(.body)
                        .foregroundStyle(Color.primary)
                    if let subtitle = row.display.subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(Color(Theme.neutralText))
                    }
                    if dynamicTypeSize.isAccessibilitySize, let mark = row.display.savedMark {
                        SavedMarkView(text: mark)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize, let mark = row.display.savedMark {
                    SavedMarkView(text: mark)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(row.display.accessibilityLabel)
    }
}

// MARK: - Previews

#if DEBUG
extension SearchContentView {
    /// Made-up rows for the previews and the render test: the canvas's fictional companies, CIKs from 9,900,101.
    enum PreviewData {
        static let listings: [CompanyListing] = [
            CompanyListing(cik: 9_900_101, name: "Northvale Instruments", tickers: ["NVLI"], exchange: "Nasdaq"),
            CompanyListing(cik: 9_900_102, name: "Northwick Biolabs", tickers: ["NWBL"], exchange: "NYSE"),
            CompanyListing(cik: 9_900_103, name: "Northgale Freight", tickers: ["NGFR"], exchange: "NYSE"),
            CompanyListing(cik: 9_900_104, name: "Northmere Bancshares", tickers: ["NMBK"], exchange: "Nasdaq"),
            CompanyListing(cik: 9_900_105, name: "Halvard Systems", tickers: ["HALV", "HALVW"], exchange: nil),
        ]

        /// Northwick Biolabs is saved, so its row carries the mark.
        static let savedCIKs: Set<Int> = [9_900_102]

        static let rows: [Row] = listings.map { listing in
            Row(id: listing.cik,
                display: SnapshotPresenter.searchRow(for: listing, isSaved: savedCIKs.contains(listing.cik)))
        }

        static let recentRows: [Row] = [
            Row(id: 9_900_106, display: SnapshotPresenter.recentRow(name: "Larkspur Software", ticker: "LKSW",
                                                                    fiscalYear: 2025)),
            Row(id: 9_900_107, display: SnapshotPresenter.recentRow(name: "Pinecrest Utilities", ticker: "PCUT",
                                                                    fiscalYear: 2025)),
            Row(id: 9_900_102, display: SnapshotPresenter.recentRow(name: "Northwick Biolabs", ticker: "NWBL",
                                                                    fiscalYear: 2025)),
        ]

        /// The states of the screen, by name.
        enum Sample: String, CaseIterable, Identifiable {
            case empty = "Empty", results = "Results", noResults = "NoResults", loading = "Loading",
                 offline = "Offline", failed = "Failed"
            var id: String { rawValue }
        }

        /// The screen in one state, inside a NavigationStack so the title and the search field draw.
        static func screen(_ sample: Sample) -> some View {
            let query: String
            let state: ListState
            var rows: [Row] = []
            var noResults = false
            switch sample {
            case .empty:
                query = ""
                state = .ready(caption: Copy.Search.caption)
            case .results:
                query = "north"
                state = .ready(caption: Copy.Search.caption)
                rows = Self.rows
            case .noResults:
                query = "zzq"
                state = .ready(caption: Copy.Search.caption)
                noResults = true
            case .loading:
                query = ""
                state = .loading
            case .offline:
                query = ""
                state = .offlineNoList
            case .failed:
                query = ""
                state = .failed
            }
            return NavigationStack {
                SearchContentView(query: .constant(query), listState: state, rows: rows,
                                  recentRows: sample == .loading || sample == .failed ? [] : recentRows,
                                  showsNoResults: noResults, onSelect: { _ in }, onRetry: {})
            }
        }
    }
}

#Preview("Search · empty") { SearchContentView.PreviewData.screen(.empty) }
#Preview("Search · empty · dark") { SearchContentView.PreviewData.screen(.empty).preferredColorScheme(.dark) }
#Preview("Search · empty · AX5") { SearchContentView.PreviewData.screen(.empty).dynamicTypeSize(.accessibility5) }
#Preview("Search · results") { SearchContentView.PreviewData.screen(.results) }
#Preview("Search · results · dark") { SearchContentView.PreviewData.screen(.results).preferredColorScheme(.dark) }
#Preview("Search · results · AX5") { SearchContentView.PreviewData.screen(.results).dynamicTypeSize(.accessibility5) }
#Preview("Search · no results") { SearchContentView.PreviewData.screen(.noResults) }
#Preview("Search · no results · dark") { SearchContentView.PreviewData.screen(.noResults).preferredColorScheme(.dark) }
#Preview("Search · no results · AX5") { SearchContentView.PreviewData.screen(.noResults).dynamicTypeSize(.accessibility5) }
#Preview("Search · loading") { SearchContentView.PreviewData.screen(.loading) }
#Preview("Search · loading · dark") { SearchContentView.PreviewData.screen(.loading).preferredColorScheme(.dark) }
#Preview("Search · loading · AX5") { SearchContentView.PreviewData.screen(.loading).dynamicTypeSize(.accessibility5) }
#Preview("Search · offline, no list") { SearchContentView.PreviewData.screen(.offline) }
#Preview("Search · offline, no list · dark") { SearchContentView.PreviewData.screen(.offline).preferredColorScheme(.dark) }
#Preview("Search · offline, no list · AX5") { SearchContentView.PreviewData.screen(.offline).dynamicTypeSize(.accessibility5) }
#Preview("Search · failed") { SearchContentView.PreviewData.screen(.failed) }
#Preview("Search · failed · dark") { SearchContentView.PreviewData.screen(.failed).preferredColorScheme(.dark) }
#Preview("Search · failed · AX5") { SearchContentView.PreviewData.screen(.failed).dynamicTypeSize(.accessibility5) }
#endif
