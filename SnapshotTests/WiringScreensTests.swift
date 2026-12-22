//
//  WiringScreensTests.swift
//  SnapshotTests
//
//  The wiring of the screens: the routes a tab pushes, the two tabs, the mapping of Search's list state to the content
//  view's, the offline footnote of the snapshot's edge state, the prominent fill moved into Theme, the preview
//  environment (no request, a whole flow from Search to the number detail on fakes), and no literal English in the
//  wiring files. Made-up companies only.
//

import Foundation
@testable import Snapshot
import Testing
import UIKit

// MARK: - Routes and tabs

@Suite("Wiring: routes and tabs")
@MainActor
struct WiringRouteTests {

    static let listing = CompanyListing(cik: 9_900_101, name: "Northvale Instruments", tickers: ["NVLI"],
                                        exchange: "Nasdaq")

    @Test("Each route names its company")
    func cik() {
        #expect(Route.snapshot(cik: 9_900_101, listing: Self.listing).cik == 9_900_101)
        #expect(Route.snapshot(cik: 9_900_102, listing: nil).cik == 9_900_102)
        #expect(Route.metric(cik: 9_900_103, key: .revenue).cik == 9_900_103)
        #expect(Route.allNumbers(cik: 9_900_104).cik == 9_900_104)
    }

    @Test("Routes are values: equal routes hash alike, different ones are told apart")
    func values() {
        let routes: [Route] = [
            .snapshot(cik: 9_900_101, listing: Self.listing), .snapshot(cik: 9_900_101, listing: nil),
            .metric(cik: 9_900_101, key: .revenue), .metric(cik: 9_900_101, key: .netIncome),
            .metric(cik: 9_900_102, key: .revenue), .allNumbers(cik: 9_900_101), .allNumbers(cik: 9_900_102),
        ]
        #expect(Set(routes).count == routes.count)
        #expect(Set(routes + routes).count == routes.count)
        #expect(Route.metric(cik: 9_900_101, key: .revenue) == .metric(cik: 9_900_101, key: .revenue))
    }

    @Test("A Search result row opens with its listing; a recent (saved) row opens by its CIK alone")
    func searchRows() {
        #expect(Route.searchRow(cik: 9_900_101, listing: Self.listing) == .snapshot(cik: 9_900_101,
                                                                                    listing: Self.listing))
        #expect(Route.searchRow(cik: 9_900_106, listing: nil) == .snapshot(cik: 9_900_106, listing: nil))
        // A listing of another company is never attached.
        #expect(Route.searchRow(cik: 9_900_102, listing: Self.listing) == .snapshot(cik: 9_900_102, listing: nil))
    }

    @Test("Saved's \"Search for a company\" lands on the search field, whatever Search still showed; Saved keeps its stack")
    func showSearch() {
        let pushed = Route.snapshot(cik: 9_900_150, listing: nil)
        var navigation = RootNavigation(tab: .saved)
        navigation.searchPath = [pushed, .metric(cik: 9_900_150, key: .revenue)]
        navigation.savedPath = [.allNumbers(cik: 9_900_151)]
        navigation.showSearch()
        #expect(navigation.tab == .search)
        #expect(navigation.searchPath.isEmpty)
        #expect(navigation.savedPath == [.allNumbers(cik: 9_900_151)])
    }

    @Test("The two tabs: Search then Saved, titled from Copy, with symbols that exist")
    func tabs() {
        #expect(AppTab.allCases == [.search, .saved])
        #expect(AppTab.search.title == Copy.Tabs.search)
        #expect(AppTab.saved.title == Copy.Tabs.saved)
        #expect(AppTab.search.systemImage == "magnifyingglass")
        for tab in AppTab.allCases {
            #expect(UIImage(systemName: tab.systemImage) != nil, "\(tab.systemImage)")
        }
    }
}

// MARK: - Search's list state

@Suite("Wiring: Search's list state")
@MainActor
struct WiringListStateTests {

    @Test("Each model state maps to the view's, and ready carries the caption")
    func mapping() {
        typealias ViewState = SearchContentView.ListState
        #expect(ViewState(.loading, caption: nil) == .loading)
        #expect(ViewState(.offlineNoList, caption: nil) == .offlineNoList)
        #expect(ViewState(.failed, caption: nil) == .failed)
        #expect(ViewState(.ready, caption: Copy.Search.caption) == .ready(caption: Copy.Search.caption))
        #expect(ViewState(.ready, caption: nil) == .ready(caption: nil))
        // A caption given with a state that is not ready is never shown.
        #expect(ViewState(.loading, caption: Copy.Search.caption) == .loading)
    }

    @Test("Through the model: the caption shows only once the list is cached")
    func throughModel() async {
        let cases: [(DirectoryState, SearchContentView.ListState)] = [
            (.ready(Date(timeIntervalSince1970: 1_796_083_200)), .ready(caption: Copy.Search.caption)),
            (.failed(.offline), .offlineNoList), (.failed(.blocked), .failed), (.loading, .loading),
        ]
        for (directoryState, expected) in cases {
            let model = SearchModel(directory: CoordinatorFakeDirectory(results: [directoryState]),
                                    library: Library(store: CoordinatorFakeStore()),
                                    connectivity: FixedConnectivity(isOnline: true))
            await model.start()
            #expect(SearchContentView.ListState(model.listState, caption: model.caption) == expected,
                    "\(directoryState)")
        }
    }
}

// MARK: - The snapshot screen's edge state

@Suite("Wiring: the snapshot's edge state")
@MainActor
struct WiringEdgeStateTests {

    @Test("Offline and not saved: the canvas's line about the saved companies, none when nothing is saved")
    func offlineFootnote() {
        let offline = Copy.Edge.offline(companyName: "Northwick Biolabs")
        #expect(SnapshotScreen.footnote(for: offline, savedCount: 3) == Copy.Offline.savedCompaniesStillWork(count: 3))
        #expect(SnapshotScreen.footnote(for: offline, savedCount: 1) == Copy.Offline.savedCompaniesStillWork(count: 1))
        #expect(SnapshotScreen.footnote(for: offline, savedCount: 0) == nil)
        // A build that failed offline shows the same copy and the same line.
        let duringBuild = Copy.Edge.state(for: .network(.offline), companyName: "Northwick Biolabs")
        #expect(SnapshotScreen.footnote(for: duringBuild, savedCount: 3) != nil)
    }

    @Test("The other edge states have no footnote",
          arguments: [BuildError.noAnnualReport, .foreignFiler("20-F"), .unsupportedFiler, .numbersNotReady,
                      .network(.blocked), .network(.http(500)), .network(.notFound)])
    func otherStates(_ error: BuildError) {
        let state = Copy.Edge.state(for: error, companyName: "Northwick Biolabs")
        #expect(SnapshotScreen.footnote(for: state, savedCount: 3) == nil)
    }
}

// MARK: - Theme

@Suite("Wiring: the prominent fill")
struct WiringThemeTests {

    @Test("The prominent fill is a Theme colour with its white-text pair, checked with the other pairs")
    func pair() throws {
        let pair = try #require(Theme.pairs.first { $0.background == Theme.prominentFill })
        #expect(pair.foreground == Theme.onProminentFill)
        #expect(pair.minimum == Theme.textMinimum)
        for appearance in Appearance.allCases {
            #expect(Theme.onProminentFill.resolved(appearance) == RGBColor(0xFFFFFF))
            let ratio = Theme.contrastRatio(pair.foreground.resolved(appearance), pair.background.resolved(appearance))
            #expect(ratio >= Theme.textMinimum, "\(appearance): \(ratio)")
        }
    }

    @Test("It is the light accent in both modes, so no new colour value")
    func fromAccent() {
        #expect(Theme.prominentFill.light == Theme.accent.light)
        #expect(Theme.prominentFill.dark == Theme.accent.light)
        #expect(Theme.prominentFill.lightIncreasedContrast == Theme.accent.lightIncreasedContrast)
        #expect(Theme.prominentFill.darkIncreasedContrast == Theme.accent.lightIncreasedContrast)
    }
}

// MARK: - The preview environment

@Suite("Wiring: the preview environment", .timeLimit(.minutes(1)))
@MainActor
struct WiringPreviewEnvironmentTests {

    @Test("It starts with the saved companies in the Library, and its client reaches nothing")
    func setup() async throws {
        let environment = AppEnvironment.preview()
        #expect(environment.library.contains(cik: PreviewSamples.northvaleCIK))
        #expect(environment.library.contains(cik: PreviewSamples.quillonCIK))
        #expect(environment.defaults.bool(forKey: RootView.welcomeKey))
        #expect(AppEnvironment.preview(welcomeSeen: false).defaults.bool(forKey: RootView.welcomeKey) == false)
        await #expect(throws: SECError.offline) {
            _ = try await environment.client.data(from: SECEndpoints.tickers)
        }
        #expect(AppEnvironment.preview(isOnline: false).connectivity.isOnline == false)
    }

    @Test("Search, a result, its snapshot, a number detail and All numbers, on the environment's one coordinator")
    func flow() async throws {
        let environment = AppEnvironment.preview(saved: [])
        let search = SearchModel(directory: environment.directory, library: environment.library,
                                 connectivity: environment.connectivity)
        await search.start()
        search.query = "northg"
        await search.searchFinished()
        let row = try #require(search.results.first)
        #expect(row.listing.name == "Northgale Freight")

        guard case .snapshot(let cik, let listing) = Route.searchRow(cik: row.id, listing: search.listing(cik: row.id))
        else { Issue.record("not a snapshot route"); return }
        #expect(listing == row.listing)

        let screen = SnapshotModel(cik: cik, listing: listing, coordinator: environment.coordinator,
                                   library: environment.library, connectivity: environment.connectivity)
        screen.appear()
        _ = await environment.coordinator.task(for: cik)?.value
        #expect(screen.display?.header.name == "Northgale Freight")
        #expect(screen.isSaved, "saved automatically when opened")
        #expect(search.results.first?.display.savedMark != nil, "the Search row now carries the Saved mark")

        // The detail and All numbers read the same build through their own models.
        let detail = SnapshotModel(cik: cik, listing: nil, coordinator: environment.coordinator,
                                   library: environment.library, connectivity: environment.connectivity)
        #expect(detail.detail(for: .revenue) == screen.detail(for: .revenue))
        #expect(detail.detail(for: .revenue) != nil)
        #expect(!detail.allNumbers.isEmpty)
        #expect(detail.allNumbers == screen.allNumbers)

        // The Saved tab lists it, and its delete goes through the coordinator.
        let saved = LibraryModel(library: environment.library, coordinator: environment.coordinator,
                                 connectivity: environment.connectivity)
        #expect(saved.rows.map(\.id) == [cik])
        await saved.delete(cik: cik)
        #expect(saved.rows.isEmpty)
        #expect(!screen.isSaved, "the badge drops after the delete")
        #expect(await environment.store.load(cik: cik) == nil)
    }
}

// MARK: - No literal English in the wiring

@Suite("Wiring: strings")
struct WiringStringTests {

    /// The wiring files: every word they show comes from Copy or the displays.
    static let files = ["Snapshot/App/RootView.swift", "Snapshot/App/Route.swift", "Snapshot/App/SnapshotApp.swift",
                        "Snapshot/Views/SearchScreen.swift", "Snapshot/Views/SnapshotScreen.swift",
                        "Snapshot/Views/LibraryScreen.swift"]

    /// Strings that are never shown: the Welcome flag's key and the test host's environment variable.
    static let unshown: Set<String> = ["snapshot.welcomeSeen", "XCTestConfigurationFilePath"]

    static func literals(in file: String) throws -> [String] {
        let source = try String(contentsOf: RepoFiles.url(file), encoding: .utf8)
        let literal = #/"((?:[^"\\\n]|\\.)*)"/#
        var strings: [String] = []
        for line in source.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("#Preview") { continue }
            strings += line.matches(of: literal).map { String($0.output.1) }
        }
        return strings
    }

    @Test("The wiring files hold no literal English, only SF Symbol names and unshown keys")
    func noLiteralEnglish() throws {
        var count = 0
        for file in Self.files {
            for literal in try Self.literals(in: file) {
                count += 1
                #expect(ViewsBStringTests.isAllowed(literal) || Self.unshown.contains(literal),
                        "a literal string in \(file): \(literal)")
            }
        }
        #expect(count >= 3)  // the two tab symbols and the Welcome key
        #expect(Self.unshown.contains(RootView.welcomeKey))
    }
}
