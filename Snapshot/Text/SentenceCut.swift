//
//  SentenceCut.swift
//  Snapshot
//
//  Cuts a text at a sentence end to a number of words: the 1,500-word input of D5 rule 1, and the retry with half the
//  words of D5 rule 5.
//

import Foundation
import NaturalLanguage

nonisolated enum SentenceCut {
    nonisolated struct Result: Equatable, Sendable {
        /// The trimmed text, or its opening when it was cut.
        let text: String
        /// The text had more than `maxWords` words.
        let wasCut: Bool
    }

    /// The text after the cut point is read too, so the tokenizer sees what follows the last sentence it may keep.
    private static let contextWords = 200

    /// The trimmed `text` when it has at most `maxWords` words (as `SectionLength.wordCount` counts them); otherwise its
    /// longest opening that fits and ends where `NLTokenizer` ends a sentence.
    ///
    /// The opening prefers a sentence that ends with ".", "!" or "?" (`SectionLength.endsWithFullSentence`). With none, it
    /// ends at the tokenizer's last boundary that fits (a heading line, say); with no boundary at all, after the
    /// `maxWords`-th word.
    static func opening(of text: String, maxWords: Int) -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = max(0, maxWords)
        guard startOfWord(limit + 1, in: trimmed) != nil else { return Result(text: trimmed, wasCut: false) }
        // Only the opening and some context after it are tokenized: the section can be far longer than the limit.
        let windowEnd = startOfWord(limit + 1 + contextWords, in: trimmed) ?? trimmed.endIndex
        let window = String(trimmed[..<windowEnd])
        let end = startOfWord(limit + 1, in: window) ?? window.endIndex   // the cut-off, in the window's indices

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = window
        var lastFull: String.Index?
        var lastAny: String.Index?
        for range in tokenizer.tokens(for: window.startIndex..<window.endIndex) {
            let sentenceEnd = trimmedEnd(of: window, before: range.upperBound)
            if sentenceEnd > end { break }
            guard sentenceEnd > window.startIndex else { continue }
            lastAny = sentenceEnd
            if SectionLength.endsWithFullSentence(window[..<sentenceEnd]) { lastFull = sentenceEnd }
        }
        let cut = lastFull ?? lastAny ?? trimmedEnd(of: window, before: end)
        return Result(text: String(window[..<cut]), wasCut: true)
    }

    /// The index of the first character of the `number`-th word (1-based), or nil when there are fewer words.
    static func startOfWord(_ number: Int, in text: String) -> String.Index? {
        guard number > 0 else { return text.startIndex }
        var words = 0
        var inWord = false
        var index = text.startIndex
        while index < text.endIndex {
            let isSpace = text[index].isWhitespace
            if !isSpace && !inWord {
                words += 1
                if words == number { return index }
            }
            inWord = !isSpace
            index = text.index(after: index)
        }
        return nil
    }

    /// `index`, moved back over white space.
    private static func trimmedEnd(of text: String, before index: String.Index) -> String.Index {
        var end = index
        while end > text.startIndex {
            let previous = text.index(before: end)
            guard text[previous].isWhitespace else { break }
            end = previous
        }
        return end
    }
}
