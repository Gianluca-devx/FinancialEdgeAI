//
//  SnapshotBuilder.swift
//  Snapshot
//
//  The steps of opening a company (spec Logic > SnapshotBuilder): the numbers from the submissions and company facts,
//  the business text from the annual report's document, and the two texts. Every fetch and every parse runs here, off
//  the main actor: each method is `@concurrent`, so it runs on the global concurrent executor even when the main actor
//  calls it.
//

import Foundation

/// Builds a company's snapshot from the SEC's files. Throws `BuildError`; a cancellation (`CancellationError` or
/// `URLError.cancelled`) is rethrown as it is, never wrapped, and a task cancelled during a request stops with
/// `CancellationError` when the request returned data or failed with any other error.
nonisolated struct SnapshotBuilder: SnapshotBuilding {
    private let client: any SECFetching
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - client: the app's one SEC client (a fake in tests).
    ///   - now: the clock of `savedAt`.
    init(client: any SECFetching, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.now = now
    }

    // MARK: - SnapshotBuilding

    /// The submissions, then the company facts: a snapshot whose business text and texts are nil.
    ///
    /// The checks, in order:
    /// - a fund → `.unsupportedFiler`;
    /// - no 10-K family form and a foreign annual form → `.foreignFiler(form)`;
    /// - no 10-K family form → `.noAnnualReport`;
    /// - the facts file missing (404) → `.numbersNotReady`;
    /// - no `us-gaap` facts → `.numbersNotReady` when the filing is not in XBRL, `.unsupportedFiler` otherwise;
    /// - no `us-gaap` entry from the latest 10-K → `.numbersNotReady`.
    @concurrent
    func numbers(for listing: CompanyListing) async throws -> CompanySnapshot {
        try await numbers(for: listing, progress: { _ in })
    }

    /// The same, telling `progress` `.readingNumbers` once the annual report is found, before the facts are fetched.
    /// A filer that stops at the submissions (a fund, a foreign filer, no annual report) reports nothing.
    @concurrent
    func numbers(for listing: CompanyListing,
                 progress: @escaping @Sendable (LoadStage) async -> Void) async throws -> CompanySnapshot {
        let submissions = try await fetch(SECEndpoints.submissions(cik: listing.cik))
        let profile = try parsed { try SubmissionsParser.parse(submissions) }

        if profile.isFund { throw BuildError.unsupportedFiler }
        guard let filing = profile.latestAnnual else {
            if let form = profile.foreignAnnualForm { throw BuildError.foreignFiler(form) }
            throw BuildError.noAnnualReport
        }

        await progress(.readingNumbers)
        let factsData = try await fetch(SECEndpoints.companyFacts(cik: listing.cik), notFound: .numbersNotReady)
        let facts = try parsed { try CompanyFactsParser.parse(factsData) }

        if facts.usGaap.isEmpty {
            throw filing.isXBRL ? BuildError.unsupportedFiler : BuildError.numbersNotReady
        }
        guard Self.hasEntry(from: filing.accession, in: facts) else { throw BuildError.numbersNotReady }

        let report = MetricEngine.report(facts: facts, filing: filing)
        return CompanySnapshot(
            schemaVersion: CompanySnapshot.currentSchemaVersion,
            cik: listing.cik,
            name: Self.nonEmpty(profile.name) ?? Self.nonEmpty(listing.name) ?? listing.name,
            tickers: listing.tickers.isEmpty ? profile.tickers : listing.tickers,
            exchange: listing.exchange.flatMap(Self.nonEmpty) ?? profile.exchanges.first.flatMap(Self.nonEmpty),
            industry: profile.industry,
            fiscalYear: report.fiscalYear,
            filing: filing,
            metrics: report.metrics,
            businessText: nil,
            texts: .pending,
            savedAt: Self.wholeSeconds(now()))
    }

    /// The annual report's primary document, as plain text, then the body of its Item 1. Nil when Item 1 is not
    /// found, or when the submissions file named no primary document (nothing is fetched then).
    @concurrent
    func businessText(for snapshot: CompanySnapshot) async throws -> BusinessText? {
        let filing = snapshot.filing
        guard !filing.primaryDocument.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let html = try await fetch(SECEndpoints.document(cik: snapshot.cik, accession: filing.accession,
                                                         primaryDocument: filing.primaryDocument))
        let text = FilingText.plainText(fromHTML: html)
        return Item1Locator.businessText(in: text)
    }

    /// The two texts, by spec D5 (`SectionsComposer`). It never throws.
    @concurrent
    func texts(from business: BusinessText?, writer: any SectionWriter) async -> CompanyTexts {
        await SectionsComposer.compose(business: business, writer: writer)
    }

    /// The texts of `sections` only, by spec D5 (`SectionsComposer`): Apple's model is asked for no other.
    @concurrent
    func texts(from business: BusinessText?, writer: any SectionWriter,
               sections: Set<SectionLength.Section>) async -> CompanyTexts {
        await SectionsComposer.compose(business: business, writer: writer, sections: sections)
    }

    // MARK: - Errors

    /// One SEC request. A cancellation is rethrown as it is; `SECError.notFound` becomes `notFound` when one is given;
    /// any other error becomes `BuildError.network`. A cancelled task stops here with `CancellationError` even when the
    /// data came back, so a cancelled build never parses a large file, and even when the request failed another way
    /// (a 503 that arrived as the task was cancelled), so a cancelled build never reports a network error.
    private func fetch(_ url: URL, notFound: BuildError? = nil) async throws -> Data {
        let data: Data
        do {
            data = try await client.data(from: url)
        } catch {
            let mapped = Self.buildError(from: error, notFound: notFound)
            if mapped is BuildError { try Task.checkCancellation() }
            throw mapped
        }
        try Task.checkCancellation()
        return data
    }

    /// A parse: any failure is bad data (`SECError.badData` from the parsers).
    private func parsed<T>(_ parse: () throws -> T) throws -> T {
        do {
            return try parse()
        } catch {
            throw BuildError.network(.badData)
        }
    }

    /// The error a failed request throws:
    /// - `CancellationError` and `URLError.cancelled`: as they are;
    /// - `SECError.notFound` with a `notFound` error given: that error;
    /// - any other `SECError`: `.network` of it;
    /// - any other `URLError` (only a client other than `SECClient` throws one): `.network` of the SEC client's own
    ///   mapping, `.offline` for the offline codes;
    /// - anything else: `.network(.badData)`.
    private static func buildError(from error: any Error, notFound: BuildError?) -> any Error {
        switch error {
        case is CancellationError:
            return error
        case let urlError as URLError:
            if urlError.code == .cancelled { return urlError }
            return BuildError.network(SECClient.mapped(urlError) as? SECError ?? .http(urlError.errorCode))
        case let secError as SECError:
            if secError == .notFound, let notFound { return notFound }
            return BuildError.network(secError)
        default:
            return BuildError.network(.badData)
        }
    }

    // MARK: - Helpers

    /// Whether any `us-gaap` entry, under any tag and unit, carries the accession.
    private static func hasEntry(from accession: String, in facts: CompanyFacts) -> Bool {
        facts.usGaap.values.contains { units in
            units.values.contains { entries in entries.contains { $0.accession == accession } }
        }
    }

    /// The date rounded down to whole seconds since 1970, as the store keeps it.
    private static func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// The string without its surrounding white space; nil when nothing else is left.
    private static func nonEmpty(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
