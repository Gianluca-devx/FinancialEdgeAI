//
//  TextOpeningLinesTests.swift
//  SnapshotTests
//
//  OpeningLines: the no-AI fallback of "In short" (spec Logic, Tests > Text). All text is made up.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("OpeningLines")
struct TextOpeningLinesTests {
    typealias S = TextSamples

    /// 13 + 13 + 15 = 41 words.
    static let description = "Northvale Instruments designs and sells precision sensors for factories, laboratories and "
        + "research hospitals. The company was founded in 1987 and is based in Lake Arden, Ohio. It serves about 3,100 "
        + "customers in 40 countries through a direct sales force and distributors."

    static func opening(_ lines: [String]) -> String? { OpeningLines.text(from: S.business(lines)) }

    @Test("A description with no heading or boilerplate gives its full sentences")
    func plainDescription() {
        #expect(SectionLength.wordCount(Self.description) == 41)
        #expect(Self.opening([Self.description]) == Self.description)
    }

    static let boilerplate = [
        "Some statements in this section are forward-looking and involve risks that could change our results.",
        "References in this section to the Company mean Northvale Instruments and its subsidiaries together.",
        "All references to Northvale mean Northvale Instruments, Inc. and its consolidated subsidiaries.",
        "The term Northvale refers to Northvale Instruments, Inc. and its consolidated subsidiaries.",
        "We use the words Northvale, we and our to refer to the parent company and its subsidiaries.",
        "As used in this section, the words we, us and our mean Northvale Instruments and its subsidiaries.",
        "Unless the context requires otherwise, we means Northvale Instruments, Inc. and its consolidated subsidiaries.",
        "Information from our proxy statement is incorporated by reference into this part of the annual filing.",
        "Certain exhibits are incorporated herein by reference to our earlier filings with the Commission.",
        "This report contains statements about plans and expectations for the coming fiscal year.",
        "This annual report contains several measures that are explained in the sections that follow.",
        "This Annual Report on Form 10-K contains information about our segments and our main products.",
        "This report on Form 10-K contains information about our segments, our plants and our main products.",
    ]

    @Test("A paragraph whose first sentence is boilerplate is skipped whole", arguments: boilerplate)
    func boilerplateSkipped(first: String) {
        #expect(SectionLength.wordCount(first) > OpeningLines.headingWords)
        let paragraph = first + " " + S.sentence(12, seed: 1)
        #expect(Self.opening([paragraph, Self.description]) == Self.description)
    }

    @Test("Only the first sentence of a paragraph decides whether it is boilerplate")
    func boilerplateOnlyInFirstSentence() {
        let paragraph = "Northvale Instruments designs and sells precision sensors for factories. "
            + "Some statements below are forward-looking."
        #expect(Self.opening([paragraph, Self.description]) == paragraph)
    }

    @Test("Lines of 8 words or fewer are headings, with or without a final period",
          arguments: ["Overview", "Our Company.", "General Development of the Business",
                      "Northvale makes sensors for factories and research laboratories.",
                      "Our Products, Our Markets and Our Main Customers"])
    func shortLinesSkipped(heading: String) {
        #expect(SectionLength.wordCount(heading) <= 8)
        #expect(Self.opening([heading, Self.description]) == Self.description)
    }

    @Test("A line of 9 words is not a heading")
    func nineWords() {
        let line = "Northvale makes sensors for factories and for research laboratories."
        #expect(SectionLength.wordCount(line) == 9)
        #expect(Self.opening([line, Self.description]) == line)
    }

    @Test("Lines starting with (a), A. or 1. are headings, however long",
          arguments: ["(a) General Development of Business.",
                      "(a) General Development of the Business of the Company and Its Subsidiaries Since 2019.",
                      "A. Overview of Our Business, Our Principal Products and Our Markets Around the World.",
                      "1. Business Overview and the Strategy of the Company for Its Markets and Customers."])
    func markedHeadingsSkipped(heading: String) {
        #expect(Self.opening([heading, Self.description]) == Self.description)
    }

    @Test("Headings and boilerplate are skipped in any order before the description")
    func mixedSkips() {
        let lines = ["(a) General Development of Business.", Self.boilerplate[1], "Overview", Self.boilerplate[0],
                     Self.description, S.paragraph([20, 20])]
        #expect(Self.opening(lines) == Self.description)
    }

    @Test("Full sentences are kept up to 60 words, and the limit is inclusive")
    func sixtyWords() {
        let three25 = S.paragraph([25, 25, 25], seed: 2)
        #expect(Self.opening([three25]) == S.paragraph([25, 25], seed: 2))
        let three20 = S.paragraph([20, 20, 20], seed: 3)
        #expect(Self.opening([three20]) == three20)
        let over = S.paragraph([20, 20, 21], seed: 4)
        #expect(Self.opening([over]) == S.paragraph([20, 20], seed: 4))
    }

    @Test("Only the first remaining paragraph is used")
    func firstParagraphOnly() {
        let first = S.paragraph([30], seed: 5)
        #expect(Self.opening([first, Self.description]) == first)
    }

    @Test("A first sentence over 60 words gives nil")
    func firstSentenceTooLong() {
        #expect(Self.opening([S.paragraph([61, 10], seed: 6), Self.description]) == nil)
        #expect(Self.opening([S.paragraph([60, 10], seed: 7)]) == S.sentence(60, seed: 7))
    }

    @Test("Nothing left after headings and boilerplate gives nil")
    func nothingRemains() {
        #expect(Self.opening(["Overview", Self.boilerplate[0], "(a) General Development of Business."]) == nil)
    }

    @Test("The made-up filing: FilingText, Item1Locator, then OpeningLines skips the references and the subheading")
    func filingEndToEnd() throws {
        let text = FilingText.plainText(fromHTML: try RepoFiles.fixture("Text-filing.html"))
        let business = try #require(Item1Locator.businessText(in: text))
        #expect(OpeningLines.text(from: business) == "Northvale Instruments designs and sells precision sensors for "
                + "factories, laboratories and research hospitals. The company was founded in 1987 and is based in Lake "
                + "Arden, Ohio. It serves about 3,100 customers in 40 countries.")
    }

    @Test("A paragraph with no full sentence within 60 words gives nil")
    func noFullSentence() {
        #expect(Self.opening(["Our products include the following families of sensors and related software tools:",
                              Self.description]) == nil)
    }
}
