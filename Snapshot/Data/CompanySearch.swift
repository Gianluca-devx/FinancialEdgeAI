//
//  CompanySearch.swift
//  Snapshot
//
//  Search over the company list by ticker or name (spec Logic). The keys are normalised once, when the index is
//  built; a search only normalises the query.
//

import Foundation

/// The company list with its search keys, built once by `CompanySearch.index(_:)`.
nonisolated struct SearchIndex: Sendable {

    nonisolated struct Entry: Sendable {
        let listing: CompanyListing
        /// Every ticker, normalised (letters and digits only).
        let tickers: [String]
        /// The name, normalised (words separated by single spaces).
        let name: String
        /// The normalised name with its spaces removed, for "name contains".
        let compactName: String
    }

    let entries: [Entry]

    var count: Int { entries.count }
}

nonisolated enum CompanySearch {

    /// The most results a search returns.
    static let maximumResults = 50

    /// How well a row matches, best first. A row is ranked by its best match.
    nonisolated enum Rank: Int, Comparable, Sendable {
        case exactTicker, tickerPrefix, namePrefix, nameWordPrefix, nameContains

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    static func index(_ listings: [CompanyListing]) -> SearchIndex {
        SearchIndex(entries: listings.map { listing in
            let name = normalize(listing.name)
            return SearchIndex.Entry(listing: listing,
                                     tickers: listing.tickers.map { compact(normalize($0)) }.filter { !$0.isEmpty },
                                     name: name,
                                     compactName: compact(name))
        })
    }

    /// The rows matching the query, best rank first, ties broken by name; at most `limit`, and never more than 50.
    /// An empty query (after normalising) gives no rows.
    static func results(for query: String, in index: SearchIndex, limit: Int = maximumResults) -> [CompanyListing] {
        let count = min(max(limit, 0), maximumResults)
        let words = normalize(query)
        let letters = compact(words)
        guard count > 0, !letters.isEmpty else { return [] }

        var matches: [(rank: Rank, entry: SearchIndex.Entry)] = []
        for entry in index.entries {
            if let rank = rank(of: entry, words: words, letters: letters) { matches.append((rank, entry)) }
        }
        matches.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.entry.name != b.entry.name { return a.entry.name < b.entry.name }
            return a.entry.listing.cik < b.entry.listing.cik
        }
        return matches.prefix(count).map(\.entry.listing)
    }

    /// The best rank of a row for a normalised query (`words`, and `letters` with its spaces removed); nil for none.
    static func rank(of entry: SearchIndex.Entry, words: String, letters: String) -> Rank? {
        if entry.tickers.contains(letters) { return .exactTicker }
        if entry.tickers.contains(where: { $0.hasPrefix(letters) }) { return .tickerPrefix }
        if entry.name.hasPrefix(words) { return .namePrefix }
        if entry.name.contains(" " + words) { return .nameWordPrefix }
        if entry.compactName.contains(letters) { return .nameContains }
        return nil
    }

    /// Case, diacritics and width folded; letters, digits and single spaces kept; other characters removed
    /// ("Élan Rivière, Inc." → "elan riviere inc", "BRK.B" → "brkb").
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var scalars = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if pendingSpace, !scalars.isEmpty { scalars.append(" ") }
                pendingSpace = false
                scalars.append(scalar)
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                pendingSpace = true
            }
        }
        return String(scalars)
    }

    private static func compact(_ normalized: String) -> String {
        normalized.replacingOccurrences(of: " ", with: "")
    }
}
