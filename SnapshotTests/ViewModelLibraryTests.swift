//
//  ViewModelLibraryTests.swift
//  SnapshotTests
//
//  LibraryModel (spec, UI and UX > Saved, and D6 rule 5): the rows, newest first, in a fixed time zone; the empty state
//  and the summary; swipe to delete through the coordinator; opening a row. Made-up companies.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("View models: Saved", .timeLimit(.minutes(1)))
@MainActor
struct ViewModelLibraryTests {

    typealias Samples = CoordinatorSamples

    let utc = TimeZone(identifier: "UTC")!

    func model(_ h: CoordinatorHarness) -> LibraryModel {
        LibraryModel(library: h.library, coordinator: h.coordinator, connectivity: h.connectivity, timeZone: utc,
                     now: { Samples.now })
    }

    var threeSaved: [CompanySnapshot] {
        [
            Samples.snapshot(Samples.northvale, savedAt: Date(timeIntervalSince1970: 1_797_300_000)),  // Dec 15, 2026
            Samples.snapshot(Samples.larkspur, savedAt: Date(timeIntervalSince1970: 1_797_400_000)),   // Dec 16, 2026
            Samples.snapshot(Samples.quillon, savedAt: Date(timeIntervalSince1970: 1_765_000_000)),    // Dec 6, 2025
        ]
    }

    @Test("Rows read '<name> · Annual report 2025 · saved Dec 16', newest first")
    func rows() async throws {
        let h = await CoordinatorHarness.make(saved: threeSaved)
        let model = model(h)
        let rows = model.rows
        #expect(rows.map(\.id) == [Samples.larkspur.cik, Samples.northvale.cik, Samples.quillon.cik])
        #expect(rows.map(\.display.text) == [
            "Larkspur Freight · Annual report 2025 · saved Dec 16",
            "Northvale Instruments · Annual report 2025 · saved Dec 15",
            "Quillon Health · Annual report 2025 · saved Dec 6, 2025",
        ])
        for row in rows {
            #expect(row.display == SnapshotPresenter.savedRow(name: row.company.name,
                                                              fiscalYear: row.company.fiscalYear,
                                                              savedAt: row.company.savedAt, timeZone: utc,
                                                              now: Samples.now))
        }
        #expect(!model.isEmpty)
        #expect(model.summary == Copy.Saved.summary(count: 3))
        #expect(model.summary == "3 companies · all available offline")
    }

    @Test("The saved date follows the given time zone")
    func timeZone() async throws {
        let late = Samples.snapshot(Samples.northvale, savedAt: Date(timeIntervalSince1970: 1_797_300_000))
        let h = await CoordinatorHarness.make(saved: [late])
        let honolulu = LibraryModel(library: h.library, coordinator: h.coordinator, connectivity: h.connectivity,
                                 timeZone: TimeZone(identifier: "Pacific/Honolulu")!, now: { Samples.now })
        #expect(honolulu.rows.first?.display.subtitle == "Annual report 2025 · saved Dec 14")
    }

    @Test("Nothing saved: empty, no summary, no rows")
    func empty() async {
        let h = await CoordinatorHarness.make()
        let model = model(h)
        #expect(model.isEmpty)
        #expect(model.summary == nil)
        #expect(model.rows.isEmpty)
    }

    @Test("Swipe to delete removes the file and the row through the coordinator")
    func delete() async throws {
        let h = await CoordinatorHarness.make(saved: threeSaved)
        let model = model(h)
        await model.delete(cik: Samples.northvale.cik)
        #expect(model.rows.map(\.id) == [Samples.larkspur.cik, Samples.quillon.cik])
        #expect(await h.store.bytes(cik: Samples.northvale.cik) == nil)
        #expect(await h.store.deletes == [Samples.northvale.cik])
        #expect(model.summary == Copy.Saved.summary(count: 2))

        await model.delete(at: IndexSet(integer: 0))
        #expect(model.rows.map(\.id) == [Samples.quillon.cik])
        #expect(await h.store.deletes == [Samples.northvale.cik, Samples.larkspur.cik])
    }

    @Test("Deleting a company whose texts are being written cancels its build first")
    func deleteRunning() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(textsOnCancel: Samples.written)
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        let model = model(h)
        model.open(cik: Samples.northvale.cik)
        await texts.arrived()
        let task = try #require(h.coordinator.task(for: Samples.northvale.cik))

        await model.delete(cik: Samples.northvale.cik)
        _ = await task.value
        #expect(model.isEmpty)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: Samples.northvale.cik) == nil)
    }

    @Test("Opening a row starts the company's build: its saved copy, completed")
    func open() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        let model = model(h)
        model.open(cik: Samples.northvale.cik)
        #expect(h.coordinator.build(for: Samples.northvale.cik)?.isRunning == true)
        await h.finish(Samples.northvale.cik)
        #expect(h.coordinator.build(for: Samples.northvale.cik)?.snapshot?.texts == Samples.written)
        #expect(!model.isOnline)
    }

    @Test("A new save adds a row at the top")
    func newSave() async throws {
        let h = await CoordinatorHarness.make(saved: threeSaved)
        let model = model(h)
        h.coordinator.open(listing: Samples.northwick)
        await h.finish(Samples.northwick.cik)
        #expect(model.rows.first?.id == Samples.northwick.cik)
        #expect(model.rows.first?.display.subtitle == "Annual report 2025 · saved Dec 17")
        #expect(model.rows.count == 4)
    }
}
