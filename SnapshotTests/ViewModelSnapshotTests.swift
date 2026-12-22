//
//  ViewModelSnapshotTests.swift
//  SnapshotTests
//
//  SnapshotModel (spec, UI and UX > Snapshot and Edge states, D6, and Tests > The view models): the loading stages in
//  order, offline and not saved, each BuildError's edge state, the badge after a delete, pull to refresh's messages, the
//  number detail and All numbers, and the text cards following the writer's availability. Made-up companies.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("View models: Snapshot", .timeLimit(.minutes(1)))
@MainActor
struct ViewModelSnapshotTests {

    typealias Samples = CoordinatorSamples

    let northvale = CoordinatorSamples.northvale
    var cik: Int { northvale.cik }

    // MARK: - Loading

    @Test("The loading stages in order; the numbers show as soon as they are ready")
    func stagesInOrder() async throws {
        let h = await CoordinatorHarness.make()
        let numbers = CoordinatorGate()
        let found = CoordinatorGate()
        let business = CoordinatorGate()
        let texts = CoordinatorGate()
        h.builder.hold(numbers: numbers)
        h.builder.hold(reportFound: found)
        h.builder.hold(business: business)
        h.builder.hold(texts: texts)
        let model = h.snapshotModel(northvale)
        #expect(model.build == nil)
        #expect(model.stageText == nil)
        #expect(model.display == nil)
        #expect(model.edgeState == nil)

        var stages: [String?] = []
        model.appear()
        stages.append(model.stageText)
        await numbers.arrived()
        stages.append(model.stageText)
        #expect(model.display == nil, "no numbers yet")

        numbers.open()
        await found.arrived()
        stages.append(model.stageText)
        #expect(model.display == nil, "the report is found, the numbers are being read")

        found.open()
        await business.arrived()
        stages.append(model.stageText)
        let reading = try #require(model.display)
        #expect(reading.keyCards.count == 6)
        #expect(reading.overview.kind == .writing)
        #expect(reading.business.kind == .writing)
        #expect(reading.overview.body == Copy.Sections.writing)
        #expect(reading.header.offlineBadge == Copy.SnapshotScreen.offlineBadge, "saved with its numbers")
        #expect(model.isSaved)

        business.open()
        await texts.arrived()
        stages.append(model.stageText)
        #expect(model.display?.business.kind == .writing)

        texts.open()
        await h.finish(cik)
        stages.append(model.stageText)

        #expect(stages == [
            Copy.SnapshotScreen.stage(.findingReport),
            Copy.SnapshotScreen.stage(.findingReport),
            Copy.SnapshotScreen.stage(.readingNumbers),
            Copy.SnapshotScreen.stage(.readingDescription),
            Copy.SnapshotScreen.stage(.writingSummary),
            nil,
        ])
        let done = try #require(model.display)
        #expect(done.overview.kind == .text)
        #expect(done.overview.body == "Northvale Instruments designs sensors and test equipment.")
        #expect(done.overview.note == Copy.Sections.aiNote)
        #expect(done.business.kind == .text)
        #expect(!model.isRunning)
        #expect(model.companyName == "Northvale Instruments")
    }

    @Test("A saved company opens with its saved copy and no stage line")
    func savedOpens() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let model = h.snapshotModel(cik: cik)
        model.appear()
        #expect(model.isRunning)
        #expect(model.stageText == nil, "no 'Finding the annual report' line while the file loads")
        #expect(model.edgeState == nil)
        await h.finish(cik)
        #expect(model.snapshot == saved)
        #expect(model.stageText == nil)
        #expect(model.edgeState == nil)
        #expect(model.display == SnapshotPresenter.display(for: saved, isSaved: true, availability: .available,
                                                           isRunning: false, isOnline: true))
        #expect(h.builder.calls.isEmpty)
    }

    // MARK: - Edge states

    @Test("Offline and not saved shows the canvas's offline text, with no request")
    func offlineNotSaved() async throws {
        let h = await CoordinatorHarness.make(online: false)
        let model = h.snapshotModel(northvale)
        let offline = Copy.Edge.offline(companyName: "Northvale Instruments")
        #expect(model.edgeState == offline, "before the build starts")
        model.appear()
        #expect(model.edgeState == offline)
        #expect(model.stageText == nil)
        await h.finish(cik)
        #expect(model.edgeState == offline)
        #expect(model.display == nil)
        #expect(model.stageText == nil)
        #expect(h.builder.calls.isEmpty)
        #expect(offline.message.hasPrefix("Northvale Instruments isn't on this iPhone yet."))
    }

    @Test("The offline edge state's saved count follows the saved companies")
    func savedCountOffline() async throws {
        let h = await CoordinatorHarness.make(saved: [Samples.snapshot(Samples.quillon),
                                                      Samples.snapshot(Samples.larkspur)], online: false)
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.edgeState == Copy.Edge.offline(companyName: "Northvale Instruments"))
        #expect(model.savedCount == 2)
        #expect(Copy.Offline.savedCompaniesStillWork(count: model.savedCount)
                == "Your 2 saved companies still work offline.")
        await h.coordinator.delete(cik: Samples.quillon.cik)
        #expect(model.savedCount == 1)
    }

    @Test("Offline and saved shows the saved copy")
    func offlineSaved() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.edgeState == nil)
        #expect(model.display?.header.offlineBadge == Copy.SnapshotScreen.offlineBadge)
    }

    @Test("Each BuildError shows its edge state", arguments: PresentationSamples.buildErrors)
    func buildErrorEdgeState(error: BuildError) async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(error)])
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.edgeState == Copy.Edge.state(for: error, companyName: "Northvale Instruments"))
        #expect(model.display == nil)
        #expect(model.stageText == nil)
        #expect(await h.store.saves.isEmpty)
    }

    @Test("Retry from an edge state builds again")
    func retry() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(BuildError.network(.blocked)), nil])
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.edgeState?.action == .retry)

        model.retry()
        #expect(model.edgeState == nil)
        #expect(model.stageText == Copy.SnapshotScreen.stage(.findingReport))
        await h.finish(cik)
        #expect(model.display != nil)
        #expect(model.edgeState == nil)
        #expect(h.builder.numbersCalls == 2)
    }

    @Test("A company with nothing known uses a generic name in its edge state")
    func unknownName() async throws {
        let h = await CoordinatorHarness.make(online: false)
        let model = h.snapshotModel(cik: 9_900_999)
        #expect(model.companyName == Copy.Company.unknownName)
        #expect(model.edgeState == Copy.Edge.offline(companyName: Copy.Company.unknownName))
    }

    @Test("The view models' own string has no advice words and no FY label")
    func ownCopy() {
        for text in [Copy.Company.unknownName, Copy.Edge.offline(companyName: Copy.Company.unknownName).message] {
            #expect(!text.isEmpty)
            #expect(PresentationCopyTests.adviceWords(in: text).isEmpty, "\(text)")
            #expect(!PresentationCopyTests.usesFY(text), "\(text)")
        }
    }

    // MARK: - Badge and delete

    @Test("The badge drops after a delete, and coming back to the screen does not save it again")
    func badgeAfterDelete() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.isSaved)
        #expect(model.display?.header.offlineBadge == Copy.SnapshotScreen.offlineBadge)

        await h.coordinator.delete(cik: cik)
        #expect(!model.isSaved)
        #expect(model.display != nil, "the open snapshot stays on screen")
        #expect(model.display?.header.offlineBadge == nil)

        model.appear()
        #expect(h.coordinator.task(for: cik) == nil)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == nil)
    }

    @Test("After a delete, opening the company again builds it anew: offline it shows the offline text, not the copy")
    func openAfterDelete() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let first = h.snapshotModel(northvale)
        first.appear()
        await h.finish(cik)
        await h.coordinator.delete(cik: cik)
        #expect(first.display != nil, "the open screen keeps the deleted copy, without the badge")
        #expect(first.display?.header.offlineBadge == nil)

        // Search opens it again while offline: it is not saved, so the offline text shows.
        h.connectivity.isOnline = false
        let again = h.snapshotModel(northvale)
        again.appear()
        #expect(again.snapshot == nil, "the deleted copy is not shown again")
        await h.finish(cik)
        #expect(again.snapshot == nil)
        #expect(again.display == nil)
        #expect(again.edgeState == Copy.Edge.offline(companyName: "Northvale Instruments"))
        #expect(h.builder.calls.isEmpty)
        #expect(await h.store.bytes(cik: cik) == nil)

        // Online again, the screen builds it anew when it appears.
        h.connectivity.isOnline = true
        again.appear()
        #expect(again.snapshot == nil)
        #expect(again.edgeState == nil)
        #expect(again.stageText == Copy.SnapshotScreen.stage(.findingReport))
        await h.finish(cik)
        #expect(h.builder.numbersCalls == 1)
        #expect(h.library.contains(cik: cik))
        #expect(again.display?.header.offlineBadge == Copy.SnapshotScreen.offlineBadge)
    }

    @Test("Only an offline failure is built again when the screen appears; other edge states stay",
          arguments: PresentationSamples.buildErrors)
    func reappearAfterError(error: BuildError) async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(error), nil])
        let model = h.snapshotModel(northvale)
        model.appear()
        await h.finish(cik)
        #expect(model.edgeState == Copy.Edge.state(for: error, companyName: "Northvale Instruments"))

        model.appear()
        await h.finish(cik)
        if error == .network(.offline) {
            #expect(h.builder.numbersCalls == 2)
            #expect(model.edgeState == nil)
            #expect(model.display != nil)
        } else {
            #expect(h.builder.numbersCalls == 1, "Retry, not a new appearance, builds again")
            #expect(model.edgeState == Copy.Edge.state(for: error, companyName: "Northvale Instruments"))
        }
    }

    @Test("Coming back to the screen from a number detail or another tab starts nothing for a saved company")
    func screenReappearsStartsNothing() async throws {
        let saved = Samples.snapshot(businessText: nil, texts: .pending)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(business: [.failure(BuildError.network(.blocked))])
        let model = h.snapshotModel(cik: cik)
        model.screenAppeared()
        await h.finish(cik)
        #expect(h.builder.businessCalls == 1, "the first appearance completes the copy")
        #expect(model.display?.overview.body == Copy.Sections.notWrittenYet)

        // A number detail is pushed and popped: the screen appears again.
        model.screenAppeared()
        #expect(h.coordinator.task(for: cik) == nil, "no run: the file is not read again, no card shows Writing…")
        #expect(!model.isRunning)
        #expect(h.builder.businessCalls == 1, "the document is not fetched on every return")

        // The app comes back to the front: the completion runs again.
        model.appear()
        await h.finish(cik)
        #expect(h.builder.businessCalls == 2)
    }

    @Test("A company that could not be opened offline is built when its screen appears again online")
    func screenReappearsOnline() async throws {
        let h = await CoordinatorHarness.make(online: false)
        let model = h.snapshotModel(northvale)
        model.screenAppeared()
        await h.finish(cik)
        #expect(model.edgeState == Copy.Edge.offline(companyName: "Northvale Instruments"))

        h.connectivity.isOnline = true
        model.screenAppeared()
        await h.finish(cik)
        #expect(h.builder.numbersCalls == 1)
        #expect(model.display != nil)
    }

    @Test("Coming back to a saved company completes it once Apple Intelligence is on")
    func reappearCompletes() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved], availability: .unavailable(.appleIntelligenceNotEnabled))
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)
        let waiting = try #require(model.display)
        #expect(waiting.overview.body == "Northvale Instruments designs sensors for factories and power grids.")
        #expect(waiting.business.body == Copy.Sections.availabilityNote(.appleIntelligenceNotEnabled))
        #expect(h.builder.textsCalls == 0)

        h.writer.availability = .available
        model.appear()
        await h.finish(cik)
        #expect(h.builder.calls == [.texts(.available)])
        #expect(model.snapshot?.texts == Samples.written)
        #expect(model.display?.business.kind == .text)
    }

    @Test("Apple Intelligence becoming available while the screen shows writes the waiting texts")
    func availableWhileOnScreen() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved], availability: .unavailable(.modelNotReady))
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)
        #expect(model.waitsForAppleIntelligence)
        model.checkAppleIntelligence()
        #expect(h.coordinator.task(for: cik) == nil, "nothing to write while the model is not ready")

        // The model finishes getting ready while the user reads: nothing runs yet, so no "Writing…" mark.
        h.writer.availability = .available
        #expect(model.display?.business.kind == .message)
        #expect(model.display?.business.body == Copy.Sections.notWrittenYet)
        #expect(model.display?.business.isWriting == false)

        // The screen's check starts the completion: "Writing…" while it runs, then the texts.
        model.checkAppleIntelligence()
        #expect(model.isRunning)
        #expect(model.display?.business.kind == .writing)
        await h.finish(cik)
        #expect(h.builder.calls == [.texts(.available)])
        #expect(model.snapshot?.texts == Samples.written)
        #expect(!model.waitsForAppleIntelligence)

        // Written: the check starts nothing more.
        model.checkAppleIntelligence()
        #expect(h.coordinator.task(for: cik) == nil)
        #expect(h.builder.textsCalls == 1)
    }

    @Test("A waiting text on a company deleted during its completion does not show Writing… for good")
    func waitingAfterDelete() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved])
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await texts.arrived()
        #expect(model.display?.business.kind == .writing)

        await h.coordinator.delete(cik: cik)
        #expect(!model.isRunning)
        #expect(model.snapshot?.texts.business == .waitingForAppleIntelligence)
        #expect(model.display?.business.kind == .message)
        #expect(model.display?.business.isWriting == false)
        model.checkAppleIntelligence()
        #expect(h.coordinator.task(for: cik) == nil, "a company no longer saved is not completed")
    }

    @Test("Opening lines kept after a failed rewrite are not retried by the screen's check in the same launch")
    func checkAfterFailedRewrite() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.withoutAppleIntelligence)
        let h = await CoordinatorHarness.make(saved: [saved])
        h.builder.script(texts: [Samples.failed])
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)
        #expect(h.builder.textsCalls == 1)
        #expect(model.waitsForAppleIntelligence, "the opening lines stay")

        model.checkAppleIntelligence()
        #expect(h.coordinator.task(for: cik) == nil, "once per launch after a failure")
        #expect(h.builder.textsCalls == 1)
    }

    // MARK: - Refresh

    @Test("Pull to refresh says offline, couldn't update, or nothing when updated")
    func refreshMessages() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved], online: false)
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)
        #expect(model.canRefresh)

        #expect(await model.refresh() == Copy.SnapshotScreen.refreshOffline)

        h.connectivity.isOnline = true
        h.builder.script(business: [.failure(BuildError.network(.http(502))), .success(Samples.business)])
        #expect(await model.refresh() == Copy.SnapshotScreen.refreshFailed)
        #expect(model.snapshot == saved)

        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        #expect(await model.refresh() == nil)
        #expect(model.snapshot?.metrics == Samples.refreshedMetrics())
    }

    @Test("A company deleted while its screen stays open offers no pull to refresh, and is never saved again by one",
          arguments: [true, false])
    func noRefreshAfterDelete(online: Bool) async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)
        #expect(model.canRefresh)

        // Saved, in the other tab: the company is swiped away while this screen stays open.
        await h.coordinator.delete(cik: cik)
        #expect(model.display != nil, "the deleted copy stays on screen")
        #expect(!model.canRefresh)

        // A complete refresh would save it again; offline, the message would claim a saved copy.
        h.connectivity.isOnline = online
        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        #expect(await model.refresh() == nil, "no message about a saved copy that no longer exists")
        #expect(h.builder.calls.isEmpty)
        #expect(await h.store.saves.isEmpty)
        #expect(await h.store.bytes(cik: cik) == nil)
        #expect(!h.library.contains(cik: cik))
    }

    @Test("A refresh keeps the saved copy on screen, with no stage line, until the new one is saved")
    func refreshKeepsSavedCopy() async throws {
        let saved = Samples.snapshot(businessText: Samples.business, texts: Samples.written)
        let h = await CoordinatorHarness.make(saved: [saved])
        let model = h.snapshotModel(cik: cik)
        model.appear()
        await h.finish(cik)

        h.builder.script(numbers: [.success(Samples.snapshot(metrics: Samples.refreshedMetrics()))])
        h.builder.script(texts: [Samples.rewritten])
        let texts = CoordinatorGate()
        h.builder.hold(texts: texts)
        let refreshing = Task { await model.refresh() }
        await texts.arrived()
        #expect(model.isRunning)
        #expect(model.snapshot == saved, "the new numbers are not shown before the refresh is complete")
        #expect(model.stageText == nil)
        #expect(model.edgeState == nil)
        #expect(model.display?.overview.kind == .text)

        texts.open()
        #expect(await refreshing.value == nil)
        #expect(model.snapshot?.metrics == Samples.refreshedMetrics())
        #expect(model.snapshot?.texts == Samples.rewritten)
        #expect(!model.isRunning)
    }

    // MARK: - Numbers

    @Test("All numbers and the number detail come from the snapshot on screen")
    func numbers() async throws {
        let h = await CoordinatorHarness.make()
        let model = h.snapshotModel(northvale)
        #expect(model.allNumbers.isEmpty)
        #expect(model.detail(for: .revenue) == nil)
        #expect(!model.canRefresh)
        model.appear()
        await h.finish(cik)

        let snapshot = try #require(model.snapshot)
        #expect(model.allNumbers == SnapshotPresenter.allNumbers(for: snapshot))
        #expect(model.allNumbers.map(\.group) == [.income, .cashFlow, .balanceSheet, .ratios])
        for key in MetricKey.allCases {
            #expect(model.detail(for: key) == SnapshotPresenter.detail(key, in: snapshot))
        }
        #expect(model.detail(for: .revenue)?.subtitle == "Northvale Instruments · fiscal year 2025")
    }

    // MARK: - VoiceOver

    typealias Phase = SnapshotModel.ScreenPhase
    typealias Cue = SnapshotModel.ScreenCue

    @Test("VoiceOver: a failure, the snapshot arriving and each new stage are spoken; nothing else is")
    func screenCues() throws {
        let blocked = Copy.Edge.state(for: .network(.blocked), companyName: "Northvale Instruments")
        let finding = try #require(Copy.SnapshotScreen.stage(.findingReport))
        let reading = try #require(Copy.SnapshotScreen.stage(.readingNumbers))
        let describing = try #require(Copy.SnapshotScreen.stage(.readingDescription))
        let loading = Phase(edgeState: nil, hasSnapshot: false, stageText: finding)
        let failed = Phase(edgeState: blocked, hasSnapshot: false, stageText: nil)

        #expect(Cue.cue(from: loading, to: failed) ==
                .announcement("The SEC is busy. The SEC is limiting requests right now. Try again in a minute."))
        #expect(Cue.cue(from: failed, to: failed) == nil, "the same edge state is not spoken again")
        #expect(Cue.cue(from: failed, to: loading) == .announcement(finding), "Retry")
        #expect(Cue.cue(from: loading, to: Phase(edgeState: nil, hasSnapshot: false, stageText: reading)) ==
                .announcement(reading))
        #expect(Cue.cue(from: Phase(edgeState: nil, hasSnapshot: false, stageText: reading),
                        to: Phase(edgeState: nil, hasSnapshot: true, stageText: describing)) == .screenChanged,
                "the snapshot replaces the loading screen; its stage line is read from the top")
        #expect(Cue.cue(from: Phase(edgeState: nil, hasSnapshot: true, stageText: describing),
                        to: Phase(edgeState: nil, hasSnapshot: true, stageText: nil)) == nil, "done: the cards show")
        #expect(Cue.cue(from: Phase(edgeState: nil, hasSnapshot: true, stageText: nil),
                        to: Phase(edgeState: nil, hasSnapshot: true, stageText: describing)) ==
                .announcement(describing), "a completion or a refresh starts")
        #expect(Cue.cue(from: loading, to: loading) == nil)
    }

    @Test("VoiceOver: a build that fails while VoiceOver waits on the stage line is spoken with its edge state")
    func failureSpoken() async throws {
        let h = await CoordinatorHarness.make()
        h.builder.script(numbers: [.failure(BuildError.network(.http(500)))])
        let model = h.snapshotModel(northvale)
        model.appear()
        let waiting = model.screenPhase
        await h.finish(cik)
        let edge = try #require(model.edgeState)
        #expect(Cue.cue(from: waiting, to: model.screenPhase) == .announcement("\(edge.title). \(edge.message)"))
    }

    @Test("VoiceOver: the snapshot screen posts the cue of each change of its phase")
    func screenPostsCues() throws {
        let lines = try ViewsContrastTests.codeLines("Snapshot/Views/SnapshotScreen.swift").map(\.text)
        #expect(lines.contains { $0.contains(".onChange(of: model.screenPhase)") })
        #expect(lines.contains { $0.contains("Self.post(SnapshotModel.ScreenCue.cue(from: old, to: new))") })
        #expect(lines.contains { $0.contains("AccessibilityNotification.ScreenChanged(") && $0.contains(".post()") })
        #expect(lines.contains { $0.contains("AccessibilityNotification.Announcement(text).post()") })
    }
}
