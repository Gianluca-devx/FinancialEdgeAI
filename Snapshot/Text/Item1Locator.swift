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
/// - Only when no heading gives 150 words, the fallback for filings with a cross-reference index: each standalone
///   `fallbackPattern` line that a line of more than 25 words follows within 3 lines, in document order; its section
///   runs to the next such line or to `fallbackEndPattern`, and the first section with at least 150 words wins
///   (Amendment 1: a running page header "Business" right above the section's own "Business" heading gives an empty
///   first section).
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
        // The headings, in order: the first body line of each, and whether it is a combined "Items 1 and 2" one.
        var headings: [(bodyStart: Int, combined: Bool)] = []
        for index in lines.indices where startsWithI(index) {
            if let match = patterns.heading.firstMatch(in: lines[index]) {
                headings.append((index + 1, match.range(at: 1).location != NSNotFound))
            } else if index + 1 < lines.count, let match = patterns.itemOne.firstMatch(in: lines[index]),
                      patterns.businessLine.matches(lines[index + 1]) {
                headings.append((index + 2, match.range(at: 1).location != NSNotFound))
            }
        }
        guard let first = headings.map(\.bodyStart).min() else { return nil }

        // One backward pass finds, for each line from the first body line on, the next line that ends a section (the
        // combined end lines are a subset of the others), and the words are summed once: a heading repeated on every
        // page costs no more than one, where a scan per heading would be quadratic.
        let span = lines.count - first
        var plainEnd = Array(repeating: lines.count, count: span + 1)
        var combinedEnd = plainEnd
        for offset in stride(from: span - 1, through: 0, by: -1) {
            let index = first + offset
            plainEnd[offset] = plainEnd[offset + 1]
            combinedEnd[offset] = combinedEnd[offset + 1]
            guard startsWithI(index), patterns.end.matches(lines[index]) else { continue }
            plainEnd[offset] = index
            if patterns.combinedEnd.matches(lines[index]) { combinedEnd[offset] = index }
        }
        let sections = headings.map { heading in
            let end = (heading.combined ? combinedEnd : plainEnd)[heading.bodyStart - first]
            return heading.bodyStart..<end
        }
        let last = sections.map(\.upperBound).max() ?? first
        var wordsBefore = [0]   // wordsBefore[k]: the words of the lines first..<first + k
        wordsBefore.reserveCapacity(last - first + 1)
        for index in first..<last { wordsBefore.append(wordsBefore[wordsBefore.count - 1] + wordCounts[index]) }

        var best: Section?
        for range in sections {
            let words = wordsBefore[range.upperBound - first] - wordsBefore[range.lowerBound - first]
            if words > (best?.words ?? -1) { best = Section(lines: range, words: words) }   // on a tie, the first one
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

    /// Each fallback heading in document order; the first whose section has at least 150 words wins. The sections do
    /// not overlap (each ends at the next heading at the latest), so the scan is linear.
    func fallbackSection() -> Section? {
        var start = 0
        while let heading = lines.indices[start...].first(where: isFallbackHeading) {
            var end = heading + 1
            while end < lines.count,
                  !isFallbackHeading(end), !(startsWithI(end) && patterns.fallbackEnd.matches(lines[end])) {
                end += 1
            }
            let section = Section(lines: heading + 1..<end, words: words(in: heading + 1..<end))
            if section.words >= Item1Locator.minimumWords { return section }
            start = end   // no fallback heading lies between this heading and its end
        }
        return nil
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
