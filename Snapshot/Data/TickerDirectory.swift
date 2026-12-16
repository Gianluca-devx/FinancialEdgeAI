//
//  TickerDirectory.swift
//  Snapshot
//
//  The SEC's company list, downloaded once and cached on disk (spec D7, Logic). The cache is fresh for 7 days; a stale
//  cache is refreshed when online and still used offline or when the download fails, so search works offline.
//

import Foundation
import os

actor TickerDirectory: CompanyDirectory {

    /// The raw file as downloaded.
    nonisolated static let cacheFileName = "company_tickers_exchange.json"
    /// The download date of the raw file.
    nonisolated static let cacheInfoFileName = "company_tickers_exchange.info.json"
    /// How long a cached list counts as fresh.
    nonisolated static let freshness: TimeInterval = 7 * 24 * 60 * 60

    private nonisolated static let logger = Logger(subsystem: "GianlucaPascarella.Dev.Snapshot", category: "TickerDirectory")

    private let directory: URL
    private let client: any SECFetching
    private let now: @Sendable () -> Date

    private var current: DirectoryState = .empty
    /// The list in memory and its download date, set together by `install`.
    private var index: SearchIndex?
    private var indexDate: Date?
    private var running: Task<DirectoryState, Never>?

    init(directory: URL, client: any SECFetching, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.client = client
        self.now = now
    }

    // MARK: - CompanyDirectory

    /// Brings the list up to date (spec D7). A call made while a refresh runs joins it.
    func refresh(online: Bool) async -> DirectoryState {
        if let running { return await running.value }
        let task = Task { await self.performRefresh(online: online) }
        running = task
        let state = await task.value
        running = nil
        return state
    }

    func state() -> DirectoryState { current }

    /// The best matches by ticker or name (`CompanySearch`); none before the list is loaded or for an empty query.
    func search(_ query: String, limit: Int) -> [CompanyListing] {
        guard let index else { return [] }
        return CompanySearch.results(for: query, in: index, limit: limit)
    }

    // MARK: - Refresh

    private func performRefresh(online: Bool) async -> DirectoryState {
        let cachedDate = loadCache()
        if let cachedDate, isFresh(cachedDate) {
            current = .ready(cachedDate)
            return current
        }
        guard online else {
            current = cachedDate.map { .ready($0) } ?? .failed(.offline)
            return current
        }
        // A stale cache stays searchable, and `ready` with its own date, during the download (also on the first
        // refresh after launch, when the state is still `empty`).
        current = cachedDate.map { .ready($0) } ?? .loading
        do {
            let data = try await client.data(from: SECEndpoints.tickers)
            let listings = try Self.listings(from: data)
            let date = now()
            save(data, downloadedAt: date)
            install(listings, date: date)
            current = .ready(date)
        } catch {
            let secError = error as? SECError ?? .badData
            Self.logger.error("Company list download failed: \(String(describing: error), privacy: .public)")
            current = cachedDate.map { .ready($0) } ?? .failed(secError)
        }
        return current
    }

    /// Fresh for 7 days from its download; a date in the future (the clock moved back) counts as stale.
    private func isFresh(_ date: Date) -> Bool {
        let age = now().timeIntervalSince(date)
        return age >= 0 && age < Self.freshness
    }

    private func install(_ listings: [CompanyListing], date: Date) {
        index = CompanySearch.index(listings)
        indexDate = date
    }

    // MARK: - Cache

    private nonisolated struct CacheInfo: Codable {
        let downloadedAt: Date
    }

    private var cacheURL: URL { directory.appending(path: Self.cacheFileName) }
    private var cacheInfoURL: URL { directory.appending(path: Self.cacheInfoFileName) }

    /// The download date of the usable list: the newer of the list in memory and the cache on disk, the disk one loaded
    /// into the index when it is newer; the list in memory when the files were removed, cannot be read, or are older
    /// (a save that failed); nil when there is neither.
    private func loadCache() -> Date? {
        guard let infoData = try? Data(contentsOf: cacheInfoURL),
              let info = try? JSONDecoder().decode(CacheInfo.self, from: infoData)
        else { return indexDate }
        if let indexDate, indexDate >= info.downloadedAt { return indexDate }
        do {
            let listings = try Self.listings(from: Data(contentsOf: cacheURL))
            install(listings, date: info.downloadedAt)
            return info.downloadedAt
        } catch {
            Self.logger.error("Cached company list unreadable: \(String(describing: error), privacy: .public)")
            return indexDate
        }
    }

    /// Saves the raw file, then its date. A failed save is logged: the list stays usable in memory.
    private func save(_ data: Data, downloadedAt date: Date) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: cacheURL, options: .atomic)
            try JSONEncoder().encode(CacheInfo(downloadedAt: date)).write(to: cacheInfoURL, options: .atomic)
        } catch {
            Self.logger.error("Company list not cached: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Parsing

    /// The company list file (`{"fields": ["cik","name","ticker","exchange"], "data": [[…]]}`) grouped into one
    /// listing per CIK, in the order each CIK first appears: its tickers in file order, the name of its first row, and
    /// the exchange of its first ticker (a null or empty exchange gives nil). A malformed row is skipped. Throws
    /// `SECError.badData` when the file is not a company list.
    nonisolated static func listings(from data: Data) throws -> [CompanyListing] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = object["fields"] as? [String], let rows = object["data"] as? [Any],
              let cikColumn = fields.firstIndex(of: "cik"), let nameColumn = fields.firstIndex(of: "name"),
              let tickerColumn = fields.firstIndex(of: "ticker")
        else { throw SECError.badData }
        let exchangeColumn = fields.firstIndex(of: "exchange")
        let width = max(cikColumn, nameColumn, tickerColumn, exchangeColumn ?? 0) + 1

        var order: [Int] = []
        var groups: [Int: (name: String, tickers: [String], exchange: String?)] = [:]
        for case let row as [Any] in rows where row.count >= width {
            guard let cik = cikValue(row[cikColumn]), let name = row[nameColumn] as? String else { continue }
            let ticker = (row[tickerColumn] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let exchange = exchangeColumn.flatMap { row[$0] as? String }.flatMap { $0.isEmpty ? nil : $0 }
            if var group = groups[cik] {
                if !ticker.isEmpty, !group.tickers.contains(ticker) {
                    // A row with no ticker came first: the exchange is that of the first ticker.
                    if group.tickers.isEmpty { group.exchange = exchange }
                    group.tickers.append(ticker)
                }
                groups[cik] = group
            } else {
                groups[cik] = (name, ticker.isEmpty ? [] : [ticker], ticker.isEmpty ? nil : exchange)
                order.append(cik)
            }
        }
        return order.compactMap { cik in
            groups[cik].map { CompanyListing(cik: cik, name: $0.name, tickers: $0.tickers, exchange: $0.exchange) }
        }
    }

    /// A CIK written as a JSON integer or as a string of digits.
    private nonisolated static func cikValue(_ value: Any) -> Int? {
        let cik = (value as? String).flatMap { Int($0) } ?? value as? Int
        return cik.flatMap { $0 > 0 ? $0 : nil }
    }
}
