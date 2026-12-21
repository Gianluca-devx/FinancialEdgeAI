//
//  SnapshotScreen.swift
//  Snapshot
//
//  The screens of one company: the snapshot, its number detail and All numbers. Each reads the company's build from
//  the BuildCoordinator through a SnapshotModel, so the one owner of the data is the coordinator: the detail and All
//  numbers update live while the texts are written or a refresh lands. Only the snapshot screen opens the company
//  (`appear()`); the detail and All numbers only read.
//

import SwiftUI

// MARK: - Snapshot

struct SnapshotScreen: View {
    @State private var model: SnapshotModel
    private let connectivity: any Connectivity
    private let onOpen: (Route) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(cik: Int, listing: CompanyListing?, environment: AppEnvironment, onOpen: @escaping (Route) -> Void) {
        _model = State(initialValue: SnapshotModel(cik: cik, listing: listing, coordinator: environment.coordinator,
                                                   library: environment.library,
                                                   connectivity: environment.connectivity))
        connectivity = environment.connectivity
        self.onOpen = onOpen
    }

    var body: some View {
        // One container for every state, so `appear()` runs when the screen appears, not when its state changes.
        ZStack { content }
            .onAppear { model.appear() }
            .onChange(of: scenePhase) { _, phase in
                // Back to the front: completes a saved copy (Apple Intelligence may be on now) and refreshes the
                // notes, which follow the writer's availability.
                if phase == .active { model.appear() }
            }
            .onChange(of: connectivity.isOnline) { _, isOnline in
                // Online again: a company that couldn't be opened offline is built now.
                if isOnline { model.appear() }
            }
    }

    @ViewBuilder private var content: some View {
        if let state = model.edgeState {
            EdgeStateView(state: state,
                          footnote: Self.footnote(for: state, savedCount: model.savedCount),
                          onAction: { action(for: state) })
                .navigationTitle(model.companyName)
                .navigationBarTitleDisplayMode(.inline)
        } else if let display = model.display {
            // The content view sets its own navigation title.
            SnapshotContentView(display: display, stageText: model.stageText,
                                refresh: { await model.refresh() },
                                onSelectMetric: { key in onOpen(.metric(cik: model.cik, key: key)) },
                                onSeeAll: { onOpen(.allNumbers(cik: model.cik)) })
        } else {
            LoadingScreen(text: model.stageText)
                .navigationTitle(model.companyName)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Retry builds again; OK goes back.
    private func action(for state: Copy.EdgeState) {
        switch state.action {
        case .retry: model.retry()
        case .ok, nil: dismiss()
        }
    }

    /// The canvas's line under the offline state, "Your 3 saved companies still work offline."; none for the other
    /// states, or when nothing is saved.
    static func footnote(for state: Copy.EdgeState, savedCount: Int) -> String? {
        state.title == Copy.Offline.title ? Copy.Offline.savedCompaniesStillWork(count: savedCount) : nil
    }
}

// MARK: - Loading

/// Before the numbers are ready: the stage line ("Finding the annual report…") centred on the screen, or a spinner
/// while a saved copy loads from disk. It scrolls, so a long line at the largest text sizes is never clipped.
struct LoadingScreen: View {
    let text: String?

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    if let text {
                        LoadingStageView(text: text, alignment: .center)
                    } else {
                        ProgressView()
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(Theme.groupedBackground))
    }
}

// MARK: - Number detail

struct MetricDetailScreen: View {
    @State private var model: SnapshotModel
    private let key: MetricKey

    init(cik: Int, key: MetricKey, environment: AppEnvironment) {
        _model = State(initialValue: SnapshotModel(cik: cik, listing: nil, coordinator: environment.coordinator,
                                                   library: environment.library,
                                                   connectivity: environment.connectivity))
        self.key = key
    }

    var body: some View {
        if let display = model.detail(for: key) {
            // The content view sets its own navigation title.
            MetricDetailContentView(display: display)
        } else {
            LoadingScreen(text: nil)
        }
    }
}

// MARK: - All numbers

struct AllNumbersScreen: View {
    @State private var model: SnapshotModel
    private let onOpen: (Route) -> Void

    init(cik: Int, environment: AppEnvironment, onOpen: @escaping (Route) -> Void) {
        _model = State(initialValue: SnapshotModel(cik: cik, listing: nil, coordinator: environment.coordinator,
                                                   library: environment.library,
                                                   connectivity: environment.connectivity))
        self.onOpen = onOpen
    }

    var body: some View {
        if model.snapshot == nil {
            LoadingScreen(text: nil)
        } else {
            // The content view sets its own navigation title.
            AllNumbersContentView(groups: model.allNumbers,
                                  onSelect: { key in onOpen(.metric(cik: model.cik, key: key)) })
        }
    }
}
