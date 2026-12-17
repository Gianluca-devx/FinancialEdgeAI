//
//  CoordinatorLibraryTests.swift
//  SnapshotTests
//
//  Library (spec, Logic > Library): loaded from the store newest first, updated in memory after a save and a delete,
//  and never losing a save made while it loads. Made-up companies.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Coordinator: library", .timeLimit(.minutes(1)))
@MainActor
struct CoordinatorLibraryTests {

    typealias Samples = CoordinatorSamples

    @Test("Load reads the store, newest first")
    func load() async {
        let older = Samples.snapshot(Samples.northvale, savedAt: Samples.earlier)
        let newer = Samples.snapshot(Samples.quillon, savedAt: Samples.now)
        let library = Library(store: CoordinatorFakeStore([older, newer]))
        #expect(!library.isLoaded)
        #expect(library.companies.isEmpty)
        await library.load()
        #expect(library.isLoaded)
        #expect(library.companies == [SavedCompany(newer), SavedCompany(older)])
        #expect(library.contains(cik: Samples.northvale.cik))
        #expect(!library.contains(cik: Samples.northwick.cik))
        #expect(library.company(cik: Samples.quillon.cik)?.name == "Quillon Health")
    }

    @Test("A summary keeps the company's name, tickers, fiscal year and savedAt")
    func summary() {
        let snapshot = Samples.snapshot(Samples.northwick, savedAt: Samples.earlier)
        let company = SavedCompany(snapshot)
        #expect(company == SavedCompany(cik: 9_900_102, name: "Northwick Biolabs", tickers: ["NWBL", "NWBLW"],
                                        fiscalYear: 2025, savedAt: Samples.earlier))
        #expect(company.id == 9_900_102)
    }

    @Test("A save replaces the old summary and moves it to its place by savedAt")
    func didSave() async {
        let northvale = Samples.snapshot(Samples.northvale, savedAt: Samples.earlier)
        let quillon = Samples.snapshot(Samples.quillon, savedAt: Samples.earlier.addingTimeInterval(60))
        let library = Library(store: CoordinatorFakeStore([northvale, quillon]))
        await library.load()
        #expect(library.companies.map(\.cik) == [Samples.quillon.cik, Samples.northvale.cik])

        var resaved = northvale
        resaved.savedAt = Samples.now
        library.didSave(resaved)
        #expect(library.companies.map(\.cik) == [Samples.northvale.cik, Samples.quillon.cik])
        #expect(library.companies.count == 2)
        #expect(library.company(cik: Samples.northvale.cik)?.savedAt == Samples.now)

        library.didSave(Samples.snapshot(Samples.larkspur, savedAt: Samples.earlier))
        #expect(library.companies.map(\.cik) == [Samples.northvale.cik, Samples.quillon.cik, Samples.larkspur.cik])
    }

    @Test("Ties in savedAt put the lower CIK first, as the store does")
    func ties() {
        let companies = [
            SavedCompany(Samples.snapshot(Samples.quillon, savedAt: Samples.earlier)),
            SavedCompany(Samples.snapshot(Samples.northvale, savedAt: Samples.earlier)),
        ]
        #expect(Library.ordered(companies).map(\.cik) == [Samples.northvale.cik, Samples.quillon.cik])
    }

    @Test("A delete removes the summary; deleting an unknown company does nothing")
    func didDelete() async {
        let library = Library(store: CoordinatorFakeStore([Samples.snapshot(Samples.northvale)]))
        await library.load()
        library.didDelete(cik: Samples.quillon.cik)
        #expect(library.companies.count == 1)
        library.didDelete(cik: Samples.northvale.cik)
        #expect(library.companies.isEmpty)
        #expect(!library.contains(cik: Samples.northvale.cik))
    }

    @Test("A save made while the library loads is not lost")
    func saveDuringLoad() async {
        let store = CoordinatorFakeStore([Samples.snapshot(Samples.northvale, savedAt: Samples.earlier)])
        let library = Library(store: store)
        let gate = CoordinatorGate()
        await store.hold(all: gate)
        let loading = Task { await library.load() }
        await gate.arrived()

        let quillon = Samples.snapshot(Samples.quillon, savedAt: Samples.now)
        try? await store.save(quillon)
        library.didSave(quillon)
        gate.open()
        await loading.value

        #expect(library.isLoaded)
        #expect(library.companies.map(\.cik) == [Samples.quillon.cik, Samples.northvale.cik])
    }
}
