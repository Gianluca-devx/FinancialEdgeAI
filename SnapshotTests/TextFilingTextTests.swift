//
//  TextFilingTextTests.swift
//  SnapshotTests
//
//  FilingText: the HTML of a filing as plain text (spec Logic, Tests > Text). All input is made up.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("FilingText")
struct TextFilingTextTests {
    static func plain(_ html: String) -> String { FilingText.plainText(fromHTML: Data(html.utf8)) }

    @Test("White space collapses to single spaces, line breaks included")
    func whiteSpaceCollapse() {
        #expect(Self.plain("<p>Northvale   Instruments\n\t makes\r\n  sensors.</p>") == "Northvale Instruments makes sensors.")
        #expect(Self.plain("  <div>  Northvale <b> makes </b> sensors.  </div>  ") == "Northvale makes sensors.")
    }

    @Test("A heading split by a source line break reads as one line: Item\\n1.")
    func splitItem() throws {
        let text = Self.plain("<div><span>Item\n1.</span><span>&#160;&#160;&#160;Business</span></div><div>Body.</div>")
        #expect(text == "Item 1. Business\nBody.")
        let first = try #require(text.split(separator: "\n").first)
        #expect(Item1Locator.heading(in: String(first)).isHeading)
    }

    @Test("Block ends and <br> become line breaks, and empty lines are dropped")
    func blockEnds() {
        let html = "<div>One</div><p>Two<br>Three<br/>Four<BR /></p><p> </p><div></div><h2>Five</h2><ul><li>Six</li></ul>"
            + "<table><tr><td>Seven</td></tr></table>Eight<h6>Nine</h6><DIV>Ten</DIV>"
        // Only the end of a block is a line break (spec step 3): the opening <h6> is dropped like any other tag.
        #expect(Self.plain(html) == "One\nTwo\nThree\nFour\nFive\nSix\nSeven\nEightNine\nTen")
        #expect(Self.plain("<div>Eight</div><h6>Nine</h6>") == "Eight\nNine")
    }

    @Test("Other tags are dropped without a space, as the spec reads")
    func otherTags() {
        #expect(Self.plain("<p>North<span>vale</span> <a href=\"#x\">Instruments</a></p>") == "Northvale Instruments")
    }

    @Test("The end of a cell is a space, the end of a row a line break")
    func cells() {
        let html = "<table><tr><td>Item 1.</td><td>Business</td><td>3</td></tr>"
            + "<tr><th>Item 1A.</th><th>Risk Factors</th><th>12</th></tr></table>"
        #expect(Self.plain(html) == "Item 1. Business 3\nItem 1A. Risk Factors 12")
    }

    @Test("Named, decimal and hexadecimal entities are decoded, &nbsp; included")
    func entities() {
        let html = "<p>R&amp;D &lt;5&gt; &quot;Northvale&quot; it&#39;s &#8217; &#x2019; &rsquo; &mdash; &#151; &eacute;"
            + " a&nbsp;b &#160;&#xA0; c &#x1F600;</p>"
        #expect(Self.plain(html) == "R&D <5> \"Northvale\" it's \u{2019} \u{2019} \u{2019} \u{2014} \u{2014} \u{E9} a b c \u{1F600}")
    }

    @Test("Unknown entities and bare ampersands stay as they are")
    func literalAmpersands() {
        #expect(Self.plain("<p>Fish &chips; AT&T &#xZZ; &#; &</p>") == "Fish &chips; AT&T &#xZZ; &#; &")
        #expect(Self.plain("<p>5 < 6 and 7 <= 8</p>") == "5 < 6 and 7 <= 8")
    }

    @Test("A no-break space counts as white space, raw or from an entity")
    func noBreakSpace() {
        let text = Self.plain("<p>Item&nbsp;1.\u{00A0}\u{00A0}Business&#160;</p>")
        #expect(text == "Item 1. Business")
        #expect(SectionLength.wordCount(text) == 3)
    }

    @Test("script, style and ix:header are dropped with their content, and so are comments")
    func droppedElements() {
        let html = """
        <html><head><style type="text/css">p { margin: 0 } .x > .y { }</style>\
        <script>var a = "<p>Item 1. Business</p>";</script></head>
        <body><div style="display:none"><ix:header><ix:hidden><ix:nonNumeric name="dei:EntityRegistrantName" \
        contextRef="c-1">Northvale Instruments, Inc.</ix:nonNumeric></ix:hidden><ix:resources><xbrli:context id="c-1">\
        </xbrli:context></ix:resources></ix:header></div>
        <!-- Item 1. Business, in a comment --><p>Visible text.</p>
        <SCRIPT type="text/javascript">hidden();</SCRIPT><IX:HEADER>hidden</IX:HEADER><p>Also visible.</p></body></html>
        """
        #expect(Self.plain(html) == "Visible text.\nAlso visible.")
    }

    @Test("A > inside a quoted attribute does not end the tag")
    func quotedAttributes() {
        #expect(Self.plain("<p><span title=\"a > b\" data-x='c>d'>Kept</span></p>") == "Kept")
        #expect(Self.plain("<p><span title = \"a > b\">Kept</span></p>") == "Kept")
    }

    @Test("A quote that does not open an attribute value, or is never closed, is a plain character")
    func strayQuotes() {
        // The apostrophe in alt=Don't does not open a value, so the one in "it's" closes nothing.
        #expect(Self.plain("<p><img alt=Don't>Kept, it's here.</p>") == "Kept, it's here.")
        #expect(Self.plain("<p><span title='open>Kept</span> and kept.</p>") == "Kept and kept.")
        #expect(Self.plain("<p><span title=\"open>Kept</span> and kept.</p>") == "Kept and kept.")
    }

    @Test("Invalid UTF-8 bytes are read as Windows-1252; valid UTF-8 is kept")
    func encodings() {
        var data = Data("<p>".utf8)
        data.append(contentsOf: [0x93])
        data.append(contentsOf: Array("Quoted".utf8))
        data.append(contentsOf: [0x94, 0x20])
        data.append(contentsOf: Array("caf".utf8))
        data.append(contentsOf: [0xE9, 0x20])
        data.append(contentsOf: Array("caf\u{E9} na\u{EF}ve</p>".utf8))
        #expect(FilingText.plainText(fromHTML: data) == "\u{201C}Quoted\u{201D} caf\u{E9} caf\u{E9} na\u{EF}ve")
    }

    @Test("Control characters are dropped: raw, from an entity, or a Windows-1252 byte with no character")
    func controlCharacters() {
        var data = Data("<p>Sen".utf8)
        data.append(contentsOf: [0x81, 0x01])                 // an undefined Windows-1252 byte, a C0 control
        data.append(contentsOf: Array("sors\u{0090}&#129;&#x8D;&#127; ship&#133;</p>".utf8))
        #expect(FilingText.plainText(fromHTML: data) == "Sensors ship\u{2026}")
    }

    @Test("The made-up filing reads as expected around Item 1")
    func filingFixture() throws {
        let text = FilingText.plainText(fromHTML: try RepoFiles.fixture("Text-filing.html"))
        let lines = text.components(separatedBy: "\n")
        #expect(lines.contains("Item 1. Business 3"))         // the table of contents row
        #expect(lines.contains("Item 1. Business"))           // the heading split across source lines
        #expect(lines.contains("Industrial Sensors $2,694.4"))
        #expect(lines.contains("UNITED STATES"))
        #expect(!text.contains("dei:"))
        #expect(!text.contains("font-family"))
        #expect(!text.contains("var note"))
        #expect(!text.contains("&#"))
        #expect(lines.allSatisfy { !$0.isEmpty && $0 == $0.trimmingCharacters(in: .whitespaces) && !$0.contains("  ") })
    }

    @Test("A made-up 6 MB filing is read in under 3 seconds")
    func sixMegabytes() {
        let chunk = """
        <div style="margin-top:6pt;text-align:justify"><span style="color:#000000;font-family:'Times New Roman',serif;\
        font-size:10pt;font-weight:400;line-height:120%">Northvale Instruments designs precision sensors&#160;for \
        factories &amp; laboratories, and sells them in 40 countries.</span></div>
        <table style="border-collapse:collapse;width:100%"><tr><td style="padding:2px 1pt"><span>Revenue</span></td>\
        <td style="padding:2px 1pt;text-align:right"><span>$<ix:nonFraction unitRef="usd" contextRef="c-1" \
        decimals="-6" name="us-gaap:Revenues" format="ixt:num-dot-decimal" scale="6">4,210</ix:nonFraction></span>\
        </td></tr></table>

        """
        var html = "<html><body><div style=\"display:none\"><ix:header><ix:hidden>secret</ix:hidden></ix:header></div>"
        html.reserveCapacity(6_200_000)
        var chunks = 0
        while html.utf8.count < 6_000_000 {
            html += chunk
            chunks += 1
        }
        html += "</body></html>"
        let data = Data(html.utf8)
        #expect(data.count >= 6_000_000)

        var text = ""
        let elapsed = ContinuousClock().measure { text = FilingText.plainText(fromHTML: data) }
        #expect(elapsed < .seconds(3), "took \(elapsed)")

        let lines = text.components(separatedBy: "\n")
        #expect(lines.count == 2 * chunks)
        #expect(lines.first == "Northvale Instruments designs precision sensors for factories & laboratories, and sells them in 40 countries.")
        #expect(lines.dropFirst().first == "Revenue $4,210")
        #expect(!text.contains("secret"))
    }
}
