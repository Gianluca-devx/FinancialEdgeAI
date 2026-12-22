//
//  Route.swift
//  Snapshot
//
//  The screens a tab's NavigationStack pushes, and the two tabs.
//

import Foundation

/// A screen pushed on a tab's NavigationStack.
nonisolated enum Route: Hashable, Sendable {
    /// A company's snapshot. The listing is the one picked in Search; nil when the company is opened from a saved row
    /// (Saved, or the recent rows of Search), which opens by its CIK.
    case snapshot(cik: Int, listing: CompanyListing?)
    /// The number detail of one metric of a company.
    case metric(cik: Int, key: MetricKey)
    /// Every metric of a company, grouped.
    case allNumbers(cik: Int)

    /// The company the screen shows.
    var cik: Int {
        switch self {
        case .snapshot(let cik, _), .metric(let cik, _), .allNumbers(let cik): cik
        }
    }

    /// The route of a tapped Search row: a result row carries its listing, a recent (saved) row has none.
    static func searchRow(cik: Int, listing: CompanyListing?) -> Route {
        .snapshot(cik: cik, listing: listing?.cik == cik ? listing : nil)
    }
}

/// The two tabs of the app (spec, UI and UX).
nonisolated enum AppTab: Hashable, Sendable, CaseIterable {
    case search, saved

    var title: String {
        switch self {
        case .search: Copy.Tabs.search
        case .saved: Copy.Tabs.saved
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        // The same symbol as the Saved screen's empty state.
        case .saved: "bookmark"
        }
    }
}

/// The tab on screen and each tab's NavigationStack.
nonisolated struct RootNavigation: Equatable, Sendable {
    var tab: AppTab
    var searchPath: [Route] = []
    var savedPath: [Route] = []

    /// The Saved empty state's "Search for a company": the Search tab at its search field, not at a screen still
    /// pushed there (a filer that could not be shown, or a company deleted meanwhile).
    mutating func showSearch() {
        searchPath = []
        tab = .search
    }
}
