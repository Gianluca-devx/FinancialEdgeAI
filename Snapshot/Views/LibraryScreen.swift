//
//  LibraryScreen.swift
//  Snapshot
//
//  The Saved tab's screen: it owns the LibraryModel and maps it to LibraryContentView. A delete goes through the
//  BuildCoordinator (D6 rule 5), so the row leaves once any build of the company has stopped and its file is gone.
//

import SwiftUI

struct LibraryScreen: View {
    @State private var model: LibraryModel
    private let onOpen: (Route) -> Void
    private let onSearch: () -> Void

    init(environment: AppEnvironment, onOpen: @escaping (Route) -> Void, onSearch: @escaping () -> Void) {
        _model = State(initialValue: LibraryModel(library: environment.library, coordinator: environment.coordinator,
                                                  connectivity: environment.connectivity))
        self.onOpen = onOpen
        self.onSearch = onSearch
    }

    var body: some View {
        LibraryContentView(
            rows: model.rows.map { LibraryContentView.Row(id: $0.id, display: $0.display) },
            onSelect: { cik in
                // Starts or joins the company's build before its screen is pushed.
                model.open(cik: cik)
                onOpen(.snapshot(cik: cik, listing: nil))
            },
            onDelete: { cik in Task { await model.delete(cik: cik) } },
            onSearch: onSearch)
    }
}
