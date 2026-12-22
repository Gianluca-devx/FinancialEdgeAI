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
        // One container for every state, so the screen opens the company when it appears, not when its state changes.
        // Coming back from a number detail or another tab starts nothing (`screenAppeared()`).
        ZStack { content }
            .onAppear { model.screenAppeared() }
            .onChange(of: scenePhase) { _, phase in
                // Back to the front: completes a saved copy (Apple Intelligence may be on now) and refreshes the
                // notes, which follow the writer's availability.
                if phase == .active { model.appear() }
            }
            .onChange(of: connectivity.isOnline) { _, isOnline in
                // Online again: a company that couldn't be opened offline is built now.
                if isOnline { model.appear() }
            }
            .onChange(of: model.screenPhase) { old, new in
                // VoiceOver hears what changes in place: a build that failed, the snapshot arriving, each new stage.
                Self.post(SnapshotModel.ScreenCue.cue(from: old, to: new))
            }
            .task(id: model.waitsForAppleIntelligence) {
                // Apple Intelligence may become available while the screen shows: its texts are then written.
                guard model.waitsForAppleIntelligence else { return }
                await model.watchAppleIntelligence()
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
            SnapshotContentView(display: display, stageText: model.stageText, refresh: refresh,
                                onSelectMetric: { key in onOpen(.metric(cik: model.cik, key: key)) },
                                onSeeAll: { onOpen(.allNumbers(cik: model.cik)) })
        } else {
            LoadingScreen(text: model.stageText)
                .navigationTitle(model.companyName)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Pull to refresh only while the company is saved: a deleted one stays on screen, without it.
    private var refresh: SnapshotContentView.Refresh? {
        guard model.canRefresh else { return nil }
        return { await model.refresh() }
    }

    /// Posts the VoiceOver cue of a change of the screen's phase.
    static func post(_ cue: SnapshotModel.ScreenCue?) {
        switch cue {
        case .screenChanged: AccessibilityNotification.ScreenChanged(nil).post()
        case .announcement(let text): AccessibilityNotification.Announcement(text).post()
        case nil: break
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

// MARK: - Previews

#if DEBUG
extension SnapshotScreen {
    /// The wired screens on the preview environment (fakes, no network), inside a NavigationStack.
    enum PreviewData {
        /// Northvale, saved: the screen loads it from the in-memory store.
        static func saved() -> some View {
            let environment = AppEnvironment.preview()
            return NavigationStack {
                SnapshotScreen(cik: PreviewSamples.northvaleCIK, listing: nil, environment: environment,
                               onOpen: { _ in })
            }
        }

        /// A company that is not saved, opened offline: the canvas's offline text, OK and the saved-companies line.
        static func offline() -> some View {
            let environment = AppEnvironment.preview(isOnline: false)
            let listing = AppEnvironment.previewListings[2]
            return NavigationStack {
                SnapshotScreen(cik: listing.cik, listing: listing, environment: environment, onOpen: { _ in })
            }
        }

        /// The number detail and All numbers read the build the coordinator holds; it is opened first.
        static func detail(_ key: MetricKey) -> some View {
            let environment = AppEnvironment.preview()
            environment.coordinator.open(cik: PreviewSamples.northvaleCIK)
            return NavigationStack {
                MetricDetailScreen(cik: PreviewSamples.northvaleCIK, key: key, environment: environment)
            }
        }

        static func allNumbers() -> some View {
            let environment = AppEnvironment.preview()
            environment.coordinator.open(cik: PreviewSamples.northvaleCIK)
            return NavigationStack {
                AllNumbersScreen(cik: PreviewSamples.northvaleCIK, environment: environment, onOpen: { _ in })
            }
        }

        static func loading(_ stage: LoadStage?) -> some View {
            NavigationStack {
                LoadingScreen(text: stage.flatMap(Copy.SnapshotScreen.stage))
                    .navigationTitle(AppEnvironment.previewListings[2].name)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

#Preview("Snapshot screen") { SnapshotScreen.PreviewData.saved() }
#Preview("Snapshot screen · dark") { SnapshotScreen.PreviewData.saved().preferredColorScheme(.dark) }
#Preview("Snapshot screen · AX5") { SnapshotScreen.PreviewData.saved().dynamicTypeSize(.accessibility5) }
#Preview("Snapshot screen · offline") { SnapshotScreen.PreviewData.offline() }
#Preview("Snapshot screen · offline · dark") { SnapshotScreen.PreviewData.offline().preferredColorScheme(.dark) }
#Preview("Snapshot screen · offline · AX5") { SnapshotScreen.PreviewData.offline().dynamicTypeSize(.accessibility5) }
#Preview("Loading screen") { SnapshotScreen.PreviewData.loading(.findingReport) }
#Preview("Loading screen · dark") { SnapshotScreen.PreviewData.loading(.readingNumbers).preferredColorScheme(.dark) }
#Preview("Loading screen · AX5") { SnapshotScreen.PreviewData.loading(.readingDescription).dynamicTypeSize(.accessibility5) }
#Preview("Loading screen · saved copy") { SnapshotScreen.PreviewData.loading(nil) }
#Preview("Number detail screen") { SnapshotScreen.PreviewData.detail(.revenue) }
#Preview("Number detail screen · dark") { SnapshotScreen.PreviewData.detail(.revenue).preferredColorScheme(.dark) }
#Preview("Number detail screen · AX5") { SnapshotScreen.PreviewData.detail(.netIncome).dynamicTypeSize(.accessibility5) }
#Preview("All numbers screen") { SnapshotScreen.PreviewData.allNumbers() }
#Preview("All numbers screen · dark") { SnapshotScreen.PreviewData.allNumbers().preferredColorScheme(.dark) }
#Preview("All numbers screen · AX5") { SnapshotScreen.PreviewData.allNumbers().dynamicTypeSize(.accessibility5) }
#endif
