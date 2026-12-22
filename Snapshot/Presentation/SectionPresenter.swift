//
//  SectionPresenter.swift
//  Snapshot
//
//  What the "In short" and "How it makes money" cards show, by the spec's copy table for the text cards. The note
//  follows the writer's availability at display time (spec D5 rule 6).
//

import Foundation

/// One text card.
nonisolated struct SectionCardDisplay: Equatable, Sendable {

    nonisolated enum Kind: Equatable, Sendable {
        /// A text to read (written by Apple Intelligence, or the report's opening lines), with its note.
        case text
        /// A state in words instead of a text ("not stated", not found, failed, waiting, not written yet).
        case message
        /// "Writing…" while a build or a completion runs.
        case writing
    }

    /// Where the note's words come from, for its icon.
    nonisolated enum NoteSource: Equatable, Sendable {
        case appleIntelligence, companyReport
    }

    let section: SectionLength.Section
    /// "In short" or "How it makes money".
    let title: String
    let kind: Kind
    /// The bold first line of a message ("Not stated in the report text"); nil otherwise.
    let headline: String?
    /// The text, the message, or "Writing…".
    let body: String?
    /// The footnote under a text; nil for messages and while writing with no text.
    let note: String?
    let noteSource: NoteSource?
    /// True while a build or a completion is writing this text: the card shows a progress mark.
    let isWriting: Bool

    /// What VoiceOver reads for the whole card: its parts as sentences.
    var accessibilityLabel: String {
        var label = ""
        for part in [title, headline, body, note].compactMap({ $0 }) {
            if let last = label.last { label += ".!?\u{2026}".contains(last) ? " " : ". " }
            label += part
        }
        return label
    }
}

nonisolated enum SectionPresenter {

    /// The card for one text.
    /// - Parameters:
    ///   - text: the stored text; nil when it is not written yet.
    ///   - availability: Apple Intelligence's availability now, at display time.
    ///   - isRunning: a build or a completion is running for this company.
    ///   - isOnline: the phone is online. The copy table shows "Not written yet" offline with nothing running; online
    ///     with nothing running (a completion that ended without a text, such as a failed download) shows the same
    ///     copy, never a "Writing…" mark that nothing will end. Kept in the signature so the caller states it.
    static func card(_ text: SectionText?, section: SectionLength.Section, availability: WriterAvailability,
                     isRunning: Bool, isOnline: Bool) -> SectionCardDisplay {
        let title = Copy.Sections.title(section)
        func display(_ kind: SectionCardDisplay.Kind, headline: String? = nil, body: String?, note: String? = nil,
                     source: SectionCardDisplay.NoteSource? = nil, writing: Bool = false) -> SectionCardDisplay {
            SectionCardDisplay(section: section, title: title, kind: kind, headline: headline, body: body, note: note,
                               noteSource: source, isWriting: writing)
        }
        let writing = display(.writing, body: Copy.Sections.writing, writing: true)

        switch text {
        case .written(let body, let shortened):
            return display(.text, body: body, note: Copy.Sections.aiNote(shortened: shortened), source: .appleIntelligence)

        case .notStated:
            return display(.message, headline: Copy.Sections.notStatedTitle, body: Copy.Sections.notStatedDetail)

        case .openingLines(let body):
            switch availability {
            case .available:
                // Apple Intelligence is on now: no availability note. The text stays readable, with the writing mark
                // only while a completion actually runs (never a mark that waits forever).
                return display(.text, body: body, note: Copy.Sections.openingLines, source: .companyReport,
                               writing: isRunning)
            case .unavailable(let reason):
                let note = "\(Copy.Sections.openingLines) \(Copy.Sections.availabilityNote(reason))"
                return display(.text, body: body, note: note, source: .companyReport)
            }

        case .waitingForAppleIntelligence:
            switch availability {
            // The copy table: with Apple Intelligence available the completion runs, and the card shows "Writing…".
            // With nothing running (the screen has not started it yet, or the company was deleted meanwhile) it is not
            // written yet, as a nil text: never a "Writing…" mark that nothing will end.
            case .available: return isRunning ? writing : display(.message, body: Copy.Sections.notWrittenYet)
            case .unavailable(let reason): return display(.message, body: Copy.Sections.availabilityNote(reason))
            }

        case .descriptionNotFound:
            return display(.message, body: Copy.Sections.descriptionNotFound)

        case .failed:
            // A failed text is written again once per launch: while that runs, the card shows "Writing…".
            return isRunning ? writing : display(.message, body: Copy.Sections.failed)

        case nil:
            // "Writing…" only while a build or a completion runs (the copy table).
            return isRunning ? writing : display(.message, body: Copy.Sections.notWrittenYet)
        }
    }
}
