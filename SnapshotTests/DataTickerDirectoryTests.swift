//
//  DataTickerDirectoryTests.swift
//  SnapshotTests
//
//  TickerDirectory (spec D7, Logic, Tests > TickerDirectory): the 7-day cache online and offline, a failed download,
//  the states, and one listing per CIK. Temporary directories, an injected date, and a fake SEC client.
//

import Foundation
@testable import Snapshot
import Synchronization
import Testing

@Suite("Data: TickerDirectory")
struct DataTickerDirectoryTests {

    // MARK: - Test doubles

    /// Opens once; every waiter before and after passes.
    actor Gate {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            isOpen = true
            for waiter in waiters { waiter.resume() }
            waiters.removeAll()
        }
    }

    /// Answers each call with the next result (the last one repeats), after the gate opens when there is one.
    actor FakeFetcher: SECFetching {
        private let results: [Result<Data, SECError>]
        private let gate: Gate?
        private(set) var urls: [URL] = []

        var calls: Int { urls.count }

        init(_ results: [Result<Data, SECError>], gate: Gate? = nil) {
            self.results = results
            self.gate = gate
        }

        func data(from url: URL) async throws -> Data {
            urls.append(url)
            let result = results[min(urls.count, results.count) - 1]
            if let gate { await gate.wait() }
            return try result.get()
        }
    }

    /// A date the test moves.
    final class SettableNow: Sendable {
        private let storage: Mutex<Date>
        init(_ date: Date) { storage = Mutex(date) }
        var date: Date {
            get { storage.withLock { $0 } }
            set { storage.withLock { $0 = newValue } }
        }
    }

    // MARK: - Helpers

    static let day: TimeInterval = 24 * 60 * 60
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    static func tickers() throws -> Data { try RepoFiles.fixture("Data-tickers.json") }

    /// A second list, as if downloaded later: one more company.
    static let updatedTickers = Data("""
        {"fields":["cik","name","ticker","exchange"],"data":[
        [9900101,"Northvale Instruments, Inc.","NVLI","Nasdaq"],
        [9900108,"Halvard Systems Corp","HALV","NYSE"]
        ]}
        """.utf8)

    /// A new, missing folder two levels deep (the directory creates it).
    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "DataTickerDirectoryTests-\(UUID().uuidString)")
            .appending(path: "Caches/Companies")
    }

    static func remove(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory.deletingLastPathComponent().deletingLastPathComponent())
    }

    static func directory(_ folder: URL, _ fetcher: FakeFetcher, at date: Date) -> TickerDirectory {
        TickerDirectory(directory: folder, client: fetcher, now: { date })
    }

    /// Fills `folder` with a cache downloaded at `t0`.
    static func seedCache(in folder: URL) async throws {
        let fetcher = FakeFetcher([.success(try tickers())])
        let state = await directory(folder, fetcher, at: t0).refresh(online: true)
        #expect(state == .ready(t0))
        #expect(await fetcher.calls == 1)
    }

    static func names(_ listings: [CompanyListing]) -> [String] { listings.map(\.name) }

    // MARK: - States

    @Test("The state is empty before the first refresh, and search finds nothing")
    func emptyAtFirst() async {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let directory = Self.directory(folder, FakeFetcher([.failure(.offline)]), at: Self.t0)
        #expect(await directory.state() == .empty)
        #expect(await directory.search("nvli", limit: 50).isEmpty)
    }

    @Test("No cache, online: the list is downloaded from the SEC, cached in a new folder, and searchable")
    func firstDownload() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let fetcher = FakeFetcher([.success(try Self.tickers())])
        let directory = Self.directory(folder, fetcher, at: Self.t0)

        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await directory.state() == .ready(Self.t0))
        #expect(await fetcher.urls == [SECEndpoints.tickers])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: TickerDirectory.cacheFileName).path))
        #expect(try Data(contentsOf: folder.appending(path: TickerDirectory.cacheFileName)) == Self.tickers())
        #expect(Self.names(await directory.search("nvli", limit: 50)) == ["Northvale Instruments, Inc."])
        #expect(await directory.search("", limit: 50).isEmpty)
    }

    @Test("While the first download runs, the state is loading")
    func loading() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let gate = Gate()
        let fetcher = FakeFetcher([.success(try Self.tickers())], gate: gate)
        let directory = Self.directory(folder, fetcher, at: Self.t0)

        let refresh = Task { await directory.refresh(online: true) }
        while await fetcher.calls == 0 { await Task.yield() }
        #expect(await directory.state() == .loading)
        await gate.open()
        #expect(await refresh.value == .ready(Self.t0))
        #expect(await directory.state() == .ready(Self.t0))
    }

    @Test("A refresh made while one runs joins it: one download")
    func joins() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let gate = Gate()
        let fetcher = FakeFetcher([.success(try Self.tickers())], gate: gate)
        let directory = Self.directory(folder, fetcher, at: Self.t0)

        let first = Task { await directory.refresh(online: true) }
        while await fetcher.calls == 0 { await Task.yield() }
        let second = Task { await directory.refresh(online: false) }
        try await Task.sleep(for: .milliseconds(100))
        await gate.open()
        #expect(await first.value == .ready(Self.t0))
        #expect(await second.value == .ready(Self.t0))
        #expect(await fetcher.calls == 1)
    }

    // MARK: - The cache

    @Test("A fresh cache (3 days) is used as it is, with no download, by a new instance")
    func freshCache() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let fetcher = FakeFetcher([.failure(.blocked)])
        let directory = Self.directory(folder, fetcher, at: Self.t0 + 3 * Self.day)
        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await fetcher.calls == 0)
        #expect(Self.names(await directory.search("quillon", limit: 50)) == ["Quillon Health Inc"])

        // A second refresh changes nothing.
        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await fetcher.calls == 0)
    }

    @Test("A cache just under 7 days old is fresh; at 7 days it is stale")
    func sevenDays() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let almost = FakeFetcher([.success(Self.updatedTickers)])
        #expect(await Self.directory(folder, almost, at: Self.t0 + 7 * Self.day - 60).refresh(online: true)
                == .ready(Self.t0))
        #expect(await almost.calls == 0)

        let stale = FakeFetcher([.success(Self.updatedTickers)])
        let at = Self.t0 + 7 * Self.day
        #expect(await Self.directory(folder, stale, at: at).refresh(online: true) == .ready(at))
        #expect(await stale.calls == 1)
    }

    @Test("An 8-day-old cache, online: the list is downloaded again and replaces the cache")
    func staleOnline() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let later = Self.t0 + 8 * Self.day
        let fetcher = FakeFetcher([.success(Self.updatedTickers)])
        let directory = Self.directory(folder, fetcher, at: later)
        #expect(await directory.refresh(online: true) == .ready(later))
        #expect(await fetcher.calls == 1)
        #expect(Self.names(await directory.search("halv", limit: 50)) == ["Halvard Systems Corp"])
        #expect(await directory.search("quillon", limit: 50).isEmpty)

        // The new cache is what a later instance reads offline.
        let offline = Self.directory(folder, FakeFetcher([.failure(.offline)]), at: later + Self.day)
        #expect(await offline.refresh(online: false) == .ready(later))
        #expect(Self.names(await offline.search("halvard", limit: 50)) == ["Halvard Systems Corp"])
    }

    @Test("An 8-day-old cache, offline: the old cache is used, with no download")
    func staleOffline() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let fetcher = FakeFetcher([.success(Self.updatedTickers)])
        let directory = Self.directory(folder, fetcher, at: Self.t0 + 8 * Self.day)
        #expect(await directory.refresh(online: false) == .ready(Self.t0))
        #expect(await fetcher.calls == 0)
        #expect(Self.names(await directory.search("brightmoor", limit: 50)) == ["Brightmoor Foods Co"])

        // Back online, the stale list is downloaded again.
        #expect(await directory.refresh(online: true) == .ready(Self.t0 + 8 * Self.day))
        #expect(await fetcher.calls == 1)
    }

    @Test("An 8-day-old cache stays ready, with its own date and searchable, while a new instance downloads it again")
    func staleReadyDuringDownload() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let later = Self.t0 + 8 * Self.day
        let gate = Gate()
        let fetcher = FakeFetcher([.success(Self.updatedTickers)], gate: gate)
        let directory = Self.directory(folder, fetcher, at: later)
        #expect(await directory.state() == .empty)

        let refresh = Task { await directory.refresh(online: true) }
        while await fetcher.calls == 0 { await Task.yield() }
        #expect(await directory.state() == .ready(Self.t0))
        #expect(Self.names(await directory.search("quillon", limit: 50)) == ["Quillon Health Inc"])
        await gate.open()
        #expect(await refresh.value == .ready(later))
        #expect(await directory.state() == .ready(later))
    }

    @Test("A newer list in memory is kept when its save failed and the older cache is still on disk")
    func failedSaveKeepsNewerList() async throws {
        let folder = Self.temporaryDirectory()
        let manager = FileManager.default
        defer {
            try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            Self.remove(folder)
        }
        try await Self.seedCache(in: folder)
        // A folder that can be read but not written: the next save fails and the old cache stays.
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)

        let later = Self.t0 + 8 * Self.day
        let now = SettableNow(later)
        let fetcher = FakeFetcher([.success(Self.updatedTickers)])
        let directory = TickerDirectory(directory: folder, client: fetcher, now: { now.date })
        #expect(await directory.refresh(online: true) == .ready(later))
        #expect(try Data(contentsOf: folder.appending(path: TickerDirectory.cacheFileName)) == Self.tickers())

        // Offline later, the newer list in memory wins over the older cache on disk.
        now.date = later + Self.day
        #expect(await directory.refresh(online: false) == .ready(later))
        #expect(Self.names(await directory.search("halv", limit: 50)) == ["Halvard Systems Corp"])
        #expect(await directory.search("quillon", limit: 50).isEmpty)
        #expect(await fetcher.calls == 1)
    }

    @Test("An 8-day-old cache whose download fails keeps the old cache",
          arguments: [SECError.blocked, .offline, .http(500), .notFound])
    func staleDownloadFails(error: SECError) async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let fetcher = FakeFetcher([.failure(error)])
        let directory = Self.directory(folder, fetcher, at: Self.t0 + 8 * Self.day)
        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await fetcher.calls == 1)
        #expect(Self.names(await directory.search("nvli", limit: 50)) == ["Northvale Instruments, Inc."])
    }

    @Test("A downloaded file that is not a company list is not cached; the old cache stays")
    func badDownload() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)

        let later = Self.t0 + 8 * Self.day
        let fetcher = FakeFetcher([.success(Data("<html>Not a list</html>".utf8))])
        #expect(await Self.directory(folder, fetcher, at: later).refresh(online: true) == .ready(Self.t0))
        #expect(try Data(contentsOf: folder.appending(path: TickerDirectory.cacheFileName)) == Self.tickers())
    }

    @Test("No cache, offline: failed(.offline), with no download")
    func noCacheOffline() async {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let fetcher = FakeFetcher([.success(Self.updatedTickers)])
        let directory = Self.directory(folder, fetcher, at: Self.t0)
        #expect(await directory.refresh(online: false) == .failed(.offline))
        #expect(await directory.state() == .failed(.offline))
        #expect(await fetcher.calls == 0)
        #expect(await directory.search("nvli", limit: 50).isEmpty)

        // Online again, the list loads.
        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await directory.search("halvard", limit: 50).count == 1)
    }

    @Test("No cache, online, the download fails: failed with the error",
          arguments: [SECError.blocked, .offline, .http(503)])
    func noCacheDownloadFails(error: SECError) async {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let directory = Self.directory(folder, FakeFetcher([.failure(error)]), at: Self.t0)
        #expect(await directory.refresh(online: true) == .failed(error))
        #expect(await directory.state() == .failed(error))
    }

    @Test("No cache, online, the file is not a company list: failed(.badData)")
    func noCacheBadData() async {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let directory = Self.directory(folder, FakeFetcher([.success(Data("[]".utf8))]), at: Self.t0)
        #expect(await directory.refresh(online: true) == .failed(.badData))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: TickerDirectory.cacheFileName).path))
    }

    @Test("A corrupt cache counts as no cache")
    func corruptCache() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        try await Self.seedCache(in: folder)
        try Data("{\"fields\":".utf8).write(to: folder.appending(path: TickerDirectory.cacheFileName))

        let offline = Self.directory(folder, FakeFetcher([.failure(.offline)]), at: Self.t0 + Self.day)
        #expect(await offline.refresh(online: false) == .failed(.offline))

        let fetcher = FakeFetcher([.success(try Self.tickers())])
        let online = Self.directory(folder, fetcher, at: Self.t0 + Self.day)
        #expect(await online.refresh(online: true) == .ready(Self.t0 + Self.day))
        #expect(await fetcher.calls == 1)
    }

    @Test("A list already in memory stays usable when its cache files are removed")
    func removedCache() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let now = SettableNow(Self.t0)
        let fetcher = FakeFetcher([.success(try Self.tickers()), .failure(.blocked)])
        let directory = TickerDirectory(directory: folder, client: fetcher, now: { now.date })
        #expect(await directory.refresh(online: true) == .ready(Self.t0))

        try FileManager.default.removeItem(at: folder)
        now.date = Self.t0 + 8 * Self.day
        #expect(await directory.refresh(online: false) == .ready(Self.t0))
        #expect(await directory.refresh(online: true) == .ready(Self.t0))
        #expect(await fetcher.calls == 2)
        #expect(Self.names(await directory.search("nvli", limit: 50)) == ["Northvale Instruments, Inc."])
    }

    // MARK: - Grouping

    @Test("Rows are grouped into one listing per CIK: tickers in file order, the first ticker's exchange")
    func grouping() throws {
        let listings = try TickerDirectory.listings(from: Self.tickers())
        #expect(listings.map(\.cik) == [9900101, 9900102, 9900103, 9900104, 9900105, 9900106, 9900107])

        let quillon = try #require(listings.first { $0.cik == 9900103 })
        #expect(quillon.name == "Quillon Health Inc")
        #expect(quillon.tickers == ["QLHC", "QLHCW", "QLHB"])
        #expect(quillon.exchange == "Nasdaq")
        #expect(quillon.primaryTicker == "QLHC")

        let calder = try #require(listings.first { $0.cik == 9900106 })
        #expect(calder.exchange == nil)
        #expect(calder.tickers == ["CAFH"])

        #expect(listings.first { $0.cik == 9900105 }?.name == "Élan Rivière Holdings")
    }

    @Test("The exchange is that of the first ticker, also when a row with no ticker comes first")
    func exchangeOfFirstTicker() throws {
        let data = Data(#"""
            {"fields":["cik","name","ticker","exchange"],"data":[
            [9900108,"Halvard Systems Corp","","OTC"],
            [9900108,"Halvard Systems Corp","HALV","NYSE"],
            [9900108,"Halvard Systems Corp","HALVW","Nasdaq"],
            [9900109,"Dorwen Partners",null,"CBOE"]
            ]}
            """#.utf8)
        let listings = try TickerDirectory.listings(from: data)
        #expect(listings == [
            CompanyListing(cik: 9900108, name: "Halvard Systems Corp", tickers: ["HALV", "HALVW"], exchange: "NYSE"),
            CompanyListing(cik: 9900109, name: "Dorwen Partners", tickers: [], exchange: nil),
        ])
    }

    @Test("The directory searches the grouped listings: a second ticker finds its company as one row")
    func directorySearch() async throws {
        let folder = Self.temporaryDirectory()
        defer { Self.remove(folder) }
        let directory = Self.directory(folder, FakeFetcher([.success(try Self.tickers())]), at: Self.t0)
        _ = await directory.refresh(online: true)

        let results = await directory.search("qlhb", limit: 50)
        #expect(results.map(\.cik) == [9900103])
        #expect(results.first?.tickers == ["QLHC", "QLHCW", "QLHB"])
        #expect(await directory.search("elan riviere", limit: 50).map(\.cik) == [9900105])
        #expect(await directory.search("holdings", limit: 1).count == 1)
    }

    @Test("A file that is not a company list is bad data", arguments: [
        "<html></html>", "[]", "{}", #"{"fields":["cik","name"],"data":[]}"#, #"{"fields":["cik","name","ticker"],"data":3}"#,
    ])
    func notAList(text: String) {
        #expect(throws: SECError.badData) { try TickerDirectory.listings(from: Data(text.utf8)) }
    }

    @Test("Columns are found by name, and a CIK may be written as a string")
    func columnsByName() throws {
        let data = Data(#"""
            {"fields":["ticker","exchange","name","cik"],"data":[["NVLI","Nasdaq","Northvale Instruments, Inc.","9900101"],
            ["NWBL","","Northwick Biolabs Corp",9900102]]}
            """#.utf8)
        let listings = try TickerDirectory.listings(from: data)
        #expect(listings == [
            CompanyListing(cik: 9900101, name: "Northvale Instruments, Inc.", tickers: ["NVLI"], exchange: "Nasdaq"),
            CompanyListing(cik: 9900102, name: "Northwick Biolabs Corp", tickers: ["NWBL"], exchange: nil),
        ])
    }
}
