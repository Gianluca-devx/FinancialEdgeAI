//
//  CoordinatorFakesTests.swift
//  SnapshotTests
//
//  Fakes for the BuildCoordinator and the view-model tests: a gate that holds a step until the test opens it, a scripted
//  builder, an in-memory store that records every save with its bytes, a writer whose availability is set by hand, and
//  a scripted company directory. Every company and number is made up (CIKs from 9,900,101).
//

import Foundation
@testable import Snapshot
import Synchronization

// MARK: - Gate

/// Holds every task that calls `pass()` until `open()` is called, or until the waiting task is cancelled (as a real
/// network or model call ends on cancellation; `releasesOnCancel: false` keeps it waiting until `open()`).
/// `arrived(_:)` lets a test wait until a step has been reached.
nonisolated final class CoordinatorGate: Sendable {

    private struct State {
        var isOpen: Bool
        var releasesOnCancel: Bool
        var arrivals = 0
        var lastID = 0
        var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
        var cancelled: Set<Int> = []
        var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state: Mutex<State>

    init(open: Bool = false, releasesOnCancel: Bool = true) {
        state = Mutex(State(isOpen: open, releasesOnCancel: releasesOnCancel))
    }

    /// The number of tasks that reached the gate so far.
    var arrivals: Int { state.withLock { $0.arrivals } }

    /// Suspends until the gate is open, or the calling task is cancelled.
    func pass() async {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let (resumeNow, ready) = state.withLock { state -> (Bool, [CheckedContinuation<Void, Never>]) in
                    state.arrivals += 1
                    let arrivals = state.arrivals
                    let ready = state.watchers.filter { $0.count <= arrivals }.map(\.continuation)
                    state.watchers.removeAll { $0.count <= arrivals }
                    if state.isOpen || state.cancelled.contains(id) { return (true, ready) }
                    state.waiters[id] = continuation
                    return (false, ready)
                }
                for watcher in ready { watcher.resume() }
                if resumeNow { continuation.resume() }
            }
        } onCancel: {
            let continuation = state.withLock { state -> CheckedContinuation<Void, Never>? in
                guard state.releasesOnCancel else { return nil }
                state.cancelled.insert(id)
                return state.waiters.removeValue(forKey: id)
            }
            continuation?.resume()
        }
    }

    /// Lets every waiting task, and every later one, through.
    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            let waiting = Array(state.waiters.values)
            state.waiters = [:]
            return waiting
        }
        for continuation in waiting { continuation.resume() }
    }

    /// Suspends until `count` tasks in all have reached the gate.
    func arrived(_ count: Int = 1) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let now = state.withLock { state in
                if state.arrivals >= count { return true }
                state.watchers.append((count, continuation))
                return false
            }
            if now { continuation.resume() }
        }
    }
}

// MARK: - Samples

nonisolated enum CoordinatorSamples {

    static let northvale = CompanyListing(cik: 9_900_101, name: "Northvale Instruments", tickers: ["NVLI"],
                                          exchange: "Nasdaq")
    static let northwick = CompanyListing(cik: 9_900_102, name: "Northwick Biolabs", tickers: ["NWBL", "NWBLW"],
                                          exchange: "NYSE")
    static let quillon = CompanyListing(cik: 9_900_103, name: "Quillon Health", tickers: ["QLHC"], exchange: nil)
    static let larkspur = CompanyListing(cik: 9_900_104, name: "Larkspur Freight", tickers: ["LKSW"], exchange: "Nasdaq")

    static let business = BusinessText(
        text: "Northvale Instruments designs sensors and test equipment for factories and power grids. It earns most "
            + "of its revenue from instruments, and the rest from service contracts.",
        words: 26, truncated: false, foundBy: .heading)

    static let written = CompanyTexts(
        overview: .written("Northvale Instruments designs sensors and test equipment.", shortened: false),
        business: .written("It earns most of its revenue from instruments and service contracts.", shortened: false))

    static let rewritten = CompanyTexts(
        overview: .written("Northvale Instruments makes sensors for factories and power grids.", shortened: false),
        business: .written("Instruments bring most of the revenue; service contracts bring the rest.", shortened: true))

    static let withoutAppleIntelligence = CompanyTexts(
        overview: .openingLines("Northvale Instruments designs sensors for factories and power grids."),
        business: .waitingForAppleIntelligence)

    static let failed = CompanyTexts(overview: .failed, business: .failed)

    /// A fixed time with a fraction of a second, to check that `savedAt` is rounded down to whole seconds.
    static let now = Date(timeIntervalSince1970: 1_797_500_000.75)
    static let earlier = Date(timeIntervalSince1970: 1_797_300_000)

    static func filing(cik: Int) -> AnnualFiling {
        AnnualFiling(form: "10-K", accession: "000\(cik)-26-000004", filingDate: SECDate.parse("2026-02-24")!,
                     reportDate: SECDate.parse("2025-09-27")!, primaryDocument: "nvli-20250927.htm", isXBRL: true)
    }

    /// A made-up snapshot of `listing`, with the Presentation samples' made-up metrics.
    static func snapshot(_ listing: CompanyListing = northvale, metrics: [MetricResult] = PresentationSamples.metrics,
                         businessText: BusinessText? = nil, texts: CompanyTexts = .pending,
                         savedAt: Date = earlier) -> CompanySnapshot {
        CompanySnapshot(schemaVersion: CompanySnapshot.currentSchemaVersion, cik: listing.cik, name: listing.name,
                        tickers: listing.tickers, exchange: listing.exchange, industry: "Industrial instruments",
                        fiscalYear: 2025, filing: filing(cik: listing.cik), metrics: metrics,
                        businessText: businessText, texts: texts, savedAt: savedAt)
    }

    /// The same company's numbers a year on: a refresh gives a different file.
    static func refreshedMetrics() -> [MetricResult] {
        PresentationSamples.metrics.map { metric in
            guard metric.key == .revenue else { return metric }
            return PresentationSamples.reported(.revenue, 4_380_000_000, 4_210_000_000, tag: "Revenues")
        }
    }
}

// MARK: - Builder

/// A scripted `SnapshotBuilding`. Each step records its call, waits at its gate if one is set, then returns its result.
nonisolated final class CoordinatorFakeBuilder: SnapshotBuilding {

    nonisolated enum Call: Equatable, Sendable {
        case numbers(Int)
        case businessText(Int)
        /// The writer's availability when the texts were asked for.
        case texts(WriterAvailability)
    }

    private struct State {
        var calls: [Call] = []
        /// The sections asked for, per texts call.
        var textsSections: [Set<SectionLength.Section>] = []
        /// Consumed in order; the last one repeats. Nil: the company's made-up snapshot with nil texts.
        var numbers: [Result<CompanySnapshot, any Error>?] = [nil]
        var business: [Result<BusinessText?, any Error>] = [.success(CoordinatorSamples.business)]
        /// Nil: the texts follow the writer's availability (written, or the texts of a save without it).
        var texts: [CompanyTexts?] = [nil]
        /// What `texts` returns when its task was cancelled at the gate. `failed` by default: an adversarial writer
        /// that surfaces the interruption as errors, which the coordinator must never save or show.
        var textsOnCancel = CoordinatorSamples.failed
        /// The listings the numbers were asked for.
        var numbersListings: [CompanyListing] = []
        /// A scripted snapshot stands for the submissions: its tickers and exchange are used only where the listing
        /// has none, as SnapshotBuilder does.
        var appliesListingRule = false
        /// The numbers come back even when their task was cancelled at the gate (a step that finished anyway), so only
        /// the coordinator's own cancellation check stands between them and a save.
        var numbersIgnoreCancellation = false
        /// The same for the document step: it comes back even when its task was cancelled at the gate.
        var businessIgnoreCancellation = false
        var numbersGate: CoordinatorGate?
        /// Holds the numbers step just after it reported `.readingNumbers`.
        var reportFoundGate: CoordinatorGate?
        var businessGate: CoordinatorGate?
        var textsGate: CoordinatorGate?
        var numbersIndex = 0
        var businessIndex = 0
        var textsIndex = 0
    }

    private let state = Mutex(State())

    init() {}

    // MARK: Script

    var calls: [Call] { state.withLock { $0.calls } }
    var textsSections: [Set<SectionLength.Section>] { state.withLock { $0.textsSections } }
    var numbersListings: [CompanyListing] { state.withLock { $0.numbersListings } }
    var numbersCalls: Int { calls.filter { if case .numbers = $0 { true } else { false } }.count }
    var businessCalls: Int { calls.filter { if case .businessText = $0 { true } else { false } }.count }
    var textsCalls: Int { calls.filter { if case .texts = $0 { true } else { false } }.count }

    func script(numbers: [Result<CompanySnapshot, any Error>?]) { state.withLock { $0.numbers = numbers } }
    func script(business: [Result<BusinessText?, any Error>]) { state.withLock { $0.business = business } }
    func script(texts: [CompanyTexts?]) { state.withLock { $0.texts = texts } }
    func script(textsOnCancel: CompanyTexts) { state.withLock { $0.textsOnCancel = textsOnCancel } }
    func scriptNumbersIgnoreCancellation() { state.withLock { $0.numbersIgnoreCancellation = true } }
    func scriptListingRule() { state.withLock { $0.appliesListingRule = true } }
    func scriptBusinessIgnoreCancellation() { state.withLock { $0.businessIgnoreCancellation = true } }

    func hold(numbers gate: CoordinatorGate?) { state.withLock { $0.numbersGate = gate } }
    func hold(reportFound gate: CoordinatorGate?) { state.withLock { $0.reportFoundGate = gate } }
    func hold(business gate: CoordinatorGate?) { state.withLock { $0.businessGate = gate } }
    func hold(texts gate: CoordinatorGate?) { state.withLock { $0.textsGate = gate } }

    // MARK: SnapshotBuilding

    /// As the real builder: the numbers gate stands for the submissions, so `.readingNumbers` is reported once it
    /// opens (and only when the step succeeds, as a filer stopped at the submissions reports nothing).
    func numbers(for listing: CompanyListing,
                 progress: @escaping @Sendable (LoadStage) async -> Void) async throws -> CompanySnapshot {
        let snapshot = try await numbers(for: listing)
        await progress(.readingNumbers)
        let found = state.withLock { $0.reportFoundGate }
        await found?.pass()
        return snapshot
    }

    func numbers(for listing: CompanyListing) async throws -> CompanySnapshot {
        let (gate, result, ignoresCancellation, listingRule) = state.withLock {
            state -> (CoordinatorGate?, Result<CompanySnapshot, any Error>?, Bool, Bool) in
            state.calls.append(.numbers(listing.cik))
            state.numbersListings.append(listing)
            let result = state.numbers[min(state.numbersIndex, state.numbers.count - 1)]
            state.numbersIndex += 1
            return (state.numbersGate, result, state.numbersIgnoreCancellation, state.appliesListingRule)
        }
        await gate?.pass()
        if !ignoresCancellation { try Task.checkCancellation() }
        guard let result else {
            var snapshot = CoordinatorSamples.snapshot(listing)
            snapshot.savedAt = Date(timeIntervalSince1970: 0)
            return snapshot
        }
        let profile = try result.get()
        guard listingRule else { return profile }
        return CompanySnapshot(schemaVersion: profile.schemaVersion, cik: profile.cik, name: profile.name,
                               tickers: listing.tickers.isEmpty ? profile.tickers : listing.tickers,
                               exchange: listing.exchange ?? profile.exchange, industry: profile.industry,
                               fiscalYear: profile.fiscalYear, filing: profile.filing, metrics: profile.metrics,
                               businessText: profile.businessText, texts: profile.texts, savedAt: profile.savedAt)
    }

    func businessText(for snapshot: CompanySnapshot) async throws -> BusinessText? {
        let (gate, result, ignoresCancellation) = state.withLock {
            state -> (CoordinatorGate?, Result<BusinessText?, any Error>, Bool) in
            state.calls.append(.businessText(snapshot.cik))
            let result = state.business[min(state.businessIndex, state.business.count - 1)]
            state.businessIndex += 1
            return (state.businessGate, result, state.businessIgnoreCancellation)
        }
        await gate?.pass()
        if !ignoresCancellation { try Task.checkCancellation() }
        return try result.get()
    }

    func texts(from business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts {
        await texts(from: business, writer: writer, sections: Set(SectionLength.Section.allCases))
    }

    /// Records the sections asked for; the scripted or default texts come back whole, as a builder that ignored the
    /// sections would give them.
    func texts(from business: BusinessText?, writer: any SectionWriter,
               sections: Set<SectionLength.Section>) async -> CompanyTexts {
        let availability = writer.availability
        let (gate, scripted, onCancel) = state.withLock { state -> (CoordinatorGate?, CompanyTexts?, CompanyTexts) in
            state.calls.append(.texts(availability))
            state.textsSections.append(sections)
            let scripted = state.texts[min(state.textsIndex, state.texts.count - 1)]
            state.textsIndex += 1
            return (state.textsGate, scripted, state.textsOnCancel)
        }
        await gate?.pass()
        if Task.isCancelled { return onCancel }
        if let scripted { return scripted }
        guard business != nil else {
            return CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound)
        }
        return availability == .available ? CoordinatorSamples.written : CoordinatorSamples.withoutAppleIntelligence
    }
}

// MARK: - Writer

/// A `SectionWriter` whose availability the test sets. The fake builder never calls `write`.
nonisolated final class CoordinatorFakeWriter: SectionWriter {

    private let state: Mutex<WriterAvailability>

    init(_ availability: WriterAvailability = .available) {
        state = Mutex(availability)
    }

    var availability: WriterAvailability {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection {
        RawSection(text: "Northvale Instruments designs sensors.", wasCut: false)
    }
}

// MARK: - Store

/// An in-memory `CompanyStoring` in the real file format (`CompanyStore.encoder()`), which records every save with its
/// bytes. A gate can hold the save of a given number (1 = the first save).
actor CoordinatorFakeStore: CompanyStoring {

    nonisolated struct Save: Sendable {
        let cik: Int
        let bytes: Data
        var snapshot: CompanySnapshot { try! CompanyStore.decoder().decode(CompanySnapshot.self, from: bytes) }
    }

    private(set) var files: [Int: Data] = [:]
    private(set) var saves: [Save] = []
    private(set) var deletes: [Int] = []
    private var saveGates: [Int: CoordinatorGate] = [:]
    private var savesStarted = 0
    private var allGate: CoordinatorGate?

    init(_ snapshots: [CompanySnapshot] = []) {
        for snapshot in snapshots {
            files[snapshot.cik] = try! CompanyStore.encoder().encode(snapshot)
        }
    }

    func hold(save number: Int, at gate: CoordinatorGate) {
        saveGates[number] = gate
    }

    /// Holds the reads of every company (`all()`) at the gate.
    func hold(all gate: CoordinatorGate?) {
        allGate = gate
    }

    func bytes(cik: Int) -> Data? { files[cik] }

    // MARK: CompanyStoring

    /// The files as they are when called; a held read returns them only once its gate opens (a slow, stale read).
    func all() async -> [CompanySnapshot] {
        let read = files.values.map(Self.decode)
        if let allGate { await allGate.pass() }
        return read.sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.cik < $1.cik }
    }

    func load(cik: Int) -> CompanySnapshot? {
        files[cik].map(Self.decode)
    }

    func save(_ snapshot: CompanySnapshot) async throws {
        savesStarted += 1
        if let gate = saveGates[savesStarted] { await gate.pass() }
        let bytes = try CompanyStore.encoder().encode(snapshot)
        files[snapshot.cik] = bytes
        saves.append(Save(cik: snapshot.cik, bytes: bytes))
    }

    func delete(cik: Int) {
        files[cik] = nil
        deletes.append(cik)
    }

    private static func decode(_ data: Data) -> CompanySnapshot {
        try! CompanyStore.decoder().decode(CompanySnapshot.self, from: data)
    }
}

// MARK: - Directory

/// A scripted `CompanyDirectory`: each refresh returns the next scripted state (the last one repeats), and a search
/// finds the listings whose name or ticker contains the query, once the list is ready.
actor CoordinatorFakeDirectory: CompanyDirectory {

    private(set) var refreshes: [Bool] = []
    private(set) var searches: [String] = []
    private var results: [DirectoryState]
    private var listings: [CompanyListing]
    private var current: DirectoryState = .empty
    private var refreshGate: CoordinatorGate?
    private var searchGates: [String: CoordinatorGate] = [:]

    init(results: [DirectoryState] = [.ready(CoordinatorSamples.earlier)],
         listings: [CompanyListing] = [CoordinatorSamples.northvale, CoordinatorSamples.northwick,
                                       CoordinatorSamples.quillon, CoordinatorSamples.larkspur]) {
        self.results = results
        self.listings = listings
    }

    func script(results: [DirectoryState]) { self.results = results }
    func hold(refresh gate: CoordinatorGate?) { refreshGate = gate }
    func hold(search query: String, at gate: CoordinatorGate) { searchGates[query] = gate }

    func refresh(online: Bool) async -> DirectoryState {
        refreshes.append(online)
        let state = results.count > 1 ? results.removeFirst() : results[0]
        await refreshGate?.pass()
        current = state
        return state
    }

    func state() -> DirectoryState { current }

    func search(_ query: String, limit: Int) async -> [CompanyListing] {
        searches.append(query)
        if let gate = searchGates[query] { await gate.pass() }
        guard case .ready = current else { return [] }
        let needle = query.lowercased()
        return Array(listings.filter {
            $0.name.lowercased().contains(needle) || $0.tickers.contains { $0.lowercased().contains(needle) }
        }.prefix(limit))
    }
}

// MARK: - Harness

/// A coordinator wired to the fakes, with its library loaded.
@MainActor
struct CoordinatorHarness {
    let builder: CoordinatorFakeBuilder
    let store: CoordinatorFakeStore
    let writer: CoordinatorFakeWriter
    let library: Library
    let connectivity: FixedConnectivity
    let coordinator: BuildCoordinator

    static func make(saved: [CompanySnapshot] = [], online: Bool = true,
                     availability: WriterAvailability = .available,
                     builder: CoordinatorFakeBuilder = CoordinatorFakeBuilder(),
                     store: CoordinatorFakeStore? = nil) async -> CoordinatorHarness {
        let store = store ?? CoordinatorFakeStore(saved)
        let writer = CoordinatorFakeWriter(availability)
        let library = Library(store: store)
        await library.load()
        let connectivity = FixedConnectivity(isOnline: online)
        let coordinator = BuildCoordinator(builder: builder, store: store, writer: writer, library: library,
                                           connectivity: connectivity, now: { CoordinatorSamples.now })
        return CoordinatorHarness(builder: builder, store: store, writer: writer, library: library,
                                  connectivity: connectivity, coordinator: coordinator)
    }

    /// A second launch: a new coordinator and library over the same store and builder.
    func relaunched() async -> CoordinatorHarness {
        await Self.make(online: connectivity.isOnline, availability: writer.availability, builder: builder,
                        store: store)
    }

    /// Waits for the company's running build to end, if one runs.
    func finish(_ cik: Int) async {
        _ = await coordinator.task(for: cik)?.value
    }

    func snapshotModel(_ listing: CompanyListing) -> SnapshotModel {
        SnapshotModel(listing: listing, coordinator: coordinator, library: library, connectivity: connectivity)
    }

    func snapshotModel(cik: Int) -> SnapshotModel {
        SnapshotModel(cik: cik, listing: nil, coordinator: coordinator, library: library, connectivity: connectivity)
    }
}
