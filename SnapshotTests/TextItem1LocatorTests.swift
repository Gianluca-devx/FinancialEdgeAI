//
//  TextItem1LocatorTests.swift
//  SnapshotTests
//
//  Item1Locator: the body of Item 1 in a filing's plain text (spec Logic, Tests > Text). All text is made up.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Item1Locator")
struct TextItem1LocatorTests {
    typealias S = TextSamples

    static let cover = ["UNITED STATES", "SECURITIES AND EXCHANGE COMMISSION", "FORM 10-K", "Northvale Instruments, Inc."]
    static let tableOfContents = ["TABLE OF CONTENTS", "PART I", "Item 1. Business 3", "Item 1A. Risk Factors 12",
                                  "Item 1B. Unresolved Staff Comments 20", "Item 1C. Cybersecurity 20",
                                  "Item 2. Properties 21", "Item 3. Legal Proceedings 21"]
    static let riskFactors = ["Item 1A. Risk Factors"] + S.body(120, seed: 40)

    // MARK: Headings

    @Test("The table of contents is skipped: the section under the real heading wins")
    func tableOfContentsSkipped() throws {
        let body = S.body(300, seed: 1)
        let text = S.lines(Self.cover, Self.tableOfContents, ["PART I", "Item 1. Business"], body, Self.riskFactors)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == body.joined(separator: "\n"))
        #expect(found.words == 300)
        #expect(found.foundBy == .heading)
        #expect(!found.truncated)
    }

    @Test("The longest section wins, not the first one with 150 words")
    func longestNotFirst() throws {
        let short = S.body(160, seed: 2), long = S.body(400, seed: 3)
        let text = S.lines(["Item 1. Business"], short, Self.riskFactors, ["Item 1. Business"], long, Self.riskFactors)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == long.joined(separator: "\n"))
        #expect(found.words == 400)
    }

    @Test("The longest section wins, not the last one")
    func longestNotLast() throws {
        let long = S.body(400, seed: 4), short = S.body(160, seed: 5)
        let text = S.lines(["Item 1. Business"], long, Self.riskFactors, ["Item 1. Business"], short, Self.riskFactors)
        #expect(try #require(Item1Locator.businessText(in: text)).text == long.joined(separator: "\n"))
    }

    @Test("A heading split over two lines counts as one, in the table of contents and in the body")
    func splitHeading() throws {
        let body = S.body(200, seed: 6)
        let text = S.lines(["TABLE OF CONTENTS", "Item 1.", "Business", "3", "Item 1A.", "Risk Factors", "12",
                            "PART I", "ITEM 1:", "Our Business"], body, ["Item 1A.", "Risk Factors"], S.body(80))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == body.joined(separator: "\n"))   // without the "Our Business" line
        #expect(found.foundBy == .heading)
    }

    @Test("A split combined heading runs past Item 2 to Item 3")
    func splitCombinedHeading() throws {
        let body = S.body(200, seed: 7), properties = S.body(40, seed: 8)
        let text = S.lines(["Items 1 and 2.", "Business and Properties"], body, ["Item 2. Properties"], properties,
                           ["Item 3. Legal Proceedings"], S.body(60))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == (body + ["Item 2. Properties"] + properties).joined(separator: "\n"))
    }

    static let endLines = ["Item 1A. Risk Factors", "ITEM 1B. UNRESOLVED STAFF COMMENTS", "Item 1C. Cybersecurity",
                           "Item 2. Properties", "Item 3. Legal Proceedings", "Items 1A and 1B. Risk Factors"]

    @Test("A section ends at Item 1A, 1B, 1C, 2 or 3; a combined one at the same lines except Item 2",
          arguments: endLines)
    func sectionEnds(end: String) throws {
        let body = S.body(200, seed: 28), after = S.body(400, seed: 29)
        let plain = S.lines(["Item 1. Business"], body, [end], after)
        #expect(try #require(Item1Locator.businessText(in: plain)).text == body.joined(separator: "\n"))

        let combined = S.lines(["Items 1 and 2. Business and Properties"], body, [end], after)
        let found = try #require(Item1Locator.businessText(in: combined))
        let ends = !end.hasPrefix("Item 2.")
        #expect(found.text == (ends ? body : body + [end] + after).joined(separator: "\n"))
    }

    @Test("Item 1, Item 4 to Item 16 and Item 2 in a longer number do not end a section",
          arguments: ["Item 1. Business (continued)", "Item 4. Mine Safety Disclosures", "Item 7. Management's Discussion",
                      "Item 16. Form 10-K Summary", "Item 21. Exhibits"])
    func notSectionEnds(line: String) throws {
        let body = S.body(200, seed: 30), after = S.body(100, seed: 31)
        let text = S.lines(["Item 1. Business"], body, [line], after, Self.riskFactors)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == (body + [line] + after).joined(separator: "\n"))
    }

    static let headingVariants: [(line: String, combined: Bool)] = [
        ("ITEMS 1.\u{00A0}AND\u{00A0}2.\u{00A0}\u{00A0}\u{00A0}BUSINESS AND PROPERTIES", true),
        ("Items 1. and 2.\u{00A0}\u{00A0}Business and Properties", true),
        ("Items 1 & 2. Business", true),
        ("Item 1. \u{2014} Business", false),
        ("Item 1.\u{2014}Business", false),
        ("Item 1 -- Business", false),
        ("Item 1 \u{2013} Business", false),
        ("Item 1. Description of the Business", false),
        ("Item 1. Description of Business", false),
        ("ITEM 1. BUSINESS", false),
        ("Item 1: Business", false),
        ("Item 1 Business", false),
        ("Item 1.Business", false),
        ("Item 1. Our Business", false),
        ("Item\u{00A0}1.\u{00A0}\u{00A0}\u{00A0}Business", false),
        ("item 1. business overview", false),
    ]

    @Test("Each named heading variant is a heading", arguments: headingVariants)
    func headingVariant(line: String, combined: Bool) throws {
        let match = Item1Locator.heading(in: line)
        #expect(match.isHeading)
        #expect(match.combined == combined)

        // In a document: a combined heading runs past "Item 2." to "Item 3."; the others stop at "Item 2.".
        let body = S.body(200, seed: 9), properties = S.body(30, seed: 10)
        let text = S.lines(Self.tableOfContents, [line], body, ["Item 2. Properties"], properties,
                           ["Item 3. Legal Proceedings"], S.body(50, seed: 11))
        let found = try #require(Item1Locator.businessText(in: text))
        let expected = combined ? body + ["Item 2. Properties"] + properties : body
        #expect(found.text == expected.joined(separator: "\n"))
    }

    static let notHeadings = [
        "Item 10. Directors, Executive Officers and Corporate Governance",
        "Item 1A. Risk Factors",
        "Item 1. Business4",
        "Item 11. Business Conduct",
        "Item 2. Business Properties",
        "Item 1. Financial Statements",
        "See Item 1. Business",
    ]

    @Test("Item 10., Item 1A. and Item 1. Business4 are not headings", arguments: notHeadings)
    func notHeading(line: String) {
        #expect(!Item1Locator.heading(in: line).isHeading)
        #expect(Item1Locator.businessText(in: S.lines([line], S.body(300, seed: 12))) == nil)
    }

    // MARK: Words

    @Test("A section under 150 words gives nil; 150 words is enough")
    func minimumWords() throws {
        #expect(Item1Locator.businessText(in: S.lines(["Item 1. Business"], S.body(149), Self.riskFactors)) == nil)
        let found = try #require(Item1Locator.businessText(in: S.lines(["Item 1. Business"], S.body(150),
                                                                         Self.riskFactors)))
        #expect(found.words == 150)
    }

    @Test("A long section is cut at a sentence end to at most 1,500 words", arguments: [7, 10, 13])
    func maximumWords(sentenceWords: Int) throws {
        let body = S.body(2_000, sentenceWords: sentenceWords, seed: 13).joined(separator: "\n")
        let found = try #require(Item1Locator.businessText(in: S.lines(["Item 1. Business"], [body],
                                                                         Self.riskFactors)))
        let expectedWords = 1_500 / sentenceWords * sentenceWords
        #expect(found.truncated)
        #expect(found.words == expectedWords)
        #expect(found.words == SectionLength.wordCount(found.text))
        #expect(found.text.hasSuffix("."))
        #expect(body.hasPrefix(found.text))
    }

    @Test("A section of exactly 1,500 words is not cut")
    func exactlyMaximum() throws {
        let body = S.body(1_500, sentenceWords: 7, seed: 14)
        let found = try #require(Item1Locator.businessText(in: S.lines(["Item 1. Business"], body, Self.riskFactors)))
        #expect(!found.truncated)
        #expect(found.words == 1_500)
        #expect(found.text == body.joined(separator: "\n"))
    }

    // MARK: The fallback

    @Test("A cross-reference index filing is read by the fallback")
    func crossReferenceFallback() throws {
        let text = try #require(String(data: try RepoFiles.fixture("Text-crossref.txt"), encoding: .utf8))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text.hasPrefix("Quillon Health operates outpatient clinics"))
        #expect(!found.text.contains("forward-looking"))
        #expect(found.words >= 150)
        #expect(found.words == SectionLength.wordCount(found.text))
    }

    @Test("\"General\" or \"Overview\" alone is never a heading", arguments: ["General", "Overview", "GENERAL."])
    func generalOnly(line: String) {
        #expect(Item1Locator.businessText(in: S.lines(Self.cover, [line], S.body(400, seed: 15))) == nil)
    }

    @Test("The fallback is not used when a heading gives 150 words")
    func fallbackNotUsed() throws {
        let headed = S.body(200, seed: 16)
        let text = S.lines(["Business"], S.body(600, seed: 17), ["Item 1. Business"], headed, Self.riskFactors)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .heading)
        #expect(found.text == headed.joined(separator: "\n"))
    }

    @Test("The fallback is used when every heading gives under 150 words")
    func fallbackAfterShortHeadings() throws {
        let body = S.body(300, seed: 18)
        let text = S.lines(Self.tableOfContents, ["Our Business"], body)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text == body.joined(separator: "\n"))
    }

    @Test("The fallback section ends at Item 7 or at the next such line",
          arguments: ["Item 7. Management's Discussion and Analysis", "Business Overview", "ITEM 1A. RISK FACTORS"])
    func fallbackEnds(next: String) throws {
        let body = S.body(200, seed: 19)
        let text = S.lines(["Business"], body, [next], S.body(300, seed: 20))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text == body.joined(separator: "\n"))
    }

    @Test("A fallback line needs a line of more than 25 words within 3 lines")
    func fallbackLookahead() throws {
        let three = ["Overview.", "Northvale makes sensors.", "Northvale sells sensors."]
        let two = ["Overview.", "Northvale makes sensors."]
        let long = S.body(200, seed: 21)
        // The first "Business" line has short lines only within 3 lines and a long one 4 lines down, which does not
        // count; the second has a long one 3 lines down, which does.
        let text = S.lines(["Business"], three, [S.sentence(30, seed: 27)], ["Business"], two, long)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == (two + long).joined(separator: "\n"))

        // A line of exactly 25 words is not enough; 26 is.
        let after = S.body(300, seed: 25)
        let with25 = S.lines(["Business"], [S.sentence(25, seed: 22)], two, after)
        #expect(Item1Locator.businessText(in: with25) == nil)
        let with26 = S.lines(["Business"], [S.sentence(26, seed: 22)], two, after)
        #expect(try #require(Item1Locator.businessText(in: with26)).foundBy == .fallback)
    }

    @Test("A fallback section under 150 words gives nil")
    func fallbackTooShort() {
        let text = S.lines(["Business"], S.body(140, seed: 23), ["Item 7. Management's Discussion and Analysis"],
                           S.body(400, seed: 24))
        #expect(Item1Locator.businessText(in: text) == nil)
    }

    // MARK: The fallback, Amendment 1: each matching line in order

    @Test("A running page header right above the section's own heading: the empty first section moves on")
    func fallbackRunningHeaderAboveHeading() throws {
        let body = S.body(200, seed: 41)
        let text = S.lines(Self.cover, ["Business", "Business"], body)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text == body.joined(separator: "\n"))
    }

    @Test("The first fallback section with 150 words wins, not the longest and not the last")
    func fallbackFirstWithEnoughWords() throws {
        let short = S.body(100, seed: 42), enough = S.body(160, seed: 43), long = S.body(400, seed: 44)
        let text = S.lines(["Business"], short, ["Business"], enough, ["Our Business"], long)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text == enough.joined(separator: "\n"))
    }

    @Test("Each fallback section is held to 150 words: 149 moves on, exactly 150 wins")
    func fallbackMinimumPerSection() throws {
        let short = S.body(149, seed: 49), exact = S.body(150, seed: 50)
        let text = S.lines(["Business"], short, ["Business"], exact, ["Item 1A. Risk Factors"], S.body(400, seed: 51))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.words == 150)
        #expect(found.text == exact.joined(separator: "\n"))

        // A single fallback section of exactly 150 words is enough on its own.
        let alone = try #require(Item1Locator.businessText(in: S.lines(["Our Business"], exact)))
        #expect(alone.words == 150)
    }

    @Test("Short fallback sections are never joined: when none has 150 words, nil")
    func fallbackAllShort() {
        let text = S.lines(["Business"], S.body(100, seed: 45), ["Business"], S.body(100, seed: 46),
                           ["Item 7. Management's Discussion and Analysis"], S.body(400, seed: 47))
        #expect(Item1Locator.businessText(in: text) == nil)
    }

    @Test("The search goes on past an end line: a short section ended by Item 1A, then a later heading with 150 words")
    func fallbackPastEndLine() throws {
        let short = S.body(100, seed: 52), later = S.body(180, seed: 53)
        let text = S.lines(["Business"], short, ["Item 1A. Risk Factors"], S.body(120, seed: 54), ["Our Business"], later)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)
        #expect(found.text == later.joined(separator: "\n"))
    }

    @Test("Thousands of short fallback sections are read in linear time")
    func manyFallbackHeadingsStayFast() {
        let paragraph = S.sentence(30, seed: 48)
        let text = String(repeating: "Business\n\(paragraph)\n", count: 4_000)
        var found: BusinessText?
        let elapsed = ContinuousClock().measure { found = Item1Locator.businessText(in: text) }
        #expect(elapsed < .seconds(2), "took \(elapsed)")
        #expect(found == nil)
    }

    @Test("A cross-reference index filing whose every business page starts with a running \"Business\" header")
    func crossReferenceRunningHeaders() throws {
        let text = try #require(String(data: try RepoFiles.fixture("Text-xref2.txt"), encoding: .utf8))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .fallback)

        // The "Business" lines: the contents, the first page's header, the section's own heading, then the headers of
        // the next two pages. The section runs from its heading to the next page's header.
        let lines = text.split(separator: "\n").map(String.init)
        let business = lines.indices.filter { lines[$0] == "Business" }
        try #require(business.count == 5)
        #expect(business[2] == business[1] + 1)
        #expect(found.text == lines[(business[2] + 1)..<business[3]].joined(separator: "\n"))
        #expect(found.text.hasPrefix("General\nTamberlin Clinical Supply, Inc. buys, stores and delivers"))
        #expect(!found.text.contains("Customers and Suppliers"))
        #expect(found.words >= Item1Locator.minimumWords)
        #expect(found.words == SectionLength.wordCount(found.text))
        #expect(!found.truncated)
    }

    // MARK: Repeated headings

    @Test("A heading repeated as a running page header: the section from the first one wins, the headers kept")
    func runningPageHeaders() throws {
        let pages = (0..<4).map { S.body(120, seed: 30 + $0) }
        let continued = "ITEM 1. BUSINESS (continued)"
        let body = pages[0] + pages.dropFirst().flatMap { [continued] + $0 }
        let text = S.lines(Self.tableOfContents, ["ITEM 1. BUSINESS"], body, Self.riskFactors)
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.text == body.joined(separator: "\n"))
        #expect(found.words == 480 + 3 * 4)
        #expect(found.foundBy == .heading)
    }

    @Test("Thousands of headings with no end line are read in linear time")
    func manyHeadingsStayFast() throws {
        let paragraph = S.sentence(30, seed: 26)
        let text = String(repeating: "Item 1. Business\n\(paragraph)\n", count: 4_000)
        var found: BusinessText?
        let elapsed = ContinuousClock().measure { found = Item1Locator.businessText(in: text) }
        #expect(elapsed < .seconds(2), "took \(elapsed)")
        let business = try #require(found)
        #expect(business.truncated)
        #expect(business.text.hasPrefix(paragraph + "\nItem 1. Business\n" + paragraph))   // from the first heading
        #expect(business.words <= Item1Locator.maximumWords)
    }

    // MARK: End to end

    @Test("The made-up filing: FilingText, then Item1Locator")
    func filingEndToEnd() throws {
        let text = FilingText.plainText(fromHTML: try RepoFiles.fixture("Text-filing.html"))
        let found = try #require(Item1Locator.businessText(in: text))
        #expect(found.foundBy == .heading)
        #expect(!found.truncated)
        #expect(found.text.hasPrefix("References in this Annual Report on Form 10-K to \u{201C}Northvale,\u{201D}"))
        #expect(found.text.hasSuffix("about 1,100 work outside the United States."))
        #expect(!found.text.contains("Risk Factors"))
        #expect(found.words >= 150)
    }
}
