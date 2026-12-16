//
//  SectionLengthTests.swift
//  FinancialEdgeAITests
//
//  Created by Gianluca Pascarella on 16/12/2026.
//
import Foundation
import Testing

/// The rule of `SectionLength` (`Specs/product-1-apple-models.md`, Amendment 1): a long or cut answer keeps its opening
/// full sentences within the limit, and nothing else changes. Every company and number here is made up.
struct SectionLengthTests {

    /// A sentence of exactly `count` words, ending with a period.
    private func sentence(_ count: Int, start: String = "The company sells") -> String {
        let opening = start.split(separator: " ").map(String.init)
        return (opening + Array(repeating: "tools", count: count - opening.count)).joined(separator: " ") + "."
    }

    // MARK: - Unchanged

    @Test func anAnswerWithinItsLimitIsUnchanged() {
        let answer = "  Quillfern Instruments designs precision measuring tools. It is based in Dayton, Ohio.\n"
        let result = SectionLength.apply(answer, section: .overview, wasCut: false)
        #expect(result == SectionLength.Result(text: answer, outcome: .unchanged))
    }

    @Test(arguments: SectionLength.Section.allCases, [false, true])
    func notStatedIsUnchanged(section: SectionLength.Section, wasCut: Bool) {
        let result = SectionLength.apply(SectionLength.notStated, section: section, wasCut: wasCut)
        #expect(result == SectionLength.Result(text: SectionLength.notStated, outcome: .unchanged))
    }

    // MARK: - Shortened

    @Test func aLongAnswerIsShortenedAtASentenceEnd() {
        let first = sentence(30), second = sentence(40, start: "Its customers buy"), third = sentence(40, start: "It also")
        let result = SectionLength.apply([first, second, third].joined(separator: " "), section: .business, wasCut: false)
        #expect(result == SectionLength.Result(text: first + " " + second, outcome: .shortened(droppedWords: 40)))
    }

    @Test func aCutAnswerLosesItsUnfinishedSentence() {
        let first = sentence(30), second = sentence(30, start: "Its customers buy")
        let answer = first + " " + second + " It also sells gauges and"
        let result = SectionLength.apply(answer, section: .business, wasCut: true)
        #expect(result == SectionLength.Result(text: first + " " + second, outcome: .shortened(droppedWords: 5)))
    }

    @Test func aCutAnswerThatEndsAtASentenceEndKeepsAllOfIt() {
        let answer = sentence(30) + " " + sentence(30, start: "Its customers buy")
        let result = SectionLength.apply(answer + "\n", section: .business, wasCut: true)
        #expect(result == SectionLength.Result(text: answer, outcome: .shortened(droppedWords: 0)))
    }

    @Test func aClosingQuoteEndsTheSentenceWithIt() {
        let first = "It reports one segment, called \u{201C}Workshop Tools.\u{201D}"
        let result = SectionLength.apply(first + " " + sentence(70, start: "Its customers buy"), section: .overview,
                                         wasCut: false)
        #expect(result == SectionLength.Result(text: first, outcome: .shortened(droppedWords: 70)))
    }

    // MARK: - Abbreviations and decimals are not sentence ends

    /// A first sentence over the overview's limit that holds an abbreviation or a decimal early on: a splitter that took
    /// its period for a sentence end would return the words before it.
    @Test(arguments: ["It sells tools in the U.S. and", "Quillfern Instruments, Inc. designs and", "Revenue was $3.5 billion and"])
    func aPeriodInsideASentenceIsNotAnEnd(start: String) {
        let answer = sentence(70, start: start) + " " + sentence(10, start: "It is based")
        let result = SectionLength.apply(answer, section: .overview, wasCut: false)
        #expect(result == SectionLength.Result(text: answer, outcome: .tooLong))
    }

    @Test func noFullSentenceThatFitsKeepsTheAnswerAndMarksIt() {
        let answer = sentence(70)
        #expect(SectionLength.apply(answer, section: .overview, wasCut: false)
                == SectionLength.Result(text: answer, outcome: .tooLong))
        let unfinished = String(sentence(30).dropLast()) + " and it also"   // a cut answer with no full sentence
        #expect(SectionLength.apply(unfinished, section: .business, wasCut: true)
                == SectionLength.Result(text: unfinished, outcome: .tooLong))
    }

    // MARK: - The check of criterion 2

    @Test func everyShortenedAnswerPassesTheCheck() {
        let cases: [(String, SectionLength.Section, Bool)] = [
            ([sentence(30), sentence(40), sentence(40)].joined(separator: " "), .business, false),
            (sentence(30) + " " + sentence(30) + " It also sells", .business, true),
            (sentence(20, start: "It sells in the U.S. and") + " " + sentence(50), .overview, false),
        ]
        for (answer, section, wasCut) in cases {
            let result = SectionLength.apply(answer, section: section, wasCut: wasCut)
            guard case .shortened = result.outcome else {
                Issue.record("not shortened: \(result.outcome)")
                continue
            }
            #expect(SectionLength.isValidShortening(original: answer, shortened: result.text, limit: section.wordLimit))
        }
    }

    /// Tamper cases: each shortening breaks one condition and must be rejected.
    @Test func theCheckRejectsWhatIsNotAnOpeningFullSentenceWithinTheLimit() {
        let original = "Revenue was $3.5 billion. " + sentence(20) + " " + sentence(20, start: "Its customers buy")
        let first = "Revenue was $3.5 billion."
        #expect(SectionLength.isValidShortening(original: original, shortened: first, limit: 60))
        #expect(!SectionLength.isValidShortening(original: original, shortened: "Revenue was $3.6 billion.", limit: 60))
        #expect(!SectionLength.isValidShortening(original: original, shortened: "Revenue was $3.5", limit: 60))
        #expect(!SectionLength.isValidShortening(original: original, shortened: "Revenue was $3.", limit: 60))
        #expect(!SectionLength.isValidShortening(original: original, shortened: "", limit: 60))
        let all = original.trimmingCharacters(in: .whitespaces)
        #expect(SectionLength.isValidShortening(original: original, shortened: all, limit: 60))
        #expect(!SectionLength.isValidShortening(original: original, shortened: all, limit: 40))
    }

    @Test func wordsAreCountedAsTheFormatCheckCountsThem() {
        #expect(SectionLength.wordCount("a  b\nc\td") == 4)
        #expect(SectionLength.wordCount(" \n") == 0)
        #expect(SectionLength.wordCount(sentence(30)) == 30)
    }
}
