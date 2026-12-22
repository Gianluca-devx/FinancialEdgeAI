//
//  PresentationSectionPresenterTests.swift
//  SnapshotTests
//
//  The text cards by the spec's copy table: every SectionText case × every availability × running and offline.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Presentation: text cards")
struct PresentationSectionPresenterTests {

    typealias S = PresentationSamples

    static func card(_ text: SectionText?, _ availability: WriterAvailability = .available, running: Bool = false,
                     online: Bool = false, section: SectionLength.Section = .overview) -> SectionCardDisplay {
        SectionPresenter.card(text, section: section, availability: availability, isRunning: running, isOnline: online)
    }

    @Test("Titles")
    func titles() {
        #expect(Self.card(.notStated, section: .overview).title == "In short")
        #expect(Self.card(.notStated, section: .business).title == "How it makes money")
    }

    @Test("A written text carries the canvas's AI note, with the shortened clause when shortened")
    func written() {
        let card = Self.card(.written("Northvale makes sensors.", shortened: false))
        #expect(card.kind == .text)
        #expect(card.body == "Northvale makes sensors.")
        #expect(card.note == "Written by Apple Intelligence on this iPhone from the annual report. It can miss details.")
        #expect(card.noteSource == .appleIntelligence)
        #expect(!card.isWriting)
        #expect(card.accessibilityLabel == "In short. Northvale makes sensors. Written by Apple Intelligence on this "
                + "iPhone from the annual report. It can miss details.")

        let shortened = Self.card(.written("Northvale licenses software.", shortened: true),
                                  .unavailable(.appleIntelligenceNotEnabled), section: .business)
        #expect(shortened.note == "Written by Apple Intelligence on this iPhone from the annual report, "
                + "then shortened to fit. It can miss details.")
    }

    @Test("Not stated shows the canvas's two lines")
    func notStated() {
        let card = Self.card(.notStated, section: .business)
        #expect(card.kind == .message)
        #expect(card.headline == "Not stated in the report text")
        #expect(card.body == "The report's business section doesn't say what the company sells. "
                + "The AI writes only what the report states.")
        #expect(card.note == nil)
    }

    @Test("Opening lines carry their note and the note of the availability now")
    func openingLines() {
        let text = SectionText.openingLines("Quillon Health develops home test kits.")
        let off = Self.card(text, .unavailable(.appleIntelligenceNotEnabled))
        #expect(off.kind == .text)
        #expect(off.body == "Quillon Health develops home test kits.")
        #expect(off.note == "The opening lines of the company's own description, from its annual report. "
                + "Turn on Apple Intelligence in Settings for a written summary.")
        #expect(off.noteSource == .companyReport)
        #expect(!off.isWriting)

        let device = Self.card(text, .unavailable(.deviceNotEligible))
        #expect(device.note == "The opening lines of the company's own description, from its annual report. "
                + "Written summaries need an iPhone that supports Apple Intelligence.")

        let on = Self.card(text, .available, running: true)
        #expect(on.body == "Quillon Health develops home test kits.")
        #expect(on.note == "The opening lines of the company's own description, from its annual report.")
        #expect(on.isWriting)

        let idle = Self.card(text, .available, running: false, online: true)
        #expect(idle.body == "Quillon Health develops home test kits.")
        #expect(idle.note == "The opening lines of the company's own description, from its annual report.")
        #expect(!idle.isWriting)
    }

    @Test("Waiting for Apple Intelligence shows the availability note, or Writing… once it is available and runs")
    func waiting() {
        #expect(Self.card(.waitingForAppleIntelligence, .unavailable(.modelNotReady)).body
                == "Apple Intelligence is getting ready. The summary is written once it is.")
        #expect(Self.card(.waitingForAppleIntelligence, .unavailable(.other)).body
                == "Apple Intelligence is getting ready. The summary is written once it is.")
        #expect(Self.card(.waitingForAppleIntelligence, .unavailable(.appleIntelligenceNotEnabled)).body
                == "Turn on Apple Intelligence in Settings for a written summary.")
        let available = Self.card(.waitingForAppleIntelligence, .available, running: true)
        #expect(available.kind == .writing)
        #expect(available.body == "Writing\u{2026}")
        #expect(available.isWriting)
        // Available with nothing running: not written yet, never a "Writing…" mark that nothing will end.
        for online in [true, false] {
            let idle = Self.card(.waitingForAppleIntelligence, .available, running: false, online: online)
            #expect(idle.kind == .message)
            #expect(idle.body == Copy.Sections.notWrittenYet)
            #expect(!idle.isWriting)
        }
    }

    @Test("Not found, failed, and nil")
    func states() {
        #expect(Self.card(.descriptionNotFound).body
                == "The company's description could not be found in its annual report.")
        #expect(Self.card(.failed).body == "The summary couldn't be written for this report.")
        #expect(Self.card(.failed, running: true).kind == .writing)
        #expect(Self.card(nil, running: true).body == "Writing\u{2026}")
        #expect(Self.card(nil, running: false, online: false).body
                == "Not written yet. It is written the next time you open this company online.")
        // Online with nothing running (a completion that ended without a text): no endless "Writing…".
        #expect(Self.card(nil, running: false, online: true).body
                == "Not written yet. It is written the next time you open this company online.")
        #expect(Self.card(nil, running: true, online: false).kind == .writing)
    }

    @Test("Every text × availability × running × online gives its copy",
          arguments: S.sectionTexts, [true, false])
    func everyCase(text: SectionText?, running: Bool) {
        for availability in S.availabilities {
            for online in [true, false] {
                for section in SectionLength.Section.allCases {
                    let card = Self.card(text, availability, running: running, online: online, section: section)
                    #expect(card.title == Copy.Sections.title(section))
                    #expect(card.body?.isEmpty == false, "no body for \(String(describing: text)) \(availability)")
                    #expect(card.accessibilityLabel.hasPrefix(card.title))
                    #expect(card.isWriting == (card.kind == .writing) || card.kind == .text)
                    switch text {
                    case .written(let body, let shortened):
                        #expect(card.body == body)
                        #expect(card.note == Copy.Sections.aiNote(shortened: shortened))
                    case .notStated:
                        #expect(card.headline == Copy.Sections.notStatedTitle)
                    case .openingLines(let body):
                        #expect(card.body == body)
                        #expect(card.note?.hasPrefix(Copy.Sections.openingLines) == true)
                        if case .unavailable(let reason) = availability {
                            #expect(card.note?.hasSuffix(Copy.Sections.availabilityNote(reason)) == true)
                        }
                        #expect(card.isWriting == (availability == .available && running))
                    case .waitingForAppleIntelligence:
                        if case .unavailable(let reason) = availability {
                            #expect(card.body == Copy.Sections.availabilityNote(reason))
                        } else {
                            #expect(card.body == (running ? Copy.Sections.writing : Copy.Sections.notWrittenYet))
                            #expect(card.isWriting == running)
                        }
                    case .descriptionNotFound:
                        #expect(card.body == Copy.Sections.descriptionNotFound)
                    case .failed:
                        #expect(card.body == (running ? Copy.Sections.writing : Copy.Sections.failed))
                    case nil:
                        #expect(card.body == (running ? Copy.Sections.writing : Copy.Sections.notWrittenYet))
                    }
                }
            }
        }
    }

    @Test("Every availability reason has its own note, and none is empty")
    func availabilityNotes() {
        let reasons: [WriterAvailability.Reason] = [.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .other]
        for reason in reasons { #expect(!Copy.Sections.availabilityNote(reason).isEmpty) }
        #expect(Copy.Sections.availabilityNote(.modelNotReady) == Copy.Sections.availabilityNote(.other))
        #expect(Copy.Sections.availabilityNote(.deviceNotEligible)
                != Copy.Sections.availabilityNote(.appleIntelligenceNotEnabled))
    }
}
