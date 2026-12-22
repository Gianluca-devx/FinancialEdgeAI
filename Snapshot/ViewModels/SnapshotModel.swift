//
//  SnapshotModel.swift
//  Snapshot
//
//  The snapshot screen of one company (spec, UI and UX > Snapshot, Number detail, All numbers, Edge states, and D6). It
//  reads the build the `BuildCoordinator` publishes for the company; it never owns the build, so leaving the screen
//  cancels nothing.
//
//  The view calls `screenAppeared()` when it appears, `appear()` when the app comes back to the front or the phone comes
//  online, `retry()` from an edge state's Retry, and `refresh()` on pull to refresh, showing the message it returns.
//

import Foundation
import Observation

@MainActor @Observable
final class SnapshotModel {

    let cik: Int
    /// The listing picked in Search; nil when the company was opened from Saved.
    let listing: CompanyListing?

    private let coordinator: BuildCoordinator
    private let library: Library
    private let connectivity: any Connectivity

    @ObservationIgnored private var hasAppeared = false

    init(cik: Int, listing: CompanyListing?, coordinator: BuildCoordinator, library: Library,
         connectivity: any Connectivity) {
        self.cik = cik
        self.listing = listing
        self.coordinator = coordinator
        self.library = library
        self.connectivity = connectivity
    }

    /// A company picked in Search.
    convenience init(listing: CompanyListing, coordinator: BuildCoordinator, library: Library,
                     connectivity: any Connectivity) {
        self.init(cik: listing.cik, listing: listing, coordinator: coordinator, library: library,
                  connectivity: connectivity)
    }

    // MARK: - State

    /// The company's build as the coordinator publishes it; nil before the first request.
    var build: BuildCoordinator.CompanyBuild? { coordinator.build(for: cik) }

    /// The snapshot on screen: the saved copy, or the new one as soon as its numbers are ready.
    var snapshot: CompanySnapshot? { build?.snapshot }

    /// A build, a completion or a refresh is running.
    var isRunning: Bool { build?.isRunning ?? false }

    /// The file exists: the "Available offline" badge shows. It drops as soon as the company is deleted.
    var isSaved: Bool { library.contains(cik: cik) }

    /// The name for the title and the edge states.
    var companyName: String {
        snapshot?.name ?? listing?.name ?? library.company(cik: cik)?.name ?? Copy.Company.unknownName
    }

    /// The whole screen, once there is a snapshot. The text cards' notes follow the writer's availability now.
    var display: SnapshotDisplay? {
        guard let snapshot else { return nil }
        return SnapshotPresenter.display(for: snapshot, isSaved: isSaved, availability: coordinator.writerAvailability,
                                         isRunning: isRunning, isOnline: connectivity.isOnline)
    }

    /// The stage line while a build or a completion runs ("Reading the numbers…"); nil otherwise.
    var stageText: String? {
        guard edgeState == nil, let build, build.isRunning else { return nil }
        return Copy.SnapshotScreen.stage(build.stage)
    }

    /// The edge state in place of the snapshot: the build's error, or the canvas's offline text when the phone is
    /// offline and the company is not saved. Nil while a snapshot is on screen.
    var edgeState: Copy.EdgeState? {
        guard snapshot == nil else { return nil }
        if let error = build?.error { return Copy.Edge.state(for: error, companyName: companyName) }
        if !connectivity.isOnline && !isSaved { return Copy.Edge.offline(companyName: companyName) }
        return nil
    }

    /// The number of saved companies, for the offline edge state's line "Your N saved companies still work offline."
    var savedCount: Int { library.companies.count }

    /// "All numbers", grouped Income, Cash flow, Balance sheet, Ratios; empty before the numbers are ready.
    var allNumbers: [MetricGroupDisplay] {
        snapshot.map(SnapshotPresenter.allNumbers(for:)) ?? []
    }

    /// The number detail of one metric; nil before the numbers are ready.
    func detail(for key: MetricKey) -> MetricDetailDisplay? {
        snapshot.map { SnapshotPresenter.detail(key, in: $0) }
    }

    /// Pull to refresh is offered once a snapshot is on screen, and only while its file exists (D6 rules 3 to 5): a
    /// company deleted in Saved while its screen stays open in Search has no saved copy to keep or replace, and a
    /// refresh must not save it again.
    var canRefresh: Bool { snapshot != nil && isSaved }

    // MARK: - Actions

    /// Starts or joins the company's build. On later appearances (the view also calls it when the app comes back to the
    /// front or the phone comes online) it completes a saved copy (for example once Apple Intelligence is on), or builds
    /// a company that was opened offline and could not be shown. A company deleted meanwhile is never saved again by
    /// coming back to its screen: its build ended with no error.
    func appear() {
        if !hasAppeared {
            hasAppeared = true
            open()
        } else if isSaved {
            coordinator.open(cik: cik)
        } else if snapshot == nil, build?.error == .network(.offline), connectivity.isOnline {
            open()
        }
    }

    /// A text on screen waits for Apple Intelligence (its availability note, or the report's opening lines): while it
    /// does, the screen calls `watchAppleIntelligence()`, since the writer's availability is not observable.
    var waitsForAppleIntelligence: Bool {
        guard let texts = snapshot?.texts else { return false }
        return [texts.overview, texts.business].contains { text in
            switch text {
            case .waitingForAppleIntelligence, .openingLines: true
            case .written, .notStated, .descriptionNotFound, .failed, nil: false
            }
        }
    }

    /// D5 rule 9: once Apple Intelligence is available, the texts waiting for it are written with no network, as
    /// opening the company would. Nothing starts while a build runs, for a company no longer saved, or when no text
    /// would be written (the coordinator decides).
    func checkAppleIntelligence() {
        guard coordinator.hasTextsToWrite(cik: cik) else { return }
        coordinator.open(cik: cik)
    }

    /// The screen's check while `waitsForAppleIntelligence`: `checkAppleIntelligence()` every `interval`, until the
    /// task is cancelled (the screen goes away or the texts no longer wait).
    func watchAppleIntelligence(every interval: Duration = .seconds(3)) async {
        while !Task.isCancelled {
            do { try await Task.sleep(for: interval) } catch { return }
            checkAppleIntelligence()
        }
    }

    /// The view's `.onAppear`: the first time, `appear()` opens the company. Coming back to the screen (a number detail
    /// or All numbers popped, another tab and back) starts nothing for a saved company, so the document of a copy with
    /// no texts is not fetched again on every return: its build goes on in the coordinator, and a completion waits for
    /// the app to come to the front, the phone to come online, or Apple Intelligence to become available. A company that
    /// could not be opened offline is still built once the phone is online.
    func screenAppeared() {
        guard !hasAppeared || !isSaved else { return }
        appear()
    }

    /// Retry from an edge state: a new build (or a join of a running one).
    func retry() {
        hasAppeared = true
        open()
    }

    /// Pull to refresh (D6 rules 3 and 4): nil when the file was updated, otherwise the message to show. Nothing runs,
    /// and nothing is said, when the company is no longer saved (`canRefresh`).
    func refresh() async -> String? {
        guard canRefresh else { return nil }
        return switch await coordinator.refresh(cik: cik) {
        case .updated: nil
        case .offline: Copy.SnapshotScreen.refreshOffline
        case .failed: Copy.SnapshotScreen.refreshFailed
        }
    }

    private func open() {
        if let listing {
            coordinator.open(listing: listing)
        } else {
            coordinator.open(cik: cik)
        }
    }
}

// MARK: - VoiceOver

extension SnapshotModel {
    /// What the snapshot screen shows, as far as VoiceOver needs to know: the screen swaps the loading screen, an edge
    /// state and the snapshot in place, and its stage line changes its words without a new element, so none of these
    /// changes is spoken unless the screen posts it.
    nonisolated struct ScreenPhase: Equatable, Sendable {
        var edgeState: Copy.EdgeState?
        var hasSnapshot: Bool
        var stageText: String?
    }

    /// What VoiceOver is told when the screen's phase changes.
    nonisolated enum ScreenCue: Equatable, Sendable {
        /// The snapshot replaced the loading screen: VoiceOver reads the new screen from its top (the stage line, when
        /// the texts are still being written, then the company's name).
        case screenChanged
        /// A line to speak: an edge state's title and message (a build that failed ends the wait), or a new stage.
        case announcement(String)

        /// The cue for a change from `old` to `new`, or nil when nothing new is on screen. An edge state wins over the
        /// rest, then the snapshot arriving, then a stage line with new words. Only the screen's own copy is spoken.
        static func cue(from old: ScreenPhase, to new: ScreenPhase) -> ScreenCue? {
            if let edge = new.edgeState, edge != old.edgeState {
                return .announcement("\(edge.title). \(edge.message)")
            }
            if new.hasSnapshot && !old.hasSnapshot { return .screenChanged }
            if let stage = new.stageText, stage != old.stageText { return .announcement(stage) }
            return nil
        }
    }

    /// The phase on screen now, which the view watches to post its VoiceOver cue.
    var screenPhase: ScreenPhase {
        ScreenPhase(edgeState: edgeState, hasSnapshot: snapshot != nil, stageText: stageText)
    }
}
