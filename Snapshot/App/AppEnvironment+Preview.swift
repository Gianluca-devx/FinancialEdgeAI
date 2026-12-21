//
//  AppEnvironment+Preview.swift
//  Snapshot
//
//  An environment for the previews of the wired screens (Debug builds only), built from in-memory fakes and the made-up
//  companies of PreviewSamples. No request leaves it: its SEC client fails every request as if offline, and the
//  company list, the store, the builder and the writer never touch the network.
//

#if DEBUG
import Foundation

extension AppEnvironment {

    /// The made-up companies of the preview company list (CIKs from 9,900,101; none is a real company).
    nonisolated static let previewListings: [CompanyListing] = [
        CompanyListing(cik: PreviewSamples.northvaleCIK, name: "Northvale Instruments", tickers: ["NVLI"],
                       exchange: "Nasdaq"),
        CompanyListing(cik: PreviewSamples.quillonCIK, name: "Quillon Health", tickers: ["QLHC"], exchange: "Nasdaq"),
        CompanyListing(cik: 9_900_103, name: "Northgale Freight", tickers: ["NGFR"], exchange: "NYSE"),
        CompanyListing(cik: 9_900_104, name: "Northmere Bancshares", tickers: ["NMBK"], exchange: "Nasdaq"),
        CompanyListing(cik: 9_900_105, name: "Halvard Systems", tickers: ["HALV", "HALVW"], exchange: nil),
    ]

    /// An environment for previews.
    /// - Parameters:
    ///   - welcomeSeen: false shows the Welcome screen first.
    ///   - saved: the saved companies, in the Library from the start.
    ///   - isOnline: the online state the screens see.
    static func preview(welcomeSeen: Bool = true,
                        saved: [CompanySnapshot] = [PreviewSamples.northvale(), PreviewSamples.quillon],
                        isOnline: Bool = true) -> AppEnvironment {
        // One suite per Welcome state, so two previews never share the flag.
        let defaults = UserDefaults(suiteName: "snapshot.preview.welcome.\(welcomeSeen)") ?? .standard
        defaults.set(welcomeSeen, forKey: RootView.welcomeKey)
        let client = PreviewClient()
        let environment = AppEnvironment(
            client: client,
            store: PreviewStore(saved),
            directory: PreviewDirectory(listings: previewListings),
            writer: PreviewWriter(),
            builder: PreviewBuilder(),
            connectivity: FixedConnectivity(isOnline: isOnline),
            defaults: defaults)
        for snapshot in saved { environment.library.didSave(snapshot) }
        return environment
    }
}

/// Fails every request as if offline: a preview never reaches the SEC.
nonisolated struct PreviewClient: SECFetching {
    func data(from url: URL) async throws -> Data {
        throw SECError.offline
    }
}

/// The saved companies, in memory.
actor PreviewStore: CompanyStoring {
    private var snapshots: [Int: CompanySnapshot]

    init(_ snapshots: [CompanySnapshot]) {
        self.snapshots = Dictionary(snapshots.map { ($0.cik, $0) }, uniquingKeysWith: { _, last in last })
    }

    func all() -> [CompanySnapshot] {
        snapshots.values.sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.cik < $1.cik }
    }

    func load(cik: Int) -> CompanySnapshot? { snapshots[cik] }
    func save(_ snapshot: CompanySnapshot) { snapshots[snapshot.cik] = snapshot }
    func delete(cik: Int) { snapshots[cik] = nil }
}

/// The company list, cached and ready; it matches a ticker or a name that contains the query.
nonisolated struct PreviewDirectory: CompanyDirectory {
    let listings: [CompanyListing]
    /// Dec 1, 2026.
    static let cachedAt = Date(timeIntervalSince1970: 1_796_083_200)

    func refresh(online: Bool) async -> DirectoryState { .ready(Self.cachedAt) }
    func state() async -> DirectoryState { .ready(Self.cachedAt) }

    func search(_ query: String, limit: Int) async -> [CompanyListing] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        return Array(listings.filter { listing in
            listing.name.lowercased().contains(query) || listing.tickers.contains { $0.lowercased().hasPrefix(query) }
        }.prefix(limit))
    }
}

/// Builds Northvale's made-up numbers and texts for any company, under the company's own name.
nonisolated struct PreviewBuilder: SnapshotBuilding {
    func numbers(for listing: CompanyListing) async throws -> CompanySnapshot {
        let sample = PreviewSamples.northvale(texts: .pending)
        return CompanySnapshot(schemaVersion: sample.schemaVersion, cik: listing.cik, name: listing.name,
                               tickers: listing.tickers, exchange: listing.exchange, industry: sample.industry,
                               fiscalYear: sample.fiscalYear, filing: sample.filing, metrics: sample.metrics,
                               businessText: nil, texts: .pending, savedAt: sample.savedAt)
    }

    func businessText(for snapshot: CompanySnapshot) async throws -> BusinessText? {
        BusinessText(text: PreviewSamples.businessText, words: 40, truncated: false, foundBy: .heading)
    }

    func texts(from business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts {
        PreviewSamples.TextState.written.texts
    }
}

/// Apple Intelligence, available, writing the made-up texts.
nonisolated struct PreviewWriter: SectionWriter {
    var availability: WriterAvailability { .available }

    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection {
        RawSection(text: section == .overview ? PreviewSamples.overviewText : PreviewSamples.businessText,
                   wasCut: false)
    }
}
#endif
