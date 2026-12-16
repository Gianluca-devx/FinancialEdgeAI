//
//  SectionLength.swift
//  FinancialEdgeAI
//
//  Created by Gianluca Pascarella on 16/12/2026.
//
import Foundation
import NaturalLanguage

/// Shortens a long answer of the overview or business section to its opening full sentences within the word limit
/// (`Specs/product-1-apple-models.md`, Amendment 1).
///
/// - An answer over its word limit (60 words for the overview, 100 for the business, the limits of the format check in
///   `Scripts/sections.py`), or cut by the model's token limit, keeps the **longest run of its opening full sentences**
///   that fits the limit. Sentences are found by Apple's NaturalLanguage tokenizer, which knows abbreviations such as
///   "U.S." and "Inc."; a sentence counts as full when it ends with ".", "!" or "?", optionally followed by a closing
///   quote or bracket.
/// - Every other answer, and "Not stated in the text.", is returned unchanged, byte for byte.
/// - When no full sentence fits, the answer is returned unchanged and marked too long.
///
/// The text is never rewritten: a shortened answer is always an opening of the original (`isValidShortening`). The app
/// uses it and says so on the screen; an evaluation does not (its format check stays strict).
nonisolated enum SectionLength {

    enum Section: String, CaseIterable, Sendable {
        case overview, business

        /// The most words an answer may have (the format check's limit, above what the prompts ask for: 50 and 85).
        var wordLimit: Int {
            switch self {
            case .overview: 60
            case .business: 100
            }
        }
    }

    enum Outcome: Equatable, Sendable {
        /// Within the limit and not cut, or "not stated": the answer as it is.
        case unchanged
        /// The opening full sentences that fit; `droppedWords` is how many words were left out.
        case shortened(droppedWords: Int)
        /// Over the limit (or cut), but no full sentence fits: the answer as it is, which the screen marks.
        case tooLong
    }

    struct Result: Equatable, Sendable {
        let text: String
        let outcome: Outcome
    }

    static let notStated = "Not stated in the text."

    /// The answer as the screen shows it. `wasCut` is true when the model stopped at its token limit.
    static func apply(_ answer: String, section: Section, wasCut: Bool) -> Result {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = section.wordLimit
        let total = wordCount(text)
        if text == notStated || (!wasCut && total <= limit) {
            return Result(text: answer, outcome: .unchanged)
        }
        var best: Substring?
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        for range in tokenizer.tokens(for: text.startIndex..<text.endIndex) {
            let opening = trimmedEnd(text[text.startIndex..<range.upperBound])
            if wordCount(opening) > limit { break }
            if endsWithFullSentence(opening) { best = opening }
        }
        guard let best else { return Result(text: answer, outcome: .tooLong) }
        return Result(text: String(best), outcome: .shortened(droppedWords: total - wordCount(best)))
    }

    /// True when `shortened` is an opening of the trimmed `original` that stops between words, ends with a full
    /// sentence and fits `limit`: what a shortened answer must be, whatever produced it.
    static func isValidShortening(original: String, shortened: String, limit: Int) -> Bool {
        let text = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shortened.isEmpty, text.hasPrefix(shortened) else { return false }
        let rest = text.dropFirst(shortened.count)
        guard rest.isEmpty || rest.first!.isWhitespace else { return false }
        return endsWithFullSentence(Substring(shortened)) && wordCount(shortened) <= limit
    }

    /// Words as the format check counts them: runs of characters between white space.
    static func wordCount<S: StringProtocol>(_ text: S) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    private static let closers: Set<Character> = [")", "]", "\"", "'", "\u{201D}", "\u{2019}", "\u{00BB}"]

    static func endsWithFullSentence(_ text: Substring) -> Bool {
        var end = trimmedEnd(text)
        while let last = end.last, closers.contains(last) { end = end.dropLast() }
        guard let last = end.last else { return false }
        return last == "." || last == "!" || last == "?"
    }

    private static func trimmedEnd(_ text: Substring) -> Substring {
        var end = text
        while let last = end.last, last.isWhitespace { end = end.dropLast() }
        return end
    }
}
