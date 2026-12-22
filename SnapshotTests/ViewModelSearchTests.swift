//
//  ViewModelSearchTests.swift
//  SnapshotTests
//
//  SearchModel (spec, UI and UX > Search, D7, and Tests > The view models): the list states (loading, offline with no
//  cache, failed and retry, ready with its caption), the reload when the phone comes online, no results, the "Saved"
//  mark, the recent rows under an empty query, and an older search never replacing a newer one. Made-up companies.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("View models: Search", .timeLimit(.minutes(1)))
@MainActor
struct ViewModelSearchTests {

    typealias Samples = CoordinatorSamples

    struct Setup {
        let model: SearchModel
        let directory: CoordinatorFakeDirectory
        let store: CoordinatorFakeStore
        let library: Library
        let connectivity: FixedConnectivity
    }

    func make(results: [DirectoryState] = [.ready(Samples.earlier)], saved: [CompanySnapshot] = [],
              online: Bool = true) async -> Setup {
        let directory = CoordinatorFakeDirectory(results: results)
        let store = CoordinatorFakeStore(saved)
        let library = Library(store: store)
        await library.load()
        let connectivity = FixedConnectivity(isOnline: online)
        let model = SearchModel(directory: directory, library: library, connectivity: connectivity)
        return Setup(model: model, directory: directory, store: store, library: library, connectivity: connectivity)
    }

    // MARK: - List states

    @Test("Loading while the list loads, then ready with the caption")
    func loadingThenReady() async {
        let setup = await make()
        let gate = CoordinatorGate()
        await setup.directory.hold(refresh: gate)
        let model = setup.model
        #expect(model.listState == .loading)

        let starting = Task { await model.start() }
        await gate.arrived()
        #expect(model.listState == .loading)
        #expect(model.listMessage == Copy.Search.loading)
        #expect(model.caption == nil, "the caption shows only once the list is cached")
        #expect(!model.showsRetry)

        gate.open()
        await starting.value
        #expect(model.listState == .ready)
        #expect(model.caption == Copy.Search.caption)
        #expect(model.listMessage == nil)
        #expect(await setup.directory.refreshes == [true])
    }

    @Test("Offline with no cache, then the list loads by itself once online")
    func offlineNoCache() async {
        let setup = await make(results: [.failed(.offline)], online: false)
        let model = setup.model
        await model.start()
        #expect(model.listState == .offlineNoList)
        #expect(model.listMessage == Copy.Search.offlineNoCache)
        #expect(model.caption == nil)
        #expect(!model.showsRetry)
        #expect(await setup.directory.refreshes == [false])

        await setup.directory.script(results: [.ready(Samples.now)])
        setup.connectivity.isOnline = true
        await model.connectivityChanged()
        #expect(model.listState == .ready)
        #expect(model.caption == Copy.Search.caption)
        #expect(await setup.directory.refreshes == [false, true])
    }

    @Test("Going offline does not refresh the list; coming online refreshes a ready one in place")
    func connectivityChanges() async {
        let setup = await make()
        let model = setup.model
        await model.start()
        setup.connectivity.isOnline = false
        await model.connectivityChanged()
        #expect(await setup.directory.refreshes == [true])

        let gate = CoordinatorGate()
        await setup.directory.hold(refresh: gate)
        setup.connectivity.isOnline = true
        let refreshing = Task { await model.connectivityChanged() }
        await gate.arrived()
        #expect(model.listState == .ready, "a ready list stays searchable while it is refreshed")
        gate.open()
        await refreshing.value
        #expect(await setup.directory.refreshes == [true, true])
    }

    @Test("Failed, with Retry, then ready")
    func failedThenRetry() async {
        let setup = await make(results: [.failed(.http(500)), .ready(Samples.now)])
        let model = setup.model
        await model.start()
        #expect(model.listState == .failed)
        #expect(model.listMessage == Copy.Search.failed)
        #expect(model.showsRetry)
        #expect(model.caption == nil)

        await model.retry()
        #expect(model.listState == .ready)
        #expect(!model.showsRetry)
        #expect(model.caption == Copy.Search.caption)
        #expect(await setup.directory.refreshes == [true, true])
    }

    @Test("Each directory state maps to its list state")
    func listStateMapping() {
        #expect(SearchModel.listState(for: .empty) == .loading)
        #expect(SearchModel.listState(for: .loading) == .loading)
        #expect(SearchModel.listState(for: .ready(Samples.now)) == .ready)
        #expect(SearchModel.listState(for: .failed(.offline)) == .offlineNoList)
        #expect(SearchModel.listState(for: .failed(.blocked)) == .failed)
        #expect(SearchModel.listState(for: .failed(.badData)) == .failed)
    }

    // MARK: - Results

    @Test("No results shows the canvas's text only for a finished search of this query")
    func noResults() async {
        let setup = await make()
        let model = setup.model
        await model.start()

        model.query = "zzzz"
        await model.searchFinished()
        #expect(model.results.isEmpty)
        #expect(model.showsNoResults)
        #expect(model.emptyHint == nil)

        model.query = "north"
        #expect(!model.showsNoResults, "not while the new search runs")
        await model.searchFinished()
        #expect(model.results.map(\.listing) == [Samples.northvale, Samples.northwick])
        #expect(!model.showsNoResults)
    }

    @Test("A query typed before the list is ready is searched once it is")
    func queryBeforeReady() async {
        let setup = await make(results: [.failed(.http(500)), .ready(Samples.now)])
        let model = setup.model
        await model.start()
        model.query = "quill"
        await model.searchFinished()
        #expect(model.results.isEmpty)
        #expect(!model.showsNoResults, "no no-results text while the list is not ready")

        await model.retry()
        await model.searchFinished()
        #expect(model.results.map(\.listing) == [Samples.quillon])
    }

    @Test("Each row has the presenter's text and the Saved mark, which follows a delete")
    func savedMark() async throws {
        let saved = Samples.snapshot(Samples.northvale)
        let setup = await make(saved: [saved])
        let model = setup.model
        await model.start()
        model.query = "north"
        await model.searchFinished()

        let rows = model.results
        try #require(rows.count == 2)
        #expect(rows[0].display == SnapshotPresenter.searchRow(for: Samples.northvale, isSaved: true))
        #expect(rows[0].display.savedMark == Copy.Search.savedMark)
        #expect(rows[1].display == SnapshotPresenter.searchRow(for: Samples.northwick, isSaved: false))
        #expect(rows[1].id == Samples.northwick.cik)

        setup.library.didDelete(cik: Samples.northvale.cik)
        #expect(model.results[0].display.savedMark == nil)
    }

    @Test("A tapped result's listing is found by its CIK; a company not in the results has none")
    func listingByCIK() async {
        let setup = await make()
        let model = setup.model
        await model.start()
        model.query = "north"
        await model.searchFinished()
        #expect(model.listing(cik: Samples.northwick.cik) == Samples.northwick)
        #expect(model.listing(cik: Samples.quillon.cik) == nil)
        model.query = ""
        #expect(model.listing(cik: Samples.northwick.cik) == nil)
    }

    @Test("An empty query shows the hint and the recently saved companies, newest first")
    func recentRows() async throws {
        let older = Samples.snapshot(Samples.northvale, savedAt: Samples.earlier)
        let newer = Samples.snapshot(Samples.larkspur, savedAt: Samples.now)
        let setup = await make(saved: [older, newer])
        let model = setup.model
        await model.start()

        #expect(model.isQueryEmpty)
        #expect(model.emptyHint == Copy.Search.emptyHint)
        #expect(model.results.isEmpty)
        #expect(!model.showsNoResults)
        #expect(model.recentRows.map(\.display) == [
            SnapshotPresenter.recentRow(name: "Larkspur Freight", ticker: "LKSW", fiscalYear: 2025),
            SnapshotPresenter.recentRow(name: "Northvale Instruments", ticker: "NVLI", fiscalYear: 2025),
        ])
        #expect(model.recentRows.first?.display.subtitle == "LKSW · Annual report 2025")
        #expect(model.recentRows.map(\.id) == [Samples.larkspur.cik, Samples.northvale.cik])

        model.query = "nor"
        #expect(model.recentRows.isEmpty)
        #expect(model.emptyHint == nil)
        model.query = "   "
        #expect(model.isQueryEmpty, "a blank query counts as empty")
        #expect(model.recentRows.count == 2)
    }

    @Test("At most five recent rows")
    func recentLimit() async {
        let snapshots = (0..<7).map { offset in
            Samples.snapshot(CompanyListing(cik: 9_900_200 + offset, name: "Harrowgate Mills \(offset)",
                                            tickers: ["HGM\(offset)"], exchange: nil),
                             savedAt: Samples.earlier.addingTimeInterval(Double(offset)))
        }
        let setup = await make(saved: snapshots)
        #expect(setup.model.recentRows.count == SearchModel.recentLimit)
        #expect(setup.model.recentRows.first?.company.cik == 9_900_206)
    }

    @Test("A newer query wins over an older search that answers later")
    func newerQueryWins() async {
        let setup = await make()
        let model = setup.model
        await model.start()
        let slow = CoordinatorGate(releasesOnCancel: false)
        await setup.directory.hold(search: "nor", at: slow)

        model.query = "nor"
        await slow.arrived()
        model.query = "quill"
        while model.searchedQuery != "quill" { await Task.yield() }
        #expect(model.results.map(\.listing) == [Samples.quillon])

        slow.open()
        await model.searchFinished()
        #expect(model.results.map(\.listing) == [Samples.quillon], "the cancelled search's answer is dropped")
        #expect(model.searchedQuery == "quill")
        #expect(await setup.directory.searches.suffix(2) == ["nor", "quill"])
    }

    @Test("Clearing the query clears the results at once")
    func clearQuery() async {
        let setup = await make()
        let model = setup.model
        await model.start()
        model.query = "north"
        await model.searchFinished()
        #expect(!model.results.isEmpty)
        model.query = ""
        #expect(model.results.isEmpty)
        #expect(model.listings.isEmpty)
        #expect(!model.showsNoResults)
    }
}
