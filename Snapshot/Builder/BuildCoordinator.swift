//
//  BuildCoordinator.swift
//  Snapshot
//
//  Owns every build of the app (spec, Logic > BuildCoordinator, and D6): opening a new company, completing a saved copy,
//  a pull to refresh, and a delete. It lives as long as the app, so leaving a screen never cancels a build, and at most
//  one build runs per company: a second request joins the running one.
//
//  The builds are unstructured tasks stored per CIK. Each one publishes, per CIK, its stage and the snapshot as it fills.
//  Every run has an id: a run whose id is no longer the current one (cancelled by a delete) publishes nothing.
//

import Foundation
import Observation
import os

/// How a pull to refresh ended (spec D6 rules 3 and 4).
nonisolated enum RefreshOutcome: Equatable, Sendable {
    /// A complete snapshot replaced the file.
    case updated
    /// The phone is offline: the file is left alone.
    case offline
    /// The new snapshot was not complete, or a step failed: the file is byte-identical.
    case failed
}

@MainActor @Observable
final class BuildCoordinator {

    /// What the screen of one company reads while it opens, completes or refreshes.
    nonisolated struct CompanyBuild: Equatable, Sendable {
        var stage: LoadStage
        /// The saved copy, or the new snapshot as soon as its numbers are ready.
        var snapshot: CompanySnapshot?
        /// Why the company could not be opened; set only by a build that has no numbers to show.
        var error: BuildError?
        /// A build, a completion or a refresh is running for this company.
        var isRunning: Bool
    }

    /// The builds by CIK. Read it through `build(for:)`.
    private(set) var builds: [Int: CompanyBuild] = [:]

    private let builder: any SnapshotBuilding
    private let store: any CompanyStoring
    private let writer: any SectionWriter
    private let library: Library
    private let connectivity: any Connectivity
    private let now: () -> Date
    private let logger = Logger(subsystem: "GianlucaPascarella.Dev.Snapshot", category: "BuildCoordinator")

    private struct Run {
        let id: Int
        let task: Task<RefreshOutcome, Never>
    }

    private enum Job {
        /// Open a company: show the saved copy and complete it, or build it anew from the listing.
        case open(CompanyListing?)
        /// Pull to refresh: build in memory, save only a complete snapshot.
        case refresh
    }

    @ObservationIgnored private var running: [Int: Run] = [:]
    @ObservationIgnored private var lastRunID = 0
    /// The CIKs being deleted: no build starts for them until their file is gone (D6 rule 5).
    @ObservationIgnored private var deleting: Set<Int> = []
    /// The CIKs whose texts failed in this launch, or whose failed texts were written again in this launch: their failed
    /// texts (and opening lines kept after a failed rewrite) wait for the next launch (D5 rule 9: once per launch after a
    /// failure).
    @ObservationIgnored private var textsTriedThisLaunch: Set<Int> = []

    /// - Parameter now: the clock of `savedAt`; tests pass a fixed one.
    init(builder: any SnapshotBuilding, store: any CompanyStoring, writer: any SectionWriter, library: Library,
         connectivity: any Connectivity, now: @escaping () -> Date = { Date() }) {
        self.builder = builder
        self.store = store
        self.writer = writer
        self.library = library
        self.connectivity = connectivity
        self.now = now
    }

    // MARK: - Reading

    func build(for cik: Int) -> CompanyBuild? {
        builds[cik]
    }

    /// Apple Intelligence's availability now, read from the writer each time (it is not observable).
    var writerAvailability: WriterAvailability {
        writer.availability
    }

    /// Whether opening the saved company now would write a text with no network (D5 rule 9): nothing runs for it, its
    /// copy on screen is saved and has a business text, and a text is nil, failed and not yet tried in this launch, or
    /// waiting for Apple Intelligence (or kept as the opening lines) while the writer is now available. The snapshot
    /// screen asks this while it shows such a text, since the writer's availability is not observable.
    func hasTextsToWrite(cik: Int) -> Bool {
        guard running[cik] == nil, !deleting.contains(cik), library.contains(cik: cik),
              let snapshot = builds[cik]?.snapshot, snapshot.businessText != nil else { return false }
        let availability = writer.availability
        return SectionLength.Section.allCases.contains {
            needsWriting(snapshot.texts[$0], cik: cik, availability: availability)
        }
    }

    /// The running build of a company, if any; tests await it.
    func task(for cik: Int) -> Task<RefreshOutcome, Never>? {
        running[cik]?.task
    }

    // MARK: - Requests

    /// Opens a company picked in Search: the saved copy when there is one (completed if needed), otherwise a new build.
    /// Joins a running build of the same company. Ignored while the company is being deleted.
    func open(listing: CompanyListing) {
        guard running[listing.cik] == nil, !deleting.contains(listing.cik) else { return }
        start(listing.cik, .open(listing))
    }

    /// Opens a company picked in Saved. With no saved copy left, it builds anew from what is known of the company.
    /// Joins a running build of the same company. Ignored while the company is being deleted.
    func open(cik: Int) {
        guard running[cik] == nil, !deleting.contains(cik) else { return }
        start(cik, .open(nil))
    }

    /// Pull to refresh (D6 rules 3 and 4). Offline, it ends at once and leaves the file alone. A running build of the
    /// company is joined, and its outcome returned. A company being deleted is not refreshed.
    func refresh(cik: Int) async -> RefreshOutcome {
        guard connectivity.isOnline else { return .offline }
        guard !deleting.contains(cik) else { return .failed }
        if let run = running[cik] { return await run.task.value }
        return await start(cik, .refresh).value
    }

    /// Swipe to delete (D6 rule 5): cancels the company's build and waits for it to stop, then deletes the file and
    /// updates `Library`. A build never saves after this call has cancelled it, and no new build starts for the company
    /// until its file is gone.
    func delete(cik: Int) async {
        guard deleting.insert(cik).inserted else { return }
        defer { deleting.remove(cik) }
        let task = running[cik]?.task
        cancel(cik: cik)
        _ = await task?.value
        do {
            try await store.delete(cik: cik)
        } catch {
            logger.error("Couldn't delete \(cik): \(String(describing: error), privacy: .public)")
            await library.load()
            return
        }
        // A copy saved again later is a new copy: its texts get their own try in this launch.
        textsTriedThisLaunch.remove(cik)
        library.didDelete(cik: cik)
    }

    /// Cancels the company's build, if any. The snapshot in memory stays on screen, and nothing more is published or
    /// saved; a file write already in flight finishes, and `Library` follows it. `delete(cik:)` cancels this way.
    func cancel(cik: Int) {
        guard let run = running.removeValue(forKey: cik) else { return }
        run.task.cancel()
        builds[cik]?.isRunning = false
        builds[cik]?.stage = .done
    }

    // MARK: - Runs

    @discardableResult
    private func start(_ cik: Int, _ job: Job) -> Task<RefreshOutcome, Never> {
        lastRunID += 1
        let id = lastRunID
        var job = job
        var build = builds[cik] ?? CompanyBuild(stage: .done, snapshot: nil, error: nil, isRunning: true)
        build.isRunning = true
        build.error = nil
        if case .open(let listing) = job {
            if !library.contains(cik: cik) {
                // Not saved: it is built anew. A copy deleted earlier in this launch is not shown again, so offline
                // the screen shows the offline text, not the deleted numbers. What it says of the company is kept.
                job = .open(listing ?? knownListing(cik: cik))
                build.snapshot = nil
                build.stage = .findingReport
            } else if build.snapshot == nil {
                // A saved company only loads its file: no "Finding the annual report…" line while it does.
                build.stage = .done
            }
        }
        builds[cik] = build

        let task = Task {
            let outcome: RefreshOutcome
            switch job {
            case .open(let listing): outcome = await self.performOpen(cik: cik, listing: listing, run: id)
            case .refresh: outcome = await self.performRefresh(cik: cik, run: id)
            }
            self.finish(cik, run: id)
            return outcome
        }
        running[cik] = Run(id: id, task: task)
        return task
    }

    private func finish(_ cik: Int, run: Int) {
        guard running[cik]?.id == run else { return }
        running[cik] = nil
        builds[cik]?.isRunning = false
        builds[cik]?.stage = .done
    }

    /// Applies a change to the company's build, only while `run` is still its current run.
    private func update(_ cik: Int, run: Int, _ change: (inout CompanyBuild) -> Void) {
        guard running[cik]?.id == run, var build = builds[cik] else { return }
        change(&build)
        builds[cik] = build
    }

    // MARK: Open

    private func performOpen(cik: Int, listing: CompanyListing?, run: Int) async -> RefreshOutcome {
        if let saved = await store.load(cik: cik) {
            // D6 rule 2: the saved copy is shown and not rebuilt; an interrupted or waiting copy is completed.
            update(cik, run: run) {
                $0.snapshot = saved
                $0.stage = .done
            }
            return await complete(saved, run: run)
        }
        guard let listing = listing ?? knownListing(cik: cik) else {
            logger.error("No saved copy and no listing for \(cik)")
            return fail(cik, run: run, BuildError.network(.notFound))
        }
        guard connectivity.isOnline else {
            return fail(cik, run: run, BuildError.network(.offline))
        }
        return await buildNew(listing, run: run)
    }

    /// A new company: numbers, save, document, save, texts, save. Cancellation is checked before each save.
    private func buildNew(_ listing: CompanyListing, run: Int) async -> RefreshOutcome {
        let cik = listing.cik
        // "Finding the annual report…" (set by `start`) stays while the submissions load; the builder moves the line
        // on once the report is found.
        update(cik, run: run) { $0.stage = .findingReport }
        var snapshot: CompanySnapshot
        do {
            snapshot = try await builder.numbers(for: listing, progress: { @MainActor [weak self] stage in
                self?.update(cik, run: run) { $0.stage = stage }
            })
            try Task.checkCancellation()
        } catch {
            return fail(cik, run: run, error)
        }

        // The numbers show at once, and are saved before the texts (D6 rule 1).
        snapshot.savedAt = stamp()
        update(cik, run: run) {
            $0.snapshot = snapshot
            $0.stage = .readingDescription
        }
        await save(snapshot)
        // A build cancelled while its numbers were saved reads no document.
        guard !Task.isCancelled else { return .failed }

        do {
            snapshot.businessText = try await builder.businessText(for: snapshot)
        } catch {
            // The saved numbers stay, and the texts stay nil: the screen shows "Not written yet", and the next open
            // while online runs the document step again. No edge state: the numbers are on screen.
            return documentFailed(cik, error)
        }
        guard await saveBusinessText(snapshot) else { return .failed }
        return await writeTexts(into: snapshot, replacing: [.overview, .business], run: run)
    }

    // MARK: Complete a saved copy

    /// Completes a saved copy (spec, Logic > BuildCoordinator):
    /// - with a stored business text, the texts that are nil, failed (once per launch), or waiting while the writer is
    ///   now available are written again, with no network;
    /// - with no business text and a nil text, the document step runs when online; offline the texts stay nil.
    private func complete(_ saved: CompanySnapshot, run: Int) async -> RefreshOutcome {
        // A build cancelled while its file loaded (a delete) writes nothing, and does not count as a try of its texts.
        guard !Task.isCancelled else { return .failed }
        let cik = saved.cik
        let availability = writer.availability
        if saved.businessText != nil {
            let sections = SectionLength.Section.allCases.filter {
                needsWriting(saved.texts[$0], cik: cik, availability: availability)
            }
            guard !sections.isEmpty else { return .updated }
            if sections.contains(where: { saved.texts[$0] == .failed }) { textsTriedThisLaunch.insert(cik) }
            return await writeTexts(into: saved, replacing: Set(sections), run: run)
        }

        let sections = SectionLength.Section.allCases.filter { saved.texts[$0] == nil }
        guard !sections.isEmpty else { return .updated }
        guard connectivity.isOnline else { return .offline }
        update(cik, run: run) { $0.stage = .readingDescription }
        var snapshot = saved
        do {
            snapshot.businessText = try await builder.businessText(for: saved)
        } catch {
            return documentFailed(cik, error)
        }
        guard await saveBusinessText(snapshot) else { return .failed }
        return await writeTexts(into: snapshot, replacing: Set(sections), run: run)
    }

    /// D5 rule 9: the located text is stored with the company before Apple's model writes the texts, so a build
    /// interrupted during the texts (the app swiped away or ended in the background) completes them later with no
    /// network. Nothing is saved when the build was cancelled (a delete); false then. A copy with no business text
    /// (Item 1 not found) is not saved here: its texts follow at once, with no model call.
    private func saveBusinessText(_ snapshot: CompanySnapshot) async -> Bool {
        guard !Task.isCancelled else { return false }
        guard snapshot.businessText != nil else { return true }
        await save(snapshot)
        // A build cancelled while the file was written starts no model call.
        return !Task.isCancelled
    }

    /// Whether a stored text is written again when a saved copy is opened.
    private func needsWriting(_ text: SectionText?, cik: Int, availability: WriterAvailability) -> Bool {
        switch text {
        case nil: true
        case .failed: !textsTriedThisLaunch.contains(cik)
        // What a save without Apple Intelligence stores (D5 rule 6): rewritten once it is on (the copy table: with
        // Apple Intelligence available, the completion runs and the card shows "Writing…").
        case .waitingForAppleIntelligence: availability == .available
        // Opening lines kept after a failed rewrite are tried again in the next launch only.
        case .openingLines: availability == .available && !textsTriedThisLaunch.contains(cik)
        case .written, .notStated, .descriptionNotFound: false
        }
    }

    /// Writes the texts from the snapshot's business text and saves them; `sections` are the texts replaced, the
    /// others are kept as they are. A file whose texts come back unchanged is not written again.
    private func writeTexts(into snapshot: CompanySnapshot, replacing sections: Set<SectionLength.Section>,
                            run: Int) async -> RefreshOutcome {
        // A build cancelled during the document step never starts Apple's model.
        guard !Task.isCancelled else { return .failed }
        let cik = snapshot.cik
        var snapshot = snapshot
        update(cik, run: run) {
            $0.snapshot = snapshot
            $0.stage = .writingSummary
        }
        // Apple's model writes only the texts replaced: completing one text costs one call.
        let written = await builder.texts(from: snapshot.businessText, writer: writer, sections: sections)

        // The cancellation check before the second save: a cancelled build saves nothing and shows nothing more, so
        // its texts stay nil, never `failed`.
        guard !Task.isCancelled else { return .failed }

        var texts = snapshot.texts
        for section in sections {
            guard let new = written[section] else { continue }
            if new == .failed {
                // Once per launch after a failure (D5 rule 9): not written again until the next launch.
                textsTriedThisLaunch.insert(cik)
                // The report's own opening lines are worth more than "couldn't be written": they stay.
                if case .openingLines = texts[section] { continue }
            }
            texts[section] = new
        }
        let changed = texts != snapshot.texts
        snapshot.texts = texts
        if changed { snapshot.savedAt = stamp() }
        update(cik, run: run) { $0.snapshot = snapshot }
        if changed { await save(snapshot) }
        return Self.isComplete(texts) ? .updated : .failed
    }

    // MARK: Refresh

    /// D6 rule 3: numbers, document and texts in memory; the file is replaced only by a complete snapshot.
    private func performRefresh(cik: Int, run: Int) async -> RefreshOutcome {
        let current: CompanySnapshot?
        if let shown = builds[cik]?.snapshot { current = shown } else { current = await store.load(cik: cik) }
        guard let current else { return .failed }

        var snapshot: CompanySnapshot
        do {
            snapshot = Self.keepingListing(of: current,
                                           in: try await builder.numbers(for: Self.refreshListing(for: current)))
            snapshot.businessText = try await builder.businessText(for: snapshot)
        } catch {
            logger.notice("Refresh of \(cik) stopped: \(String(describing: error), privacy: .public)")
            return Self.buildError(from: error) == .network(.offline) ? .offline : .failed
        }
        guard !Task.isCancelled else { return .failed }
        snapshot.texts = await builder.texts(from: snapshot.businessText, writer: writer)
        guard Self.isComplete(snapshot.texts) else { return .failed }
        guard !Task.isCancelled else { return .failed }
        snapshot.savedAt = stamp()
        guard await save(snapshot) else { return .failed }
        update(cik, run: run) { $0.snapshot = snapshot }
        return .updated
    }

    // MARK: - Helpers

    /// Saves the snapshot, then tells `Library`, which mirrors the files. The one exception is a company being deleted
    /// while its file was written: the delete removes the file once this build has stopped, so the list must not show
    /// it again meanwhile. Returns false when nothing was saved, or the file is about to be deleted.
    @discardableResult
    private func save(_ snapshot: CompanySnapshot) async -> Bool {
        do {
            try await store.save(snapshot)
        } catch {
            logger.error("Couldn't save \(snapshot.cik): \(String(describing: error), privacy: .public)")
            return false
        }
        guard !deleting.contains(snapshot.cik) else { return false }
        library.didSave(snapshot)
        return true
    }

    /// `savedAt` in whole seconds: the store keeps seconds since 1970, so a loaded copy equals the one in memory.
    private func stamp() -> Date {
        Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
    }

    /// Publishes the error of a build that could not show any numbers. A cancellation publishes nothing.
    private func fail(_ cik: Int, run: Int, _ error: any Error) -> RefreshOutcome {
        guard !Self.isCancellation(error) else { return .failed }
        let buildError = Self.buildError(from: error)
        logger.notice("Build of \(cik) failed: \(String(describing: error), privacy: .public)")
        update(cik, run: run) { $0.error = buildError }
        return buildError == .network(.offline) ? .offline : .failed
    }

    private func documentFailed(_ cik: Int, _ error: any Error) -> RefreshOutcome {
        guard !Self.isCancellation(error) else { return .failed }
        logger.notice("Document of \(cik) not read: \(String(describing: error), privacy: .public)")
        return Self.buildError(from: error) == .network(.offline) ? .offline : .failed
    }

    /// What is known of a company with no saved copy: the snapshot on screen, or its summary in `Library`.
    private func knownListing(cik: Int) -> CompanyListing? {
        if let snapshot = builds[cik]?.snapshot { return Self.listing(for: snapshot) }
        if let company = library.company(cik: cik) {
            return CompanyListing(cik: company.cik, name: company.name, tickers: company.tickers, exchange: nil)
        }
        return nil
    }

    nonisolated static func listing(for snapshot: CompanySnapshot) -> CompanyListing {
        CompanyListing(cik: snapshot.cik, name: snapshot.name, tickers: snapshot.tickers, exchange: snapshot.exchange)
    }

    /// What a refresh asks the builder for: the company with no tickers and no exchange, so the builder takes them from
    /// the new submissions (it prefers a listing's own), and a company that changed its ticker or moved to another
    /// exchange shows the new ones.
    nonisolated static func refreshListing(for snapshot: CompanySnapshot) -> CompanyListing {
        CompanyListing(cik: snapshot.cik, name: snapshot.name, tickers: [], exchange: nil)
    }

    /// The refreshed snapshot, with the saved tickers or exchange kept only where the new submissions give none.
    nonisolated static func keepingListing(of saved: CompanySnapshot, in new: CompanySnapshot) -> CompanySnapshot {
        guard new.tickers.isEmpty || new.exchange == nil else { return new }
        return CompanySnapshot(schemaVersion: new.schemaVersion, cik: new.cik, name: new.name,
                               tickers: new.tickers.isEmpty ? saved.tickers : new.tickers,
                               exchange: new.exchange ?? saved.exchange, industry: new.industry,
                               fiscalYear: new.fiscalYear, filing: new.filing, metrics: new.metrics,
                               businessText: new.businessText, texts: new.texts, savedAt: new.savedAt)
    }

    /// D6 rule 3: both texts set, and neither `failed`.
    nonisolated static func isComplete(_ texts: CompanyTexts) -> Bool {
        guard let overview = texts.overview, let business = texts.business else { return false }
        return overview != .failed && business != .failed
    }

    /// The error as the screen shows it: an unexpected error is `.network(.badData)`.
    nonisolated static func buildError(from error: any Error) -> BuildError {
        if let error = error as? BuildError { return error }
        if let error = error as? SECError { return .network(error) }
        return .network(.badData)
    }

    nonisolated static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}

// MARK: - Texts by section

nonisolated extension CompanyTexts {
    /// The text of one section.
    subscript(section: SectionLength.Section) -> SectionText? {
        get {
            switch section {
            case .overview: overview
            case .business: business
            }
        }
        set {
            switch section {
            case .overview: overview = newValue
            case .business: business = newValue
            }
        }
    }
}
