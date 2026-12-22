//
//  TextSectionsComposerTests.swift
//  SnapshotTests
//
//  SectionsComposer with a fake writer (spec D5, Tests > SectionsComposer). All text is made up.
//

import Foundation
@testable import Snapshot
import Synchronization
import Testing

/// A writer with a fixed availability and scripted answers per section; it records every text it is given.
nonisolated final class TextFakeSectionWriter: SectionWriter {
    nonisolated enum Step: Sendable {
        case answer(String, wasCut: Bool)
        case failure(any Error)
        /// Waits until the task is cancelled, then throws the error.
        case waitForCancellation(thenThrow: any Error)
    }

    nonisolated struct Call: Equatable, Sendable {
        let section: SectionLength.Section
        let text: String
    }

    private nonisolated struct State {
        var steps: [SectionLength.Section: [Step]]
        var calls: [Call] = []
    }

    let availability: WriterAvailability
    private let state: Mutex<State>

    init(availability: WriterAvailability = .available, overview: [Step] = [], business: [Step] = []) {
        self.availability = availability
        state = Mutex(State(steps: [.overview: overview, .business: business]))
    }

    var calls: [Call] { state.withLock { $0.calls } }

    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection {
        let step = state.withLock { state -> Step in
            state.calls.append(Call(section: section, text: text))
            guard var steps = state.steps[section], !steps.isEmpty else {
                return .failure(SectionWriterError.other("unscripted call"))
            }
            let step = steps.removeFirst()
            state.steps[section] = steps
            return step
        }
        switch step {
        case .answer(let text, let wasCut):
            return RawSection(text: text, wasCut: wasCut)
        case .failure(let error):
            throw error
        case .waitForCancellation(let error):
            for _ in 0..<2_000 where !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            throw error
        }
    }
}

@Suite("SectionsComposer")
struct TextSectionsComposerTests {
    typealias S = TextSamples
    typealias Writer = TextFakeSectionWriter

    static let description = TextOpeningLinesTests.description
    static let business = S.business(["Overview", description, S.paragraph([20, 20, 20], seed: 1)])
    static let overviewAnswer = "Northvale Instruments designs and sells precision sensors for factories and laboratories."
    static let businessAnswer = "Northvale has two segments, Industrial Sensors and Laboratory Systems. It sells through "
        + "a direct sales force and distributors."

    static func answers(overview: String = overviewAnswer, business: String = businessAnswer,
                        wasCut: Bool = false) -> Writer {
        Writer(overview: [.answer(overview, wasCut: wasCut)], business: [.answer(business, wasCut: wasCut)])
    }

    // MARK: Available

    @Test("Available: the overview, then the business, each from the business text")
    func available() async {
        let writer = Self.answers()
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer)
        #expect(texts == CompanyTexts(overview: .written(Self.overviewAnswer, shortened: false),
                                      business: .written(Self.businessAnswer, shortened: false)))
        #expect(writer.calls == [Writer.Call(section: .overview, text: Self.business.text),
                                 Writer.Call(section: .business, text: Self.business.text)])
    }

    @Test("Sections asked for: only those are written, the others stay nil", arguments: SectionLength.Section.allCases)
    func oneSection(section: SectionLength.Section) async {
        let writer = Self.answers()
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer, sections: [section])
        #expect(writer.calls == [Writer.Call(section: section, text: Self.business.text)])
        #expect(texts.overview == (section == .overview ? .written(Self.overviewAnswer, shortened: false) : nil))
        #expect(texts.business == (section == .business ? .written(Self.businessAnswer, shortened: false) : nil))
    }

    @Test("Both sections asked for give what compose(business:writer:) gives, and no section asks nothing")
    func sectionsSameAsWhole() async {
        let whole = await SectionsComposer.compose(business: Self.business, writer: Self.answers())
        let both = await SectionsComposer.compose(business: Self.business, writer: Self.answers(),
                                                  sections: [.business, .overview])
        #expect(both == whole)
        let writer = Self.answers()
        #expect(await SectionsComposer.compose(business: Self.business, writer: writer, sections: []) == .pending)
        #expect(writer.calls.isEmpty)
    }

    @Test("A written answer is stored trimmed")
    func trimmed() async {
        let writer = Self.answers(overview: "\n  " + Self.overviewAnswer + "  \n")
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer)
        #expect(texts.overview == .written(Self.overviewAnswer, shortened: false))
    }

    // MARK: Unavailable

    @Test("Unavailable: the opening lines for In short, waiting for How it makes money",
          arguments: [WriterAvailability.Reason.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .other])
    func unavailable(reason: WriterAvailability.Reason) async {
        let writer = Writer(availability: .unavailable(reason))
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer)
        #expect(texts == CompanyTexts(overview: .openingLines(Self.description), business: .waitingForAppleIntelligence))
        #expect(writer.calls.isEmpty)
    }

    @Test("Unavailable with no usable opening lines: waiting for both")
    func unavailableNoOpeningLines() async {
        let headingsOnly = S.business(["Overview", "Our Products", TextOpeningLinesTests.boilerplate[0]])
        let texts = await SectionsComposer.compose(business: headingsOnly,
                                                   writer: Writer(availability: .unavailable(.modelNotReady)))
        #expect(texts == CompanyTexts(overview: .waitingForAppleIntelligence, business: .waitingForAppleIntelligence))
    }

    // MARK: No description

    @Test("No business text: the description was not found, for both, whatever the availability",
          arguments: [WriterAvailability.available, .unavailable(.appleIntelligenceNotEnabled)])
    func noDescription(availability: WriterAvailability) async {
        let writer = Writer(availability: availability)
        let texts = await SectionsComposer.compose(business: nil, writer: writer)
        #expect(texts == CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound))
        #expect(writer.calls.isEmpty)
    }

    // MARK: Not stated, cut, long

    @Test("\"Not stated in the text.\" becomes notStated, after trimming",
          arguments: ["Not stated in the text.", "Not stated in the text.\n", "  Not stated in the text.  \n\n"])
    func notStated(answer: String) async {
        let texts = await SectionsComposer.compose(business: Self.business,
                                                   writer: Self.answers(overview: answer, business: answer))
        #expect(texts == CompanyTexts(overview: .notStated, business: .notStated))
    }

    @Test("A cut answer keeps its full sentences and is marked shortened")
    func cut() async {
        let writer = Self.answers(overview: "Northvale designs precision sensors. It sells them to factories and",
                                  business: Self.businessAnswer + " Its largest", wasCut: true)
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer)
        #expect(texts.overview == .written("Northvale designs precision sensors.", shortened: true))
        #expect(texts.business == .written(Self.businessAnswer, shortened: true))
    }

    @Test("A long answer is shortened to its limit: 60 words for the overview, 100 for the business")
    func long() async {
        let overview = S.paragraph([25, 25, 25], seed: 2), business = S.paragraph([25, 25, 25, 25, 25], seed: 3)
        let texts = await SectionsComposer.compose(business: Self.business,
                                                   writer: Self.answers(overview: overview, business: business))
        #expect(texts.overview == .written(S.paragraph([25, 25], seed: 2), shortened: true))
        #expect(texts.business == .written(S.paragraph([25, 25, 25, 25], seed: 3), shortened: true))
    }

    @Test("A long answer with no full sentence within the limit is shown as it came, not shortened")
    func tooLong() async {
        let overview = S.sentence(70, seed: 4)
        let texts = await SectionsComposer.compose(business: Self.business,
                                                   writer: Self.answers(overview: overview + "\n"))
        #expect(texts.overview == .written(overview, shortened: false))
    }

    // MARK: Errors

    static let errors: [any Error] = [SectionWriterError.guardrail, SectionWriterError.refusal,
                                      SectionWriterError.rateLimited, SectionWriterError.other("model error"),
                                      URLError(.timedOut)]

    @Test("An error gives failed for that text only, with no retry", arguments: errors)
    func error(error: any Error) async {
        let writer = Writer(overview: [.failure(error)], business: [.answer(Self.businessAnswer, wasCut: false)])
        let texts = await SectionsComposer.compose(business: Self.business, writer: writer)
        #expect(texts == CompanyTexts(overview: .failed, business: .written(Self.businessAnswer, shortened: false)))
        #expect(writer.calls.map(\.section) == [.overview, .business])
    }

    @Test("An empty answer gives failed")
    func emptyAnswer() async {
        let texts = await SectionsComposer.compose(business: Self.business, writer: Self.answers(business: " \n "))
        #expect(texts.business == .failed)
    }

    @Test("contextExceeded on the first call: one retry with the first half of the words, cut at a sentence end")
    func contextExceededRetry() async throws {
        let long = S.business(S.body(1_000, seed: 5))
        let writer = Writer(overview: [.failure(SectionWriterError.contextExceeded),
                                       .answer(Self.overviewAnswer, wasCut: false)],
                            business: [.answer(Self.businessAnswer, wasCut: false)])
        let texts = await SectionsComposer.compose(business: long, writer: writer)
        #expect(texts == CompanyTexts(overview: .written(Self.overviewAnswer, shortened: false),
                                      business: .written(Self.businessAnswer, shortened: false)))

        let calls = writer.calls
        try #require(calls.count == 3)
        #expect(calls.map(\.section) == [.overview, .overview, .business])
        #expect(calls[0].text == long.text)
        let half = calls[1].text
        let words = SectionLength.wordCount(half)
        #expect(words <= 500 && words >= 450, "the retry had \(words) words")
        #expect(long.text.hasPrefix(half))
        #expect(half.hasSuffix("."))
        #expect(calls[2].text == long.text)   // the business starts again from the whole text
    }

    @Test("contextExceeded twice gives failed: the retry happens once")
    func contextExceededTwice() async {
        let writer = Writer(overview: [.failure(SectionWriterError.contextExceeded),
                                       .failure(SectionWriterError.contextExceeded)],
                            business: [.answer(Self.businessAnswer, wasCut: false)])
        let texts = await SectionsComposer.compose(business: S.business(S.body(400)), writer: writer)
        #expect(texts.overview == .failed)
        #expect(texts.business == .written(Self.businessAnswer, shortened: false))
        #expect(writer.calls.map(\.section) == [.overview, .overview, .business])
    }

    @Test("contextExceeded on a text with no first half gives failed, and the model is never sent an empty text")
    func contextExceededNothingToHalve() async {
        let oneWord = BusinessText(text: "Northvale.", words: 1, truncated: false, foundBy: .heading)
        let writer = Writer(overview: [.failure(SectionWriterError.contextExceeded),
                                       .answer(Self.overviewAnswer, wasCut: false)],
                            business: [.answer(Self.businessAnswer, wasCut: false)])
        let texts = await SectionsComposer.compose(business: oneWord, writer: writer)
        #expect(texts == CompanyTexts(overview: .failed, business: .written(Self.businessAnswer, shortened: false)))
        #expect(writer.calls.map(\.text) == ["Northvale.", "Northvale."])
    }

    // MARK: Cancellation

    @Test("Cancelled before it starts: both texts stay nil and the writer is not called")
    func cancelledBeforeStart() async {
        let writer = Self.answers()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await SectionsComposer.compose(business: Self.business, writer: writer)
        }
        #expect(await task.value == .pending)
        #expect(writer.calls.isEmpty)
    }

    @Test("Cancelled while the business is written: the overview is kept, the business stays nil, not failed",
          arguments: [CancellationError() as any Error, SectionWriterError.other("interrupted")])
    func cancelledDuringBusiness(thrown: any Error) async throws {
        let writer = Writer(overview: [.answer(Self.overviewAnswer, wasCut: false)],
                            business: [.waitForCancellation(thenThrow: thrown)])
        let task = Task { await SectionsComposer.compose(business: Self.business, writer: writer) }
        for _ in 0..<2_000 where writer.calls.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(writer.calls.count == 2)
        task.cancel()
        let texts = await task.value
        #expect(texts == CompanyTexts(overview: .written(Self.overviewAnswer, shortened: false), business: nil))
    }

    @Test("Cancelled while the overview is written: both texts stay nil, not failed")
    func cancelledDuringOverview() async throws {
        let writer = Writer(overview: [.waitForCancellation(thenThrow: SectionWriterError.other("interrupted"))],
                            business: [.answer(Self.businessAnswer, wasCut: false)])
        let task = Task { await SectionsComposer.compose(business: Self.business, writer: writer) }
        for _ in 0..<2_000 where writer.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        #expect(await task.value == .pending)
        #expect(writer.calls.map(\.section) == [.overview])
    }
}
