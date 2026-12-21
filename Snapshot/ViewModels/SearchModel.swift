//
//  SearchModel.swift
//  Snapshot
//
//  The Search screen (spec, UI and UX > Search, and D7): the company list's state, the results of the query with their
//  "Saved" mark, and the recently saved companies for an empty query.
//
//  The view calls `start()` once (in `.task`), `connectivityChanged()` when the phone's online state changes, and
//  `retry()` from the failed state. It sets `query` as the user types: each change starts a search and cancels the one
//  before (no debounce: a search on the index is fast).
//

import Foundation
import Observation

@MainActor @Observable
final class SearchModel {

    /// The state of the company list as the screen shows it.
    nonisolated enum ListState: Equatable, Sendable {
        /// "Loading the company list…"
        case loading
        /// "Connect to the internet once to load the company list." (offline, nothing cached)
        case offlineNoList
        /// "Couldn't load the company list." with Retry.
        case failed
        /// The list is cached: search works offline, and the caption shows.
        case ready
    }

    /// A company of the results, with the listing the snapshot screen opens.
    nonisolated struct ResultRow: Equatable, Sendable, Identifiable {
        let listing: CompanyListing
        let display: SearchRowDisplay
        var id: Int { listing.cik }
    }

    /// A recently saved company, shown under an empty query.
    nonisolated struct RecentRow: Equatable, Sendable, Identifiable {
        let company: SavedCompany
        let display: SearchRowDisplay
        var id: Int { company.cik }
    }

    /// At most this many saved companies under an empty query, the newest first (Saved lists them all).
    static let recentLimit = 5

    /// The text in the search field. Each change starts a new search.
    var query = "" {
        didSet { if query != oldValue { search() } }
    }

    private(set) var listState: ListState = .loading
    /// The listings that answer `searchedQuery`.
    private(set) var listings: [CompanyListing] = []
    /// The query the current `listings` answer; it lags `query` while a search runs.
    private(set) var searchedQuery = ""

    private let directory: any CompanyDirectory
    private let library: Library
    private let connectivity: any Connectivity

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    /// Searches started and not ended yet (a cancelled one runs until its answer comes back), and who waits for none.
    @ObservationIgnored private var runningSearches = 0
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    init(directory: any CompanyDirectory, library: Library, connectivity: any Connectivity) {
        self.directory = directory
        self.library = library
        self.connectivity = connectivity
    }

    // MARK: - What the screen shows

    /// The query is empty (or blank): the screen shows the empty hint and the recent rows.
    var isQueryEmpty: Bool { Self.isBlank(query) }

    /// The canvas's empty hint, under an empty query.
    var emptyHint: String? { isQueryEmpty ? Copy.Search.emptyHint : nil }

    /// "Every company that files with the SEC. Search works offline.", only once the list is cached.
    var caption: String? { listState == .ready ? Copy.Search.caption : nil }

    /// The text of a list state that is not ready; nil when ready.
    var listMessage: String? {
        switch listState {
        case .loading: Copy.Search.loading
        case .offlineNoList: Copy.Search.offlineNoCache
        case .failed: Copy.Search.failed
        case .ready: nil
        }
    }

    /// The failed state offers Retry.
    var showsRetry: Bool { listState == .failed }

    /// One row per company, with the "Saved" mark read from `Library` (so it follows saves and deletes).
    var results: [ResultRow] {
        guard !isQueryEmpty else { return [] }
        return listings.map {
            ResultRow(listing: $0, display: SnapshotPresenter.searchRow(for: $0, isSaved: library.contains(cik: $0.cik)))
        }
    }

    /// The listing of a result row, by its CIK (the row a view reports as tapped). Nil for a recent row: a saved company
    /// opens by its CIK.
    func listing(cik: Int) -> CompanyListing? {
        listings.first { $0.cik == cik }
    }

    /// The recently saved companies, under an empty query only.
    var recentRows: [RecentRow] {
        guard isQueryEmpty else { return [] }
        return library.companies.prefix(Self.recentLimit).map {
            RecentRow(company: $0,
                      display: SnapshotPresenter.recentRow(name: $0.name, ticker: $0.tickers.first,
                                                           fiscalYear: $0.fiscalYear))
        }
    }

    /// The canvas's no-results text shows: the list is ready and the search for this very query found nothing.
    var showsNoResults: Bool {
        listState == .ready && !isQueryEmpty && searchedQuery == query && listings.isEmpty
    }

    // MARK: - The company list

    /// Loads the company list (from the cache, or the SEC when online and the cache is missing or stale).
    func start() async {
        await refreshList(online: connectivity.isOnline)
    }

    /// Retry from the failed state.
    func retry() async {
        await refreshList(online: connectivity.isOnline)
    }

    /// The phone's online state changed. Coming online, the list is refreshed: it loads after an offline or failed
    /// state (D7), and a stale cache is brought up to date; a fresh cache answers at once.
    func connectivityChanged() async {
        guard connectivity.isOnline else { return }
        await refreshList(online: true)
    }

    private func refreshList(online: Bool) async {
        // A ready list stays searchable while it is refreshed.
        if listState != .ready { listState = .loading }
        let state = await directory.refresh(online: online)
        listState = Self.listState(for: state)
        // The list may have been missing when the query was typed: search it again.
        if listState == .ready { search() }
    }

    nonisolated static func listState(for state: DirectoryState) -> ListState {
        switch state {
        case .ready: .ready
        case .failed(.offline): .offlineNoList
        case .failed: .failed
        case .empty, .loading: .loading
        }
    }

    // MARK: - Search

    /// Starts a search for the current query and cancels the one before: an older answer never replaces a newer one.
    private func search() {
        searchTask?.cancel()
        let query = self.query
        guard !Self.isBlank(query) else {
            searchTask = nil
            listings = []
            searchedQuery = query
            return
        }
        runningSearches += 1
        searchTask = Task {
            defer { searchEnded() }
            let found = await directory.search(query, limit: CompanySearch.maximumResults)
            guard !Task.isCancelled else { return }
            listings = found
            searchedQuery = query
        }
    }

    private func searchEnded() {
        runningSearches -= 1
        guard runningSearches == 0 else { return }
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Waits until every search started so far has ended, cancelled ones included; tests await it.
    func searchFinished() async {
        guard runningSearches > 0 else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    private nonisolated static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
