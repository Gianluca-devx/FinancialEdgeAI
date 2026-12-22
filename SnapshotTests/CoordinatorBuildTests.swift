//
//  CoordinatorBuildTests.swift
//  SnapshotTests
//
//  BuildCoordinator (spec, Tests > BuildCoordinator, Logic > BuildCoordinator and D6), with a scripted builder, an
//  in-memory store that records every save with its bytes, and a writer whose availability is set by hand. Gates hold a
//  step so a test can act in between; no test sleeps. Every company and number is made up.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Coordinator: builds", .timeLimit(.minutes(1)))
@MainActor
struct CoordinatorBuildTests {

    typealias Samples = CoordinatorSamples

    let northvale = CoordinatorSamples.northvale
    var cik: Int { northvale.cik }
    /// `CoordinatorSamples.now` rounded down to whole seconds.
    let savedAt = Date(timeIntervalSince1970: 1_797_500_000)

    // MARK: - A new company

    @Test("A new company saves the numbers before the texts, then the business text, then the texts")
    func newCompanySavesNumbersFirst() async throws {
        let h = await CoordinatorHarness.make()
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)

        h.coordinator.open(listing: northvale)
        await texts.arrived()

        let first = await h.store.saves
        try #require(first.count == 2)
        let numbers = first[0].snapshot
        #expect(numbers.metrics == PresentationSamples.metrics)
        #expect(numbers.texts == .pending)
        #expect(numbers.businessText == nil)
        #expect(numbers.savedAt == savedAt, "savedAt is rounded down to whole seconds")
        // D5 rule 9: the located text is stored before Apple's model writes, with the texts still nil.
        let located = first[1].snapshot
        #expect(located.businessText == Samples.business)
        #expect(located.texts == .pending)
        #expect(located.metrics == PresentationSamples.metrics)
        #expect(h.library.contains(cik: cik))
        let shown = try #require(h.coordinator.build(for: cik))
        #expect(shown.snapshot?.metrics == PresentationSamples.metrics, "the numbers show before the texts")
        #expect(shown.isRunning)
        #expect(shown.stage == .writingSummary)

        texts.open()
        await h.finish(cik)

        let saves = await h.store.saves
        try #require(saves.count == 3)
        let complete = saves[2].snapshot
        #expect(complete.texts == Samples.written)
        #expect(complete.businessText == Samples.business)
        #expect(complete.metrics == PresentationSamples.metrics)
        #expect(h.builder.calls == [.numbers(cik), .businessText(cik), .texts(.available)])
        #expect(h.coordinator.build(for: cik)
                == .init(stage: .done, snapshot: complete, error: nil, isRunning: false))
        #expect(h.library.company(cik: cik) == SavedCompany(complete))
    }

    @Test("\"Finding the annual report…\" stays while the submissions load, until the builder reports the report found")
    func findingReportWhileSubmissionsLoad() async throws {
        let h = await CoordinatorHarness.make()
        let numbers = CoordinatorGate()
        h.builder.hold(numbers: numbers)
        let found = CoordinatorGate()
        h.builder.hold(reportFound: found)
        let business = CoordinatorGate()
        h.builder.hold(business: business)

        h.coordinator.open(listing: northvale)
        await numbers.arrived()
        #expect(h.coordinator.build(for: cik)?.stage == .findingReport,
                "the numbers step has not found the report yet")

        numbers.open()
        await found.arrived()
        #expect(h.coordinator.build(for: cik)?.stage == .readingNumbers, "the builder's report moves the line on")

        found.open()
        await business.arrived()
        #expect(h.coordinator.build(for: cik)?.stage == .readingDescription)
        business.open()
        await h.finish(cik)
        #expect(h.coordinator.build(for: cik)?.stage == .done)
    }

    @Test("A new company whose Item 1 is not found is saved with both texts not found")
    func descriptionNotFound() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(business: [.success(nil)])
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        let saved = try #require(await h.store.load(cik: cik))
        #expect(saved.businessText == nil)
        #expect(saved.texts == CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound))
        #expect(await h.store.saves.count == 2)
    }

    @Test("Leaving the screen does not cancel the build")
    func leavingDoesNotCancel() async throws {
        let h = await CoordinatorHarness.make()
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        let never = CoordinatorGate()
        do {
            let model = h.snapshotModel(northvale)
            // The screen's own task, cancelled when the screen goes away; the model goes with it.
            let screen = Task {
                model.appear()
                await never.pass()
            }
            await texts.arrived()
            screen.cancel()
            await screen.value
        }
        texts.open()
        await h.finish(cik)

        let saves = await h.store.saves
        #expect(saves.count == 3)
        #expect(saves.last?.snapshot.texts == Samples.written)
        #expect(h.builder.textsCalls == 1)
    }

    @Test("A second request joins the first: the numbers are read once")
    func secondRequestJoins() async throws {
        let h = await CoordinatorHarness.make()
        let numbers = CoordinatorGate()
        h.builder.hold(numbers: numbers)

        h.coordinator.open(listing: northvale)
        let first = try #require(h.coordinator.task(for: cik))
        await numbers.arrived()
        h.coordinator.open(listing: northvale)
        h.coordinator.open(cik: cik)
        h.snapshotModel(northvale).appear()
        h.snapshotModel(cik: cik).appear()
        #expect(h.coordinator.task(for: cik) == first)

        let refreshing = Task { await h.coordinator.refresh(cik: cik) }
        await Task.yield()
        await Task.yield()
        numbers.open()
        await h.finish(cik)

        #expect(await refreshing.value == .updated)
        #expect(h.builder.numbersCalls == 1)
        #expect(h.builder.businessCalls == 1)
        #expect(h.builder.textsCalls == 1)
        #expect(await h.store.saves.count == 3)
    }

    @Test("Two companies build side by side")
    func twoCompanies() async throws {
        let h = await CoordinatorHarness.make()
        h.coordinator.open(listing: northvale)
        h.coordinator.open(listing: Samples.quillon)
        await h.finish(cik)
        await h.finish(Samples.quillon.cik)
        #expect(h.builder.numbersCalls == 2)
        #expect(h.library.contains(cik: cik))
        #expect(h.library.contains(cik: Samples.quillon.cik))
    }

    @Test("A cancel between the saves leaves nil texts, never failed")
    func cancelBetweenSaves() async throws {
        let h = await CoordinatorHarness.make()
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        h.coordinator.open(listing: northvale)
        await texts.arrived()

        let task = try #require(h.coordinator.task(for: cik))
        h.coordinator.cancel(cik: cik)
        _ = await task.value

        #expect(await h.store.saves.count == 2, "only the numbers and the business text are saved")
        let saved = try #require(await h.store.load(cik: cik))
        #expect(saved.texts == .pending)
        #expect(saved.businessText == Samples.business)
        let build = try #require(h.coordinator.build(for: cik))
        #expect(build.snapshot?.texts == .pending)
        #expect(!build.isRunning)
        #expect(build.error == nil)
        #expect(h.library.contains(cik: cik))
    }

    @Test("A cancel during the document step saves nothing more")
    func cancelDuringDocument() async throws {
        let h = await CoordinatorHarness.make()
        let business = CoordinatorGate()
        h.builder.hold(business: business)
        h.coordinator.open(listing: northvale)
        await business.arrived()
        let task = try #require(h.coordinator.task(for: cik))
        h.coordinator.cancel(cik: cik)
        _ = await task.value
        #expect(await h.store.saves.count == 1)
        #expect(h.builder.textsCalls == 0)
        #expect(h.coordinator.build(for: cik)?.error == nil)
    }

    @Test("A cancel while the numbers are being saved reads no document; the list follows the file written")
    func cancelDuringFirstSave() async throws {
        let h = await CoordinatorHarness.make()
        let saving = CoordinatorGate(releasesOnCancel: false)
        await h.store.hold(save: 1, at: saving)
        h.coordinator.open(listing: northvale)
        await saving.arrived()

        let task = try #require(h.coordinator.task(for: cik))
        h.coordinator.cancel(cik: cik)
        saving.open()
        _ = await task.value

        #expect(h.builder.businessCalls == 0, "the cancellation check after the first save")
        #expect(h.builder.textsCalls == 0)
        #expect(await h.store.saves.count == 1)
        let saved = try #require(await h.store.load(cik: cik))
        #expect(saved.texts == .pending)
        #expect(h.library.contains(cik: cik), "the file exists, so the list shows it (no delete is running)")
        #expect(h.coordinator.build(for: cik)?.error == nil)
    }

    @Test("A network failure on the document step keeps the saved numbers and leaves the texts nil")
    func documentFailureOnNewCompany() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(business: [.failure(BuildError.network(.blocked)), .success(Samples.business)])
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)

        #expect(await h.store.saves.count == 1)
        let saved = try #require(await h.store.load(cik: cik))
        #expect(saved.texts == .pending)
        #expect(saved.businessText == nil)
        #expect(h.coordinator.build(for: cik)?.error == nil, "the numbers are on screen: no edge state")
        #expect(model.edgeState == nil)
        let display = try #require(model.display)
        #expect(display.overview.body == Copy.Sections.notWrittenYet)
        #expect(display.business.body == Copy.Sections.notWrittenYet)

        // The next open while online runs the document step again and writes the texts.
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        let completed = try #require(await h.store.load(cik: cik))
        #expect(completed.texts == Samples.written)
        #expect(completed.businessText == Samples.business)
        #expect(h.builder.numbersCalls == 1)
    }

    @Test("A new company interrupted during the texts keeps its business text, and the next launch writes them offline")
    func interruptedDuringTextsCompletesOffline() async throws {
        let h = await CoordinatorHarness.make()
        let texts = CoordinatorGate(releasesOnCancel: false)
        h.builder.hold(texts: texts)
        h.coordinator.open(listing: northvale)
        await texts.arrived()

        // The app ends here, while Apple's model writes (swiped away, or ended in the background): what is on disk.
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.businessText == Samples.business, "D5 rule 9: the located text is stored before the texts")
        #expect(stored.texts == .pending)

        // The next launch, offline: the texts are written from the stored text, with no network.
        h.builder.hold(texts: nil)
        h.connectivity.isOnline = false
        let next = await h.relaunched()
        let model = next.snapshotModel(cik: cik)
        model.appear()
        await next.finish(cik)
        #expect(h.builder.businessCalls == 1, "the document is not read again")
        #expect(h.builder.textsCalls == 2)
        #expect(await h.store.load(cik: cik)?.texts == Samples.written)
        #expect(model.display?.overview.kind == .text)
        texts.open()
    }

    @Test("Completing a copy with no business text stores the text read before writing the texts")
    func completionStoresBusinessTextFirst() async throws {
        let saved = Samples.snapshot(businessText: nil, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved])
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        h.coordinator.open(cik: cik)
        await texts.arrived()

        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.businessText == Samples.business)
        #expect(stored.texts == .pending)
        #expect(stored.savedAt == saved.savedAt, "the copy's date is kept until its texts change")

        texts.open()
        await h.finish(cik)
        #expect(await h.store.load(cik: cik)?.texts == Samples.written)
        #expect(await h.store.saves.count == 2)
    }

    // MARK: Errors

    nonisolated static let thrown: [(any Error, BuildError)] = [
        (BuildError.numbersNotReady, .numbersNotReady),
        (BuildError.foreignFiler("20-F"), .foreignFiler("20-F")),
        (SECError.blocked, .network(.blocked)),
        (SECError.http(503), .network(.http(503))),
        (URLError(.badServerResponse), .network(.badData)),
        (CocoaError(.fileReadCorruptFile), .network(.badData)),
    ]

    @Test("A failed build publishes a BuildError; an unexpected error is network(badData)",
          arguments: 0..<thrown.count)
    func failedBuild(index: Int) async throws {
        let (error, expected) = Self.thrown[index]
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(error)])
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        let build = try #require(h.coordinator.build(for: cik))
        #expect(build.error == expected)
        #expect(build.snapshot == nil)
        #expect(!build.isRunning)
        #expect(await h.store.saves.isEmpty)
        #expect(!h.library.contains(cik: cik))
    }

    @Test("An unsaved company offline fails at once with network(offline), with no request")
    func unsavedOffline() async throws {
        let h = await CoordinatorHarness.make(online: false)
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        #expect(h.coordinator.build(for: cik)?.error == .network(.offline))
        #expect(h.builder.calls.isEmpty)
    }

    @Test("A retry after an error builds again")
    func retryAfterError() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(BuildError.numbersNotReady), nil])
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        #expect(h.coordinator.build(for: cik)?.error == .numbersNotReady)
        h.coordinator.open(listing: northvale)
        #expect(h.coordinator.build(for: cik)?.error == nil, "a new build clears the error at once")
        await h.finish(cik)
        #expect(h.coordinator.build(for: cik)?.snapshot?.texts == Samples.written)
        #expect(h.builder.numbersCalls == 2)
    }

    // MARK: - Delete

    @Test("A delete during the texts leaves no file and no later save")
    func deleteDuringTexts() async throws {
        let h = await CoordinatorHarness.make()
        // A writer that finished anyway: the coordinator must still not save its texts.
        h.builder.script(textsOnCancel: Samples.written)
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        h.coordinator.open(listing: northvale)
        await texts.arrived()
        #expect(h.library.contains(cik: cik))

        let task = try #require(h.coordinator.task(for: cik))
        await h.coordinator.delete(cik: cik)
        _ = await task.value

        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(await h.store.saves.count == 2, "the numbers and the business text; no save after the delete")
        #expect(await h.store.deletes == [cik])
        #expect(!h.library.contains(cik: cik))
        #expect(h.coordinator.task(for: cik) == nil)
        let build = try #require(h.coordinator.build(for: cik))
        #expect(!build.isRunning)
        #expect(build.snapshot?.texts == .pending, "the screen keeps the numbers, with nil texts")
    }

    @Test("A delete while the texts are being written to the file still leaves no file")
    func deleteDuringSecondSave() async throws {
        let h = await CoordinatorHarness.make()
        let saving = CoordinatorGate(releasesOnCancel: false)
        // The numbers, the business text, then the texts.
        await h.store.hold(save: 3, at: saving)
        h.coordinator.open(listing: northvale)
        await saving.arrived()

        let task = try #require(h.coordinator.task(for: cik))
        let deleting = Task { await h.coordinator.delete(cik: cik) }
        while h.coordinator.task(for: cik) != nil { await Task.yield() }
        saving.open()
        await deleting.value
        _ = await task.value

        #expect(await h.store.saves.count == 3, "the save in flight finished first")
        #expect(await h.store.bytes(cik: cik) == nil, "then the delete removed the file")
        #expect(!h.library.contains(cik: cik))
    }

    @Test("A delete during the numbers saves nothing, even when the numbers come back anyway")
    func deleteDuringNumbers() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.scriptNumbersIgnoreCancellation()
        let numbers = CoordinatorGate()
        h.builder.hold(numbers: numbers)
        h.coordinator.open(listing: northvale)
        await numbers.arrived()

        let task = try #require(h.coordinator.task(for: cik))
        await h.coordinator.delete(cik: cik)
        _ = await task.value

        #expect(await h.store.saves.isEmpty, "the cancellation check before the first save")
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(!h.library.contains(cik: cik))
        #expect(h.builder.businessCalls == 0)
        let build = try #require(h.coordinator.build(for: cik))
        #expect(build.snapshot == nil)
        #expect(build.error == nil, "a cancelled build shows no edge state")
        #expect(!build.isRunning)
    }

    @Test("No build starts while the company is being deleted, so nothing is saved after the delete")
    func noBuildDuringDelete() async throws {
        let h = await CoordinatorHarness.make()
        let saving = CoordinatorGate(releasesOnCancel: false)
        // The numbers, the business text, then the texts.
        await h.store.hold(save: 3, at: saving)
        h.coordinator.open(listing: northvale)
        await saving.arrived()
        let task = try #require(h.coordinator.task(for: cik))

        // The delete cancels the build, then waits for its save in flight to end.
        let deleting = Task { await h.coordinator.delete(cik: cik) }
        while h.coordinator.task(for: cik) != nil { await Task.yield() }

        // Meanwhile the screen comes back, Search opens the company again, and a pull to refresh arrives.
        h.coordinator.open(listing: northvale)
        h.coordinator.open(cik: cik)
        #expect(h.coordinator.task(for: cik) == nil, "no build starts during the delete")
        #expect(await h.coordinator.refresh(cik: cik) == .failed)

        saving.open()
        await deleting.value
        _ = await task.value

        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(await h.store.saves.count == 3, "the numbers, the business text, then the texts in flight; nothing after")
        #expect(h.builder.numbersCalls == 1)
        #expect(!h.library.contains(cik: cik))

        // Once the file is gone, opening the company builds it anew.
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        #expect(h.builder.numbersCalls == 2)
        #expect(h.library.contains(cik: cik))
    }

    @Test("A delete during the document step never starts the writer, even when the document comes back anyway")
    func deleteDuringDocument() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.scriptBusinessIgnoreCancellation()
        let business = CoordinatorGate()
        h.builder.hold(business: business)
        h.coordinator.open(listing: northvale)
        await business.arrived()

        await h.coordinator.delete(cik: cik)

        #expect(h.builder.businessCalls == 1)
        #expect(h.builder.textsCalls == 0, "the cancellation check before the texts")
        #expect(await h.store.saves.count == 1, "the numbers only")
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(!h.library.contains(cik: cik))
        #expect(h.coordinator.build(for: cik)?.error == nil)
    }

    @Test("A delete right after a saved copy is opened reads no document and writes no text")
    func deleteRightAfterOpen() async throws {
        let saved = Samples.snapshot(businessText: nil, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.coordinator.open(cik: cik)
        await h.coordinator.delete(cik: cik)

        #expect(h.builder.calls.isEmpty, "the cancellation check before completing the copy")
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(!h.library.contains(cik: cik))
    }

    @Test("A company deleted and saved again in the same launch gets its texts rewritten once Apple Intelligence is on")
    func deleteForgetsTextTries() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.failed)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.failed, nil])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1, "the failed texts are tried once in this launch")

        await h.coordinator.delete(cik: cik)
        h.writer.availability = .unavailable(.appleIntelligenceNotEnabled)
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        #expect(await h.store.load(cik: cik)?.texts == Samples.withoutAppleIntelligence)

        h.writer.availability = .available
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 3)
        #expect(await h.store.load(cik: cik)?.texts == Samples.written,
                "the new copy's opening lines are not held back by the deleted copy's failure")
    }

    @Test("A delete with no build removes the file and the summary")
    func deleteSaved() async throws {
        let h = await CoordinatorHarness.make(saved: [Samples.snapshot(businessText: Samples.business,
                                                                       texts: Samples.written)])
        #expect(h.library.contains(cik: cik))
        await h.coordinator.delete(cik: cik)
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(!h.library.contains(cik: cik))
        #expect(h.builder.calls.isEmpty)
    }

    @Test("A company opened by CIK after its delete is built anew from what was on screen, not shown from memory")
    func openByCIKAfterDelete() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        await h.coordinator.delete(cik: cik)
        #expect(h.coordinator.build(for: cik)?.snapshot == saved, "the open screen keeps its copy")

        h.coordinator.open(cik: cik)
        #expect(h.coordinator.build(for: cik)?.snapshot == nil)
        #expect(h.coordinator.build(for: cik)?.stage == .findingReport)
        await h.finish(cik)
        #expect(h.builder.calls == [.numbers(cik), .businessText(cik), .texts(.available)])
        #expect(h.coordinator.build(for: cik)?.error == nil)
        #expect(h.library.contains(cik: cik))
    }

    // MARK: - Completing a saved copy

    @Test("A saved copy is shown and not rebuilt")
    func savedCopyShown() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let before = await h.store.bytes(cik: cik)
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        #expect(h.builder.calls.isEmpty)
        #expect(h.coordinator.build(for: cik)?.snapshot == saved)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == before)
    }

    @Test("A saved copy with nil texts and a business text is completed offline, with no network")
    func completedOffline() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        h.coordinator.open(cik: cik)
        await h.finish(cik)

        #expect(h.builder.calls == [.texts(.available)])
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.texts == Samples.written)
        #expect(stored.metrics == saved.metrics)
        #expect(stored.businessText == Samples.business)
        #expect(stored.savedAt == savedAt)
        #expect(h.library.company(cik: cik)?.savedAt == savedAt)
        #expect(h.coordinator.build(for: cik)?.snapshot == stored)
    }

    @Test("A saved copy with no business text stays nil offline")
    func noBusinessTextOffline() async throws {
        let saved = Samples.snapshot(businessText: nil, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        let before = await h.store.bytes(cik: cik)
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)

        #expect(h.builder.calls.isEmpty)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == before)
        #expect(model.snapshot?.texts == .pending)
        #expect(!model.isRunning)
        #expect(model.display?.overview.body == Copy.Sections.notWrittenYet)
        #expect(model.display?.business.body == Copy.Sections.notWrittenYet)
        #expect(model.edgeState == nil)
    }

    @Test("A saved copy with no business text runs the document step online")
    func noBusinessTextOnline() async throws {
        let saved = Samples.snapshot(businessText: nil, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.calls == [.businessText(cik), .texts(.available)])
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.businessText == Samples.business)
        #expect(stored.texts == Samples.written)
        #expect(stored.metrics == saved.metrics)
    }

    @Test("Texts waiting for Apple Intelligence are rewritten once the writer becomes available")
    func waitingRewritten() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved], availability: .unavailable(.modelNotReady))
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 0, "not while the writer is unavailable")
        #expect(await h.store.saves.isEmpty)

        h.writer.availability = .available
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.calls == [.texts(.available)])
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.texts == Samples.written)
        #expect(h.coordinator.build(for: cik)?.snapshot?.texts == Samples.written)
    }

    @Test("Opening lines alone are rewritten once the writer is available; a written text is kept")
    func openingLinesRewritten() async throws {
        let texts = CompanyTexts(overview: .openingLines("Northvale Instruments designs sensors."),
                                 business: Samples.written.business)
        let saved = Samples.snapshot(businessText: Samples.business, texts: texts)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.rewritten])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.texts.overview == Samples.rewritten.overview)
        #expect(stored.texts.business == Samples.written.business)
    }

    @Test("Failed texts are written again once per launch only")
    func failedRetriedOncePerLaunch() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.failed)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.failed])
        let before = await h.store.bytes(cik: cik)

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1)
        #expect(await h.store.bytes(cik: cik) == before, "unchanged texts are not written again")

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        h.snapshotModel(cik: cik).appear()
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1, "not twice in one launch")

        let next = await h.relaunched()
        next.coordinator.open(cik: cik)
        await next.finish(cik)
        #expect(h.builder.textsCalls == 2, "once more in the next launch")
    }

    @Test("Texts that fail in this launch are not written again until the next launch")
    func failedInThisLaunch() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(texts: [Samples.failed, nil])
        h.coordinator.open(listing: northvale)
        await h.finish(cik)
        let saved = try #require(await h.store.load(cik: cik))
        #expect(saved.texts == Samples.failed, "a thrown error is stored as failed")
        #expect(h.builder.textsCalls == 1)

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        h.snapshotModel(cik: cik).appear()
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1, "not again in the launch where they failed")
        #expect(await h.store.saves.count == 3)

        let next = await h.relaunched()
        next.coordinator.open(cik: cik)
        await next.finish(cik)
        #expect(h.builder.textsCalls == 2, "once in the next launch")
        #expect(await h.store.load(cik: cik)?.texts == Samples.written)
    }

    @Test("Interrupted texts that fail when completed wait for the next launch")
    func interruptedThenFailed() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        h.builder.script(texts: [Samples.failed, nil])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(await h.store.load(cik: cik)?.texts == Samples.failed)

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1)
    }

    @Test("Opening lines whose rewrite fails are kept, and tried again in the next launch only")
    func openingLinesKeptOnFailure() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.failed, nil])

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.texts == CompanyTexts(overview: Samples.withoutAppleIntelligence.overview, business: .failed),
                "the report's own opening lines stay; the waiting text becomes failed")
        #expect(h.coordinator.build(for: cik)?.snapshot?.texts == stored.texts)
        #expect(stored.savedAt == savedAt)

        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1, "neither text is tried again in this launch")

        let next = await h.relaunched()
        next.coordinator.open(cik: cik)
        await next.finish(cik)
        #expect(h.builder.textsCalls == 2)
        #expect(await h.store.load(cik: cik)?.texts == Samples.written)
    }

    @Test("A failed text written again successfully is saved; the other text is kept")
    func failedRetriedAndSaved() async throws {
        let texts = CompanyTexts(overview: Samples.written.overview, business: .failed)
        let saved = Samples.snapshot(businessText: Samples.business, texts: texts)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.rewritten])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.texts == CompanyTexts(overview: Samples.written.overview,
                                             business: Samples.rewritten.business))
        #expect(stored.savedAt == savedAt)
        #expect(h.builder.textsSections == [[.business]], "Apple's model writes the failed text only")
    }

    @Test("Completing a copy asks Apple's model for the texts it replaces only; a new company asks for both")
    func completionWritesOnlyMissingTexts() async throws {
        let texts = CompanyTexts(overview: .openingLines("Northvale Instruments designs sensors."),
                                 business: Samples.written.business)
        let saved = Samples.snapshot(businessText: Samples.business, texts: texts)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.rewritten])
        h.coordinator.open(cik: cik)
        await h.finish(cik)
        #expect(h.builder.textsSections == [[.overview]])
        #expect(await h.store.load(cik: cik)?.texts == CompanyTexts(overview: Samples.rewritten.overview,
                                                                    business: Samples.written.business))

        h.builder.script(texts: [nil])
        h.coordinator.open(listing: Samples.quillon)
        await h.finish(Samples.quillon.cik)
        #expect(h.builder.textsSections.last == [.overview, .business])
    }

    // MARK: - Refresh

    @Test("A complete refresh replaces the file")
    func refreshComplete() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        h.builder.script(texts: [Samples.rewritten])
        h.coordinator.open(cik: cik)
        await h.finish(cik)

        #expect(await h.coordinator.refresh(cik: cik) == .updated)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.metrics == Samples.refreshedMetrics())
        #expect(stored.texts == Samples.rewritten)
        #expect(stored.businessText == Samples.business)
        #expect(stored.savedAt == savedAt)
        #expect(h.coordinator.build(for: cik)?.snapshot == stored)
        #expect(h.library.company(cik: cik)?.savedAt == savedAt)
        #expect(h.builder.calls == [.numbers(cik), .businessText(cik), .texts(.available)])
    }

    @Test("A refresh takes the ticker and exchange of the new submissions, so a change of either shows")
    func refreshTakesNewListing() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.scriptListingRule()
        let moved = CompanyListing(cik: cik, name: northvale.name, tickers: ["NVLX"], exchange: "NYSE")
        h.builder.script(numbers: [.success(Samples.snapshot(moved, metrics: Samples.refreshedMetrics()))])
        h.coordinator.open(cik: cik)
        await h.finish(cik)

        #expect(await h.coordinator.refresh(cik: cik) == .updated)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.tickers == ["NVLX"])
        #expect(stored.exchange == "NYSE")
        #expect(h.library.company(cik: cik)?.tickers == ["NVLX"])
        #expect(h.coordinator.build(for: cik)?.snapshot?.exchange == "NYSE")
        #expect(h.builder.numbersListings.last?.name == northvale.name)
    }

    @Test("A refresh keeps the saved ticker and exchange when the new submissions give none")
    func refreshKeepsListingWhenNone() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.scriptListingRule()
        let bare = CompanyListing(cik: cik, name: northvale.name, tickers: [], exchange: nil)
        h.builder.script(numbers: [.success(Samples.snapshot(bare, metrics: Samples.refreshedMetrics()))])

        #expect(await h.coordinator.refresh(cik: cik) == .updated)
        let stored = try #require(await h.store.load(cik: cik))
        #expect(stored.tickers == saved.tickers)
        #expect(stored.exchange == saved.exchange)
        #expect(stored.metrics == Samples.refreshedMetrics())
    }

    @Test("A refresh whose document fails leaves the file byte-identical (CompanyStore on disk)")
    func refreshDocumentFailsOnDisk() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
            try await store.save(saved)
            let before = try Data(contentsOf: store.fileURL(cik: cik))

            let builder = CoordinatorFakeBuilder()
            builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
            builder.script(business: [.failure(BuildError.network(.http(500)))])
            let library = Library(store: store)
            await library.load()
            let coordinator = BuildCoordinator(builder: builder, store: store, writer: CoordinatorFakeWriter(),
                                               library: library, connectivity: FixedConnectivity(),
                                               now: { Samples.now })
            coordinator.open(cik: cik)
            _ = await coordinator.task(for: cik)?.value

            #expect(await coordinator.refresh(cik: cik) == .failed)
            #expect(try Data(contentsOf: store.fileURL(cik: cik)) == before)
            #expect(builder.calls == [.numbers(cik), .businessText(cik)])
            #expect(coordinator.build(for: cik)?.snapshot == saved, "the saved copy stays on screen")
            #expect(library.company(cik: cik)?.savedAt == saved.savedAt)
        }
    }

    nonisolated static let incompleteTexts: [CompanyTexts] = [
        CompanyTexts(overview: Samples.written.overview, business: .failed),
        CompanyTexts(overview: .failed, business: Samples.written.business),
        CompanyTexts(overview: nil, business: Samples.written.business),
        CompanyTexts(overview: Samples.written.overview, business: nil),
        .pending,
    ]

    @Test("A refresh with a failed or missing text is not saved", arguments: incompleteTexts)
    func refreshIncomplete(texts: CompanyTexts) async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        h.builder.script(texts: [texts])
        let before = await h.store.bytes(cik: cik)

        #expect(await h.coordinator.refresh(cik: cik) == .failed)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == before)
        #expect(h.library.company(cik: cik)?.savedAt == saved.savedAt)
    }

    @Test("A refresh whose numbers fail is not saved; offline midway it says offline")
    func refreshNumbersFail() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(numbers: [.failure(BuildError.numbersNotReady), .failure(BuildError.network(.offline))])
        let before = await h.store.bytes(cik: cik)
        h.coordinator.open(cik: cik)
        await h.finish(cik)

        #expect(await h.coordinator.refresh(cik: cik) == .failed)
        #expect(await h.coordinator.refresh(cik: cik) == .offline)
        #expect(await h.store.bytes(cik: cik) == before)
        #expect(h.coordinator.build(for: cik)?.error == nil, "the saved copy stays, with no edge state")
        #expect(h.coordinator.build(for: cik)?.snapshot == saved)
    }

    @Test("A delete during a refresh saves nothing, even when its texts come back complete")
    func deleteDuringRefresh() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        // A writer that finished anyway: complete texts, which the coordinator must still not save.
        h.builder.script(textsOnCancel: Samples.rewritten)
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)

        let refreshing = Task { await h.coordinator.refresh(cik: cik) }
        await texts.arrived()
        await h.coordinator.delete(cik: cik)

        #expect(await refreshing.value == .failed)
        #expect(await h.store.saves.isEmpty, "the cancellation check before the refresh's save")
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(await h.store.deletes == [cik])
        #expect(!h.library.contains(cik: cik))
        #expect(h.coordinator.task(for: cik) == nil)
    }

    @Test("A delete during a refresh's document step never starts the writer")
    func deleteDuringRefreshDocument() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        h.builder.scriptBusinessIgnoreCancellation()
        let business = CoordinatorGate()
        h.builder.hold(business: business)

        let refreshing = Task { await h.coordinator.refresh(cik: cik) }
        await business.arrived()
        await h.coordinator.delete(cik: cik)

        #expect(await refreshing.value == .failed)
        #expect(h.builder.textsCalls == 0, "the cancellation check before the refresh's texts")
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == nil)
    }

    @Test("An offline refresh ends at once, leaves the file unchanged and returns offline")
    func refreshOffline() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        let before = await h.store.bytes(cik: cik)
        #expect(await h.coordinator.refresh(cik: cik) == .offline)
        #expect(h.builder.calls.isEmpty)
        #expect(h.coordinator.task(for: cik) == nil)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == before)
    }

    // MARK: - Writer

    @Test("The writer's availability is passed through as it is now")
    func availabilityPassThrough() async {
        let h = await CoordinatorHarness.make(availability: .unavailable(.deviceNotEligible))
        #expect(h.coordinator.writerAvailability == .unavailable(.deviceNotEligible))
        h.writer.availability = .available
        #expect(h.coordinator.writerAvailability == .available)
    }
}
