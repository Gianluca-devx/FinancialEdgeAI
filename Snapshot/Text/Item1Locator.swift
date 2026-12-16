//
//  Item1Locator.swift
//  Snapshot
//
//  Finds the body of Item 1 (Business) in a filing's plain text (spec Logic).
//

import Foundation

/// Finds the body of Item 1 (Business) in the plain text of a 10-K (`FilingText`), line by line.
///
/// - A heading is a line that matches `headingPattern`, or a line that matches `itemOnePattern` followed by a line that
///   starts with `businessLinePattern` (the table of contents often splits "Item 1." and "Business").
/// - Each heading's section runs from the line after it to the next line matching `endPattern`; a combined "Items 1 and
///   2" heading runs to `combinedEndPattern`. The longest section wins and must have at least 150 words (the table of
///   contents gives a short one).
/// - Only when no heading gives 150 words, the fallback for filings with a cross-reference index: the first standalone
///   `fallbackPattern` line that a line of more than 25 words follows within 3 lines, to the next such line or to
///   `fallbackEndPattern`, also at least 150 words.
/// - The result is the body without its heading line, one paragraph per line, cut at a sentence end to at most 1,500
///   words. Words are counted by `SectionLength.wordCount`.
nonisolated enum Item1Locator {
    static let minimumWords = 150
    static let maximumWords = 1_500

    // The patterns, as the spec writes them; each is matched against one trimmed line, ignoring case.
    static let headingPattern =
        #"^items?\s*1\s*[.:]?(\s*(and|&)\s*2\s*)?[\s.:\-–—]*(description\s+of\s+(the\s+)?)?(our\s+)?business\b"#
    static let itemOnePattern = #"^items?\s*1\s*[.:]?(\s*(and|&)\s*2)?\s*[.:]?$"#
    static let businessLinePattern = #"^(description of (the )?)?(our )?business"#
    static let endPattern = #"^items?\s*(1a|1b|1c|2|3)\b"#
    static let combinedEndPattern = #"^items?\s*(1a|1b|1c|3)\b"#
    static let fallbackPattern = #"^(business|business overview|our business)\.?$"#
    static let fallbackEndPattern = #"^items?\s*(1a|1b|1c|2|3|7)\b"#

    /// The line after a fallback heading, or one of the two after it, must have more than this many words.
    static let fallbackParagraphWords = 25
    static let fallbackLookahead = 3

    /// Nil when no section of at least 150 words is found.
    static func businessText(in text: String) -> BusinessText? {
        let document = Document(text: text)
        if let section = document.longestHeadingSection(), section.words >= minimumWords {
            return document.result(section, foundBy: .heading)
        }
        if let section = document.fallbackSection(), section.words >= minimumWords {
            return document.result(section, foundBy: .fallback)
        }
        return nil
    }

    /// Whether a single line is an Item 1 heading, and whether it is a combined "Items 1 and 2" one (for tests).
    static func heading(in line: String) -> (isHeading: Bool, combined: Bool) {
        let patterns = Patterns()
        guard let match = patterns.heading.firstMatch(in: line) else { return (false, false) }
        return (true, match.range(at: 1).location != NSNotFound)
    }
}

// MARK: - The patterns

private nonisolated struct Patterns {
    let heading = LineRegex(Item1Locator.headingPattern)
    let itemOne = LineRegex(Item1Locator.itemOnePattern)
    let businessLine = LineRegex(Item1Locator.businessLinePattern)
    let end = LineRegex(Item1Locator.endPattern)
    let combinedEnd = LineRegex(Item1Locator.combinedEndPattern)
    let fallback = LineRegex(Item1Locator.fallbackPattern)
    let fallbackEnd = LineRegex(Item1Locator.fallbackEndPattern)
}

/// A case-insensitive regular expression matched against one whole line.
private nonisolated struct LineRegex {
    private let regex: NSRegularExpression

    init(_ pattern: String) {
        // The patterns are constants of this file: a bad one is a programming error, caught by the tests.
        regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    func firstMatch(in line: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: line, options: [], range: NSRange(line.startIndex..<line.endIndex, in: line))
    }

    func matches(_ line: String) -> Bool { firstMatch(in: line) != nil }
}

// MARK: - The document

private nonisolated struct Section {
    /// The body lines, without the heading.
    let lines: Range<Int>
    let words: Int
}

private nonisolated struct Document {
    let lines: [String]
    private let patterns = Patterns()
    /// The words of each line, counted once when first needed.
    private let wordCounts: WordCounts

    init(text: String) {
        lines = text.utf8
            .split(separator: 0x0A)
            .map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        wordCounts = WordCounts(lines: lines)
    }

    /// The first letter of the line, folded to lower case, when it is ASCII.
    private func firstLetter(_ index: Int) -> UInt8? {
        lines[index].utf8.first.map { $0 | 0x20 }
    }

    private func startsWithI(_ index: Int) -> Bool { firstLetter(index) == 0x69 }

    private func words(in range: Range<Int>) -> Int {
        range.reduce(0) { $0 + wordCounts[$1] }
    }

    // MARK: Headings

    func longestHeadingSection() -> Section? {
        var best: Section?
        for index in lines.indices where startsWithI(index) {
            let bodyStart: Int
            let combined: Bool
            if let match = patterns.heading.firstMatch(in: lines[index]) {
                bodyStart = index + 1
                combined = match.range(at: 1).location != NSNotFound
            } else if index + 1 < lines.count, let match = patterns.itemOne.firstMatch(in: lines[index]),
                      patterns.businessLine.matches(lines[index + 1]) {
                bodyStart = index + 2
                combined = match.range(at: 1).location != NSNotFound
            } else {
                continue
            }
            let endRegex = combined ? patterns.combinedEnd : patterns.end
            var end = bodyStart
            while end < lines.count, !(startsWithI(end) && endRegex.matches(lines[end])) { end += 1 }
            let section = Section(lines: bodyStart..<end, words: words(in: bodyStart..<end))
            if section.words > (best?.words ?? -1) { best = section }   // on a tie, the first one
        }
        return best
    }

    // MARK: The fallback

    /// A standalone "Business" line that a long paragraph follows within three lines.
    private func isFallbackHeading(_ index: Int) -> Bool {
        let letter = firstLetter(index)
        guard letter == 0x62 || letter == 0x6F, patterns.fallback.matches(lines[index]) else { return false }
        let last = min(index + Item1Locator.fallbackLookahead, lines.count - 1)
        guard index < last else { return false }
        return (index + 1...last).contains { wordCounts[$0] > Item1Locator.fallbackParagraphWords }
    }

    func fallbackSection() -> Section? {
        guard let heading = lines.indices.first(where: isFallbackHeading) else { return nil }
        var end = heading + 1
        while end < lines.count,
              !isFallbackHeading(end), !(startsWithI(end) && patterns.fallbackEnd.matches(lines[end])) {
            end += 1
        }
        return Section(lines: heading + 1..<end, words: words(in: heading + 1..<end))
    }

    // MARK: The result

    func result(_ section: Section, foundBy: BusinessText.FoundBy) -> BusinessText {
        let body = lines[section.lines].joined(separator: "\n")
        let cut = SentenceCut.opening(of: body, maxWords: Item1Locator.maximumWords)
        return BusinessText(text: cut.text, words: SectionLength.wordCount(cut.text), truncated: cut.wasCut,
                            foundBy: foundBy)
    }
}

/// The word count of each line, computed at most once (a long filing has thousands of lines, few of them read).
private nonisolated final class WordCounts {
    private let lines: [String]
    private var counts: [Int]

    init(lines: [String]) {
        self.lines = lines
        counts = Array(repeating: -1, count: lines.count)
    }

    subscript(index: Int) -> Int {
        if counts[index] < 0 { counts[index] = SectionLength.wordCount(lines[index]) }
        return counts[index]
    }
}
