//
//  Library.swift
//  Snapshot
//
//  The saved companies' summaries (spec, Logic > Library): loaded from the store at launch, then updated in memory after
//  every save and delete by the `BuildCoordinator`. Search reads it for the "Saved" mark and the recent rows, Saved for
//  its rows, and the snapshot screen for its "Available offline" badge.
//

import Foundation
import Observation

/// What Search, Saved and the badge need to know about one saved company.
nonisolated struct SavedCompany: Sendable, Hashable, Identifiable {
    let cik: Int
    let name: String
    /// In file order; the first is the one shown.
    let tickers: [String]
    let fiscalYear: Int
    let savedAt: Date

    var id: Int { cik }

    init(cik: Int, name: String, tickers: [String], fiscalYear: Int, savedAt: Date) {
        self.cik = cik
        self.name = name
        self.tickers = tickers
        self.fiscalYear = fiscalYear
        self.savedAt = savedAt
    }

    init(_ snapshot: CompanySnapshot) {
        self.init(cik: snapshot.cik, name: snapshot.name, tickers: snapshot.tickers, fiscalYear: snapshot.fiscalYear,
                  savedAt: snapshot.savedAt)
    }
}

@MainActor @Observable
final class Library {

    /// The newest saved first; on a tie, the lower CIK first (the store's order).
    private(set) var companies: [SavedCompany] = []
    /// True once `load()` has read the store.
    private(set) var isLoaded = false

    private let store: any CompanyStoring

    /// Counts the in-memory changes, so a `load()` that raced with a save or a delete reads the store again.
    @ObservationIgnored private var revision = 0

    init(store: any CompanyStoring) {
        self.store = store
    }

    /// Reads every saved company from the store. A save or a delete made while the store is read wins: the store is
    /// read again (at most three times in all), so the list never loses a change made meanwhile.
    func load() async {
        for _ in 0..<3 {
            let start = revision
            let snapshots = await store.all()
            guard start == revision else { continue }
            companies = Self.ordered(snapshots.map(SavedCompany.init))
            isLoaded = true
            return
        }
        // Changes kept coming: they are in memory already, so keep the list as it is.
        isLoaded = true
    }

    func contains(cik: Int) -> Bool {
        companies.contains { $0.cik == cik }
    }

    func company(cik: Int) -> SavedCompany? {
        companies.first { $0.cik == cik }
    }

    /// A company was saved: it replaces its old summary and moves to its place by `savedAt`.
    func didSave(_ snapshot: CompanySnapshot) {
        revision += 1
        var list = companies.filter { $0.cik != snapshot.cik }
        list.append(SavedCompany(snapshot))
        companies = Self.ordered(list)
    }

    /// A company's file was deleted.
    func didDelete(cik: Int) {
        revision += 1
        guard contains(cik: cik) else { return }
        companies.removeAll { $0.cik == cik }
    }

    /// The newest saved first, the lower CIK first on a tie, as `CompanyStore.all()` orders them.
    nonisolated static func ordered(_ companies: [SavedCompany]) -> [SavedCompany] {
        companies.sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.cik < $1.cik }
    }
}
