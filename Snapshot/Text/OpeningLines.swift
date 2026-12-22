//
//  OpeningLines.swift
//  Snapshot
//
//  The no-AI fallback: the first full sentences of the company's own description (spec Logic).
//

import Foundation
import NaturalLanguage

/// The opening sentences of Item 1, shown in "In short" when Apple Intelligence is not available (spec D5 rule 6).
///
/// A paragraph is a line of the business text. In order:
/// 1. heading-like lines are skipped: 8 words or fewer (with or without a final period), or starting with `(a)`, `A.` or
///    `1.`;
/// 2. whole paragraphs whose first sentence matches `boilerplatePattern` (ignoring case) are skipped;
/// 3. from the first remaining paragraph, its full sentences (`NLTokenizer`) up to 60 words are kept;
/// 4. nil when that paragraph's first sentence is over 60 words, or when nothing remains.
nonisolated enum OpeningLines {
    static let maximumWords = 60
    static let headingWords = 8
    static let headingMarkers = ["(a)", "A.", "1."]
    static let boilerplatePattern = #"forward-looking|references (in|to) |refers? to|as used in|unless the context|"#
        + #"incorporated (herein )?by reference|this (annual )?report (on form 10-k )?contains"#

    /// At most 60 words of full sentences, skipping headings and boilerplate; nil when there are none.
    static func text(from business: BusinessText) -> String? {
        // The pattern is a constant of this file: a bad one is a programming error, caught by the tests.
        let boilerplate = try! NSRegularExpression(pattern: boilerplatePattern, options: [.caseInsensitive])
        let paragraphs = business.text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        for paragraph in paragraphs {
            if isHeadingLike(paragraph) { continue }
            let sentences = sentenceEnds(in: paragraph)
            let first = String(paragraph[..<(sentences.first ?? paragraph.endIndex)])
            if boilerplate.firstMatch(in: first, range: NSRange(first.startIndex..<first.endIndex, in: first)) != nil {
                continue
            }
            return fullSentences(of: paragraph, ends: sentences)
        }
        return nil
    }

    static func isHeadingLike(_ line: String) -> Bool {
        SectionLength.wordCount(line) <= headingWords || headingMarkers.contains { line.hasPrefix($0) }
    }

    /// The longest opening of the paragraph that ends with a full sentence and has at most 60 words.
    private static func fullSentences(of paragraph: String, ends: [String.Index]) -> String? {
        var best: Substring?
        for end in ends {
            let opening = paragraph[..<end]
            if SectionLength.wordCount(opening) > maximumWords { break }
            if SectionLength.endsWithFullSentence(opening) { best = opening }
        }
        return best.map(String.init)
    }

    /// Where each sentence of the paragraph ends, white space after it excluded.
    private static func sentenceEnds(in paragraph: String) -> [String.Index] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraph
        return tokenizer.tokens(for: paragraph.startIndex..<paragraph.endIndex).map { range in
            var end = range.upperBound
            while end > paragraph.startIndex, paragraph[paragraph.index(before: end)].isWhitespace {
                end = paragraph.index(before: end)
            }
            return end
        }
    }
}
