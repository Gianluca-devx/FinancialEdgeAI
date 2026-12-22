//
//  SectionsComposer.swift
//  Snapshot
//
//  Turns the business text and the writer's answers into the two texts (spec D5).
//

import Foundation
import os

/// The two texts of a company from its business text, by spec D5:
/// - no business text: `descriptionNotFound` for both (rule 7);
/// - the writer unavailable: "In short" gets the opening lines of Item 1, or `waitingForAppleIntelligence` when there are
///   none, and "How it makes money" gets `waitingForAppleIntelligence` (rule 6);
/// - the writer available: the overview, then the business. Each answer goes through `SectionLength` (rule 4), and
///   "Not stated in the text." (after trimming) becomes `notStated` (rule 8). On `.contextExceeded` the text is written
///   once more from the first half of the words, cut at a sentence end (rule 5). Any other error gives `failed`, logged
///   and never shown.
///
/// It never throws. When the task is cancelled, the texts not yet done stay nil, so nothing is saved as `failed` and the
/// coordinator completes them later.
nonisolated enum SectionsComposer {
    private static let logger = Logger(subsystem: "GianlucaPascarella.Dev.Snapshot", category: "SectionsComposer")

    static func compose(business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts {
        await compose(business: business, writer: writer, sections: Set(SectionLength.Section.allCases))
    }

    /// The same, with Apple's model asked for `sections` only (in the order overview, business): completing one text of
    /// a saved copy costs one call. The texts not asked for are nil. With no business text, or no Apple Intelligence,
    /// no call is made and both texts are given, as above.
    static func compose(business: BusinessText?, writer: any SectionWriter,
                        sections: Set<SectionLength.Section>) async -> CompanyTexts {
        guard let business else {
            return CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound)
        }
        guard writer.availability == .available else {
            let overview = OpeningLines.text(from: business).map(SectionText.openingLines) ?? .waitingForAppleIntelligence
            return CompanyTexts(overview: overview, business: .waitingForAppleIntelligence)
        }
        var texts = CompanyTexts.pending
        for section in SectionLength.Section.allCases where sections.contains(section) {
            guard let text = await write(section, from: business.text, writer: writer) else { return texts }
            texts[section] = text
        }
        return texts
    }

    /// One text, or nil when the task was cancelled before it was done.
    private static func write(_ section: SectionLength.Section, from text: String,
                              writer: any SectionWriter) async -> SectionText? {
        if Task.isCancelled { return nil }
        let raw: RawSection
        do {
            do {
                raw = try await writer.write(section, from: text)
            } catch SectionWriterError.contextExceeded {
                if Task.isCancelled { return nil }
                let half = SentenceCut.opening(of: text, maxWords: SectionLength.wordCount(text) / 2).text
                // A text of one word has no first half: the model is never sent an empty text.
                guard !half.isEmpty else { throw SectionWriterError.contextExceeded }
                logger.notice("The \(section.rawValue, privacy: .public) text did not fit: retrying with half the words.")
                raw = try await writer.write(section, from: half)
            }
        } catch {
            // A cancelled task can surface as another error from the model: it is still an interruption.
            if error is CancellationError || Task.isCancelled { return nil }
            logger.error("The \(section.rawValue, privacy: .public) text failed: \(String(describing: error))")
            return .failed
        }
        return sectionText(from: raw, section: section)
    }

    /// The answer as the card stores it.
    static func sectionText(from raw: RawSection, section: SectionLength.Section) -> SectionText {
        let trimmed = raw.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == SectionLength.notStated { return .notStated }
        guard !trimmed.isEmpty else {
            logger.error("The \(section.rawValue, privacy: .public) answer was empty.")
            return .failed
        }
        let result = SectionLength.apply(raw.text, section: section, wasCut: raw.wasCut)
        switch result.outcome {
        case .shortened:
            return .written(result.text.trimmingCharacters(in: .whitespacesAndNewlines), shortened: true)
        case .unchanged:
            return .written(trimmed, shortened: false)
        case .tooLong:
            // No full sentence fits the limit: the answer is shown as it came rather than lost (as Product 1's
            // Amendment 1 keeps it); the contract has no "too long" state, so it is not marked shortened.
            return .written(trimmed, shortened: false)
        }
    }
}
