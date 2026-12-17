//
//  TextSamplesTests.swift
//  SnapshotTests
//
//  Made-up text for the Text tests (a fictional company), with exact word counts, and the checks of those counts.
//

import Foundation
@testable import Snapshot
import Testing

/// Sentences and paragraphs about the fictional Northvale Instruments. No word starts a heading ("Item", "Business"),
/// and none matches the boilerplate of `OpeningLines`.
nonisolated enum TextSamples {
    static let openers = ["Northvale", "Customers", "Engineers", "Plants", "Teams", "Laboratories", "Distributors",
                          "Hospitals"]
    static let words = ["design", "precision", "sensors", "for", "factories", "and", "research", "groups", "across",
                        "several", "regions", "with", "careful", "service", "plus", "steady", "support", "from",
                        "trained", "staff", "in", "modern", "plants", "using", "calibrated", "tools"]

    /// One sentence of exactly `count` words, ending with a period.
    static func sentence(_ count: Int, seed: Int = 0) -> String {
        precondition(count >= 1)
        var parts = [openers[seed % openers.count]]
        for index in 1..<max(count, 1) { parts.append(words[(seed * 5 + index * 7) % words.count]) }
        return parts.joined(separator: " ") + "."
    }

    /// Sentences of the given word counts, joined into one paragraph.
    static func paragraph(_ counts: [Int], seed: Int = 0) -> String {
        counts.enumerated().map { sentence($0.element, seed: seed + $0.offset) }.joined(separator: " ")
    }

    /// Paragraphs (one per line) with exactly `totalWords` words: sentences of `sentenceWords` words, five per paragraph,
    /// and a shorter last sentence for the remainder.
    static func body(_ totalWords: Int, sentenceWords: Int = 10, seed: Int = 0) -> [String] {
        var counts = Array(repeating: sentenceWords, count: totalWords / sentenceWords)
        if totalWords % sentenceWords > 0 { counts.append(totalWords % sentenceWords) }
        return stride(from: 0, to: counts.count, by: 5).map { start in
            paragraph(Array(counts[start..<min(start + 5, counts.count)]), seed: seed + start)
        }
    }

    static func lines(_ parts: [String]...) -> String {
        parts.flatMap { $0 }.joined(separator: "\n")
    }

    static func business(_ lines: [String], foundBy: BusinessText.FoundBy = .heading) -> BusinessText {
        let text = lines.joined(separator: "\n")
        return BusinessText(text: text, words: SectionLength.wordCount(text), truncated: false, foundBy: foundBy)
    }
}

@Suite("Text samples")
struct TextSamplesTests {
    @Test("A sample sentence has the words asked for", arguments: [1, 7, 10, 25, 61])
    func sentence(count: Int) {
        let sentence = TextSamples.sentence(count, seed: count)
        #expect(SectionLength.wordCount(sentence) == count)
        #expect(sentence.hasSuffix("."))
    }

    @Test("A sample body has the words asked for", arguments: [149, 150, 300, 1_500, 2_000])
    func body(total: Int) {
        #expect(SectionLength.wordCount(TextSamples.body(total).joined(separator: "\n")) == total)
        #expect(SectionLength.wordCount(TextSamples.body(total, sentenceWords: 7).joined(separator: "\n")) == total)
    }
}
