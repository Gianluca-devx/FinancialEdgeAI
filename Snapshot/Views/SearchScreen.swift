//
//  SearchScreen.swift
//  Snapshot
//
//  The Search tab's screen: it owns the SearchModel and maps it to SearchContentView. The tab's NavigationStack pushes
//  what `onOpen` gives it.
//

import SwiftUI

struct SearchScreen: View {
    @State private var model: SearchModel
    private let connectivity: any Connectivity
    private let onOpen: (Route) -> Void

    init(environment: AppEnvironment, onOpen: @escaping (Route) -> Void) {
        _model = State(initialValue: SearchModel(directory: environment.directory, library: environment.library,
                                                 connectivity: environment.connectivity))
        connectivity = environment.connectivity
        self.onOpen = onOpen
    }

    var body: some View {
        @Bindable var model = model
        SearchContentView(
            query: $model.query,
            listState: SearchContentView.ListState(model.listState, caption: model.caption),
            rows: model.results.map { SearchContentView.Row(id: $0.id, display: $0.display) },
            recentRows: model.recentRows.map { SearchContentView.Row(id: $0.id, display: $0.display) },
            showsNoResults: model.showsNoResults,
            onSelect: { cik in onOpen(Route.searchRow(cik: cik, listing: model.listing(cik: cik))) },
            onRetry: { Task { await model.retry() } })
        .task { await model.start() }
        .onChange(of: connectivity.isOnline) {
            Task { await model.connectivityChanged() }
        }
    }
}

extension SearchContentView.ListState {
    /// The view's list state for the model's: `ready` carries the caption, which shows only once the list is cached.
    init(_ state: SearchModel.ListState, caption: String?) {
        switch state {
        case .loading: self = .loading
        case .offlineNoList: self = .offlineNoList
        case .failed: self = .failed
        case .ready: self = .ready(caption: caption)
        }
    }
}
