//
//  BuilderSnapshotBuilderTests.swift
//  SnapshotTests
//
//  SnapshotBuilder with a fake SEC client (spec Tests > SnapshotBuilder): every thrown case, the success path, the
//  document path, the texts, cancellation, and the work kept off the main thread. Every company, CIK, accession and
//  number is made up (Northwick Biolabs, Quillon Health, Fjordane Shipping, Tessaly Income Fund, Brindlemoor Freight
//  Systems, and the Data module's Ostrava Mining Trust; CIKs 9,900,107 and 9,900,301 and up, numbers the SEC has not
//  assigned).
//

import Foundation
@testable import Snapshot
import Synchronization
import Testing

// MARK: - Fakes

/// Whether the calling code runs on the main thread. Synchronous, because `Thread.isMainThread` cannot be read
/// directly in an async context in Swift 6.
nonisolated func builderIsMainThread() -> Bool { Thread.isMainThread }

/// Blocks the calling thread until the semaphore is signalled or the time runs out; true when it was signalled.
/// Synchronous, so a main-actor test can hold the main thread with it while the builder runs elsewhere.
nonisolated func builderBlockThread(until semaphore: DispatchSemaphore, seconds: Double) -> Bool {
    semaphore.wait(timeout: .now() + seconds) == .success
}

/// An SEC client with a scripted reply per URL. It records every request and whether it ran on the main thread.
///
/// `data(from:)` is `nonisolated(nonsending)`: it runs on its caller's executor. So the thread it records is the thread
/// of the builder method that called it, which goes on to parse the reply on that same executor.
nonisolated final class BuilderFakeClient: SECFetching {
    nonisolated enum Reply: Sendable {
        case data(Data)
        case failure(any Error)
        /// Waits until the task is cancelled (at most 10 s), then returns the data anyway.
        case dataAfterCancellation(Data)
        /// Cancels the task that made the request (the reply runs in it), then returns the data anyway.
        case cancelTaskThenReturn(Data)
        /// Cancels the task that made the request, then fails with the error, as a request that failed in the same
        /// moment would.
        case cancelTaskThenThrow(any Error)
    }

    nonisolated struct Call: Equatable, Sendable {
        let url: URL
        let onMainThread: Bool
    }

    private nonisolated struct State {
        let replies: [URL: Reply]
        var calls: [Call] = []
    }

    private let state: Mutex<State>

    init(_ replies: [URL: Reply]) {
        state = Mutex(State(replies: replies))
    }

    var calls: [Call] { state.withLock { $0.calls } }
    var urls: [URL] { calls.map(\.url) }

    nonisolated(nonsending) func data(from url: URL) async throws -> Data {
        let onMainThread = builderIsMainThread()
        let reply = state.withLock { state -> Reply? in
            state.calls.append(Call(url: url, onMainThread: onMainThread))
            return state.replies[url]
        }
        switch reply {
        case .data(let data):
            return data
        case .failure(let error):
            throw error
        case .dataAfterCancellation(let data):
            for _ in 0..<2_000 where !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            return data
        case .cancelTaskThenReturn(let data):
            withUnsafeCurrentTask { $0?.cancel() }
            return data
        case .cancelTaskThenThrow(let error):
            withUnsafeCurrentTask { $0?.cancel() }
            throw error
        case nil:
            Issue.record("Unscripted request: \(url.absoluteString)")
            throw SECError.http(599)
        }
    }
}

/// A writer with a fixed availability and one answer per section. It records every call, and whether its
/// availability and its `write` ran on the main thread.
nonisolated final class BuilderProbeWriter: SectionWriter {
    nonisolated struct Call: Equatable, Sendable {
        let section: SectionLength.Section
        let text: String
        let onMainThread: Bool
    }

    private nonisolated struct State {
        var calls: [Call] = []
        var availabilityReads: [Bool] = []
    }

    private let fixedAvailability: WriterAvailability
    private let answers: [SectionLength.Section: String]
    private let state = Mutex(State())

    init(availability: WriterAvailability = .available, answers: [SectionLength.Section: String] = [:]) {
        fixedAvailability = availability
        self.answers = answers
    }

    var calls: [Call] { state.withLock { $0.calls } }
    /// One entry per read of `availability`: whether it was on the main thread.
    var availabilityReads: [Bool] { state.withLock { $0.availabilityReads } }

    var availability: WriterAvailability {
        let onMainThread = builderIsMainThread()
        state.withLock { $0.availabilityReads.append(onMainThread) }
        return fixedAvailability
    }

    nonisolated(nonsending) func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection {
        let onMainThread = builderIsMainThread()
        state.withLock { $0.calls.append(Call(section: section, text: text, onMainThread: onMainThread)) }
        guard let answer = answers[section] else { throw SectionWriterError.other("unscripted section") }
        return RawSection(text: answer, wasCut: false)
    }
}

/// An error no SEC client throws.
nonisolated struct BuilderOddError: Error, Equatable {}

// MARK: - Made-up SEC files

/// Made-up SEC files built in code, in the SEC's formats, for the cases the fixture files do not cover.
nonisolated enum BuilderSEC {
    /// One filing row of `filings.recent`.
    nonisolated struct Row: Sendable {
        let form: String
        let accession: String
        let filed: String
        let report: String
        let document: String
        let isXBRL: Bool

        init(_ form: String, _ accession: String, filed: String, report: String, document: String = "doc.htm",
             isXBRL: Bool = true) {
            self.form = form
            self.accession = accession
            self.filed = filed
            self.report = report
            self.document = document
            self.isXBRL = isXBRL
        }
    }

    static func submissions(cik: Int, name: String, tickers: [String] = [], exchanges: [String] = [],
                            industry: String = "", rows: [Row]) -> Data {
        let flags = rows.map { $0.isXBRL ? 1 : 0 }
        let recent: [String: Any] = [
            "accessionNumber": rows.map(\.accession),
            "filingDate": rows.map(\.filed),
            "reportDate": rows.map(\.report),
            "acceptanceDateTime": rows.map { "\($0.filed)T16:00:00.000Z" },
            "act": rows.map { _ in "34" },
            "form": rows.map(\.form),
            "core_type": rows.map(\.form),
            "size": rows.map { _ in 1_000_000 },
            "isXBRL": flags,
            "isInlineXBRL": flags,
            "primaryDocument": rows.map(\.document),
            "primaryDocDescription": rows.map(\.form),
        ]
        let object: [String: Any] = [
            "cik": SECEndpoints.paddedCIK(cik),
            "entityType": "operating",
            "name": name,
            "tickers": tickers,
            "exchanges": exchanges,
            "sicDescription": industry,
            "fiscalYearEnd": "1231",
            "filings": ["recent": recent, "files": [Any]()],
        ]
        return json(object)
    }

    /// A companyfacts file: `usGaap` is tag -> unit -> entries; nil leaves out the `us-gaap` key.
    static func companyFacts(cik: Int, entityName: String, usGaap: [String: [String: [[String: Any]]]]?) -> Data {
        var facts: [String: Any] = [
            "dei": ["EntityCommonStockSharesOutstanding": [
                "label": "Entity Common Stock, Shares Outstanding",
                "units": ["shares": [entry(end: "2026-01-31", val: 52_000_000, accn: "0000000000-00-000000")]],
            ]],
        ]
        if let usGaap {
            facts["us-gaap"] = usGaap.mapValues { units in ["label": "Made up", "description": "Made up.", "units": units] }
        }
        return json(["cik": cik, "entityName": entityName, "facts": facts])
    }

    /// One fact entry; an instant when `start` is nil.
    static func entry(start: String? = nil, end: String, val: Double, accn: String, fy: Int = 2025,
                      form: String = "10-K", filed: String = "2026-02-20") -> [String: Any] {
        var entry: [String: Any] = ["end": end, "val": val, "accn": accn, "fy": fy, "fp": "FY", "form": form,
                                    "filed": filed]
        if let start { entry["start"] = start }
        return entry
    }

    private static func json(_ object: [String: Any]) -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        } catch {
            Issue.record("Could not build the made-up JSON: \(error)")
            return Data()
        }
    }
}

// MARK: - The made-up companies

/// The companies of these tests and their SEC URLs.
nonisolated enum BuilderCompanies {
    // Northwick Biolabs: the fixture files Builder-submissions.json and Builder-companyfacts.json.
    static let northwick = CompanyListing(cik: 9_900_301, name: "NORTHWICK BIOLABS INC", tickers: ["NWBL"],
                                          exchange: "Nasdaq")
    static let northwickFiling = AnnualFiling(form: "10-K", accession: "0009900301-26-000005",
                                              filingDate: secDay("2026-02-26"), reportDate: secDay("2025-12-31"),
                                              primaryDocument: "nwbl-20251231.htm", isXBRL: true)

    // Quillon Health: built in code.
    static let quillonCIK = 9_900_302
    static let quillon = CompanyListing(cik: quillonCIK, name: "QUILLON HEALTH INC", tickers: ["QLHC"],
                                        exchange: "NYSE")
    static let quillonAccession = "0009900302-26-000004"
    static let quillonOldAccession = "0009900302-25-000003"
    static let quillonDocument = "qlhc-20251231.htm"

    static func submissionsURL(_ cik: Int) -> URL { SECEndpoints.submissions(cik: cik) }
    static func factsURL(_ cik: Int) -> URL { SECEndpoints.companyFacts(cik: cik) }

    static func northwickSubmissions() throws -> Data { try RepoFiles.fixture("Builder-submissions.json") }
    static func northwickFacts() throws -> Data { try RepoFiles.fixture("Builder-companyfacts.json") }

    /// Quillon's submissions: an 8-K, its latest 10-K, a 10-Q and the 10-K of the year before, unless rows are given.
    static func quillonSubmissions(name: String = "Quillon Health, Inc.", tickers: [String] = ["QLHC", "QLHCW"],
                                   exchanges: [String] = ["Nasdaq"], isXBRL: Bool = true,
                                   rows: [BuilderSEC.Row]? = nil) -> Data {
        let standard: [BuilderSEC.Row] = [
            .init("8-K", "0009900302-26-000006", filed: "2026-03-04", report: "2026-03-04", isXBRL: false),
            .init("10-K", quillonAccession, filed: "2026-02-20", report: "2025-12-31", document: quillonDocument,
                  isXBRL: isXBRL),
            .init("10-Q", "0009900302-25-000019", filed: "2025-11-07", report: "2025-09-30"),
            .init("10-K", quillonOldAccession, filed: "2025-02-21", report: "2024-12-31",
                  document: "qlhc-20241231.htm"),
        ]
        return BuilderSEC.submissions(cik: quillonCIK, name: name, tickers: tickers, exchanges: exchanges,
                                      industry: "Services-Health Services", rows: rows ?? standard)
    }

    /// Quillon's revenue for 2024 and 2025 from its latest 10-K.
    static func quillonFacts() -> Data {
        BuilderSEC.companyFacts(cik: quillonCIK, entityName: "Quillon Health, Inc.", usGaap: [
            "Revenues": ["USD": [
                BuilderSEC.entry(start: "2024-01-01", end: "2024-12-31", val: 612_000_000, accn: quillonAccession),
                BuilderSEC.entry(start: "2025-01-01", end: "2025-12-31", val: 655_000_000, accn: quillonAccession),
            ]],
        ])
    }

    /// The replies of a Quillon build that succeeds, with some replaced.
    static func quillonReplies(submissions: BuilderFakeClient.Reply? = nil,
                               facts: BuilderFakeClient.Reply? = nil) -> [URL: BuilderFakeClient.Reply] {
        [submissionsURL(quillonCIK): submissions ?? .data(quillonSubmissions()),
         factsURL(quillonCIK): facts ?? .data(quillonFacts())]
    }

    /// A saved Quillon snapshot, for the document step.
    static func quillonSnapshot(primaryDocument: String = quillonDocument) -> CompanySnapshot {
        CompanySnapshot(
            schemaVersion: CompanySnapshot.currentSchemaVersion, cik: quillonCIK, name: "Quillon Health, Inc.",
            tickers: ["QLHC"], exchange: "NYSE", industry: "Services-Health Services", fiscalYear: 2025,
            filing: AnnualFiling(form: "10-K", accession: quillonAccession, filingDate: secDay("2026-02-20"),
                                 reportDate: secDay("2025-12-31"), primaryDocument: primaryDocument, isXBRL: true),
            metrics: [], businessText: nil, texts: .pending, savedAt: Date(timeIntervalSince1970: 1_797_000_000))
    }

    static var quillonDocumentURL: URL {
        SECEndpoints.document(cik: quillonCIK, accession: quillonAccession, primaryDocument: quillonDocument)
    }

    /// A made-up 10-K document: a cover, an Item 1 with `item1` paragraphs (none: no Item 1 heading at all), then
    /// Item 1A.
    static func filingHTML(item1 paragraphs: [String]?) -> Data {
        var body = "<div style=\"text-align:center\"><span>FORM 10-K</span></div>"
            + "<div style=\"text-align:center\"><span>Quillon Health, Inc.</span></div>"
            + "<div><span style=\"font-weight:700\">PART I</span></div>"
        if let paragraphs {
            body += "<div><span style=\"font-weight:700\">Item 1.</span>"
                + "<span style=\"font-weight:700\">&#160;&#160;Business</span></div>"
            body += paragraphs.map { "<p style=\"margin-top:6pt\">\($0)</p>" }.joined()
        } else {
            body += "<div><span style=\"font-weight:700\">Company profile</span></div>"
            body += TextSamples.body(160, seed: 3).map { "<p>\($0)</p>" }.joined()
        }
        body += "<div><span style=\"font-weight:700\">Item 1A.&#160;&#160;Risk Factors</span></div>"
            + "<p>\(TextSamples.sentence(20, seed: 9))</p>"
        let html = "<html><head><title>qlhc-20251231</title><style>p { margin: 0; }</style></head>"
            + "<body>\(body)</body></html>"
        return Data(html.utf8)
    }
}

/// The stages a builder reported, each with the requests made so far.
nonisolated final class BuilderStageLog: Sendable {
    nonisolated struct Report: Sendable {
        let stage: LoadStage
        let urls: [URL]
    }

    private let state = Mutex<[Report]>([])

    func append(_ stage: LoadStage, urls: [URL]) { state.withLock { $0.append(Report(stage: stage, urls: urls)) } }
    var reports: [Report] { state.withLock { $0 } }
}

// MARK: - numbers(for:)

@MainActor
@Suite("SnapshotBuilder: the numbers")
struct BuilderNumbersTests {
    typealias C = BuilderCompanies

    /// The injected clock, with a fraction of a second.
    static let now = Date(timeIntervalSince1970: 1_797_000_000.75)

    static func builder(_ client: BuilderFakeClient, now: Date = now) -> SnapshotBuilder {
        SnapshotBuilder(client: client, now: { now })
    }

    static func northwickClient() throws -> BuilderFakeClient {
        BuilderFakeClient([C.submissionsURL(C.northwick.cik): .data(try C.northwickSubmissions()),
                           C.factsURL(C.northwick.cik): .data(try C.northwickFacts())])
    }

    // MARK: Success

    @Test("A full build: the snapshot's fields, every metric from the latest 10-K, no texts yet")
    func success() async throws {
        let client = try Self.northwickClient()
        let snapshot = try await Self.builder(client).numbers(for: C.northwick)

        #expect(client.urls == [C.submissionsURL(9_900_301), C.factsURL(9_900_301)])
        #expect(snapshot.schemaVersion == CompanySnapshot.currentSchemaVersion)
        #expect(snapshot.cik == 9_900_301)
        #expect(snapshot.name == "Northwick Biolabs, Inc.")              // the profile's, not the listing's
        #expect(snapshot.tickers == ["NWBL"])                            // the listing's
        #expect(snapshot.exchange == "Nasdaq")
        #expect(snapshot.industry == "Biological Products, (No Diagnostic Substances)")
        #expect(snapshot.fiscalYear == 2025)
        #expect(snapshot.filing == C.northwickFiling)
        #expect(snapshot.businessText == nil)
        #expect(snapshot.texts == CompanyTexts(overview: nil, business: nil))

        let facts = try CompanyFactsParser.parse(try C.northwickFacts())
        #expect(snapshot.metrics == MetricEngine.report(facts: facts, filing: C.northwickFiling).metrics)
        #expect(snapshot.metrics.map(\.key) == MetricKey.allCases)
        #expect(snapshot.metrics.allSatisfy { $0.current != nil && $0.previous != nil })
        let revenue = snapshot.metric(.revenue)
        #expect(revenue?.current == 1_284_000_000)
        #expect(revenue?.previous == 1_172_000_000)
        #expect(revenue?.source?.accession == "0009900301-26-000005")
        #expect(snapshot.metric(.epsDiluted)?.current == 1.87)
        #expect(snapshot.metric(.freeCashFlow)?.current == 177_000_000)
    }

    @Test("savedAt is the injected now, rounded down to whole seconds",
          arguments: [(1_797_000_000.75, 1_797_000_000.0), (1_797_000_000.999, 1_797_000_000.0),
                      (1_797_000_123.0, 1_797_000_123.0), (1_797_000_123.25, 1_797_000_123.0)])
    func savedAtWholeSeconds(now: Double, expected: Double) async throws {
        let snapshot = try await Self.builder(try Self.northwickClient(), now: Date(timeIntervalSince1970: now))
            .numbers(for: C.northwick)
        #expect(snapshot.savedAt == Date(timeIntervalSince1970: expected))
    }

    @Test("The snapshot survives the store's encoding bit for bit")
    func storeRoundTrip() async throws {
        let snapshot = try await Self.builder(try Self.northwickClient()).numbers(for: C.northwick)
        let decoded = try CompanyStore.decoder().decode(CompanySnapshot.self,
                                                        from: try CompanyStore.encoder().encode(snapshot))
        #expect(decoded == snapshot)
    }

    @Test("The listing's tickers and exchange win over the profile's")
    func listingWins() async throws {
        let client = BuilderFakeClient(C.quillonReplies())
        let snapshot = try await Self.builder(client).numbers(for: C.quillon)
        #expect(snapshot.name == "Quillon Health, Inc.")
        #expect(snapshot.tickers == ["QLHC"])
        #expect(snapshot.exchange == "NYSE")
        #expect(snapshot.fiscalYear == 2025)
        #expect(snapshot.metric(.revenue)?.current == 655_000_000)
    }

    @Test("A listing with no ticker or exchange takes the profile's tickers and first exchange")
    func profileFallback() async throws {
        let listing = CompanyListing(cik: C.quillonCIK, name: "QUILLON HEALTH INC", tickers: [], exchange: nil)
        let client = BuilderFakeClient(C.quillonReplies(
            submissions: .data(C.quillonSubmissions(tickers: ["QLHC", "QLHCW"], exchanges: ["Nasdaq", "OTC"]))))
        let snapshot = try await Self.builder(client).numbers(for: listing)
        #expect(snapshot.tickers == ["QLHC", "QLHCW"])
        #expect(snapshot.exchange == "Nasdaq")
    }

    @Test("An empty profile name falls back to the listing's name", arguments: ["", "   "])
    func nameFallback(profileName: String) async throws {
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(name: profileName))))
        let snapshot = try await Self.builder(client).numbers(for: C.quillon)
        #expect(snapshot.name == "QUILLON HEALTH INC")
    }

    @Test("The listing's name, used when the profile's is blank, is kept without the white space around it")
    func trimmedListingName() async throws {
        let listing = CompanyListing(cik: C.quillonCIK, name: " QUILLON HEALTH INC\n", tickers: ["QLHC"],
                                     exchange: "NYSE")
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(name: " "))))
        let snapshot = try await Self.builder(client).numbers(for: listing)
        #expect(snapshot.name == "QUILLON HEALTH INC")
    }

    @Test("A blank listing exchange falls back to the profile's first exchange", arguments: ["", "  "])
    func blankExchangeFallback(exchange: String) async throws {
        let listing = CompanyListing(cik: C.quillonCIK, name: "QUILLON HEALTH INC", tickers: ["QLHC"],
                                     exchange: exchange)
        let client = BuilderFakeClient(C.quillonReplies(
            submissions: .data(C.quillonSubmissions(exchanges: ["Nasdaq", "OTC"]))))
        let snapshot = try await Self.builder(client).numbers(for: listing)
        #expect(snapshot.exchange == "Nasdaq")
    }

    @Test("The name and the exchange are kept without the white space around them")
    func trimmedNameAndExchange() async throws {
        let listing = CompanyListing(cik: C.quillonCIK, name: "QUILLON HEALTH INC", tickers: ["QLHC"],
                                     exchange: " NYSE ")
        let client = BuilderFakeClient(C.quillonReplies(
            submissions: .data(C.quillonSubmissions(name: "  Quillon Health, Inc.\n"))))
        let snapshot = try await Self.builder(client).numbers(for: listing)
        #expect(snapshot.name == "Quillon Health, Inc.")
        #expect(snapshot.exchange == "NYSE")

        let noExchange = CompanyListing(cik: C.quillonCIK, name: "QUILLON HEALTH INC", tickers: ["QLHC"], exchange: nil)
        let fallback = BuilderFakeClient(C.quillonReplies(
            submissions: .data(C.quillonSubmissions(exchanges: [" Nasdaq\n"]))))
        #expect(try await Self.builder(fallback).numbers(for: noExchange).exchange == "Nasdaq")
    }

    @Test("A 10-K is read even when a newer 20-F comes before it")
    func tenKAfterForeignForm() async throws {
        let rows: [BuilderSEC.Row] = [
            .init("20-F", "0009900302-26-000009", filed: "2026-04-01", report: "2025-12-31"),
            .init("10-K", C.quillonAccession, filed: "2026-02-20", report: "2025-12-31", document: C.quillonDocument),
        ]
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(rows: rows))))
        let snapshot = try await Self.builder(client).numbers(for: C.quillon)
        #expect(snapshot.filing.form == "10-K")
        #expect(snapshot.filing.accession == C.quillonAccession)
    }

    @Test("The fiscal year is the report's label (the facts' fy), not the year of the report date")
    func fiscalYearFromReport() async throws {
        // A 53-week year that ends on 3 January 2026: its entries say fy 2025.
        let rows: [BuilderSEC.Row] = [
            .init("10-K", C.quillonAccession, filed: "2026-02-27", report: "2026-01-03", document: C.quillonDocument),
        ]
        let facts = BuilderSEC.companyFacts(cik: C.quillonCIK, entityName: "Quillon Health, Inc.", usGaap: [
            "Revenues": ["USD": [
                BuilderSEC.entry(start: "2024-12-29", end: "2026-01-03", val: 655_000_000, accn: C.quillonAccession,
                                 fy: 2025, filed: "2026-02-27"),
            ]],
        ])
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(rows: rows)),
                                                        facts: .data(facts)))
        let snapshot = try await Self.builder(client).numbers(for: C.quillon)
        #expect(SECDate.year(of: snapshot.filing.reportDate) == 2026)
        #expect(snapshot.fiscalYear == 2025)
        #expect(snapshot.metric(.revenue)?.current == 655_000_000)
    }

    @Test("An entry from the latest 10-K under any tag and any unit is enough")
    func accessionUnderAnyTagAndUnit() async throws {
        let facts = BuilderSEC.companyFacts(cik: C.quillonCIK, entityName: "Quillon Health, Inc.", usGaap: [
            "Revenues": ["USD": [
                BuilderSEC.entry(start: "2024-01-01", end: "2024-12-31", val: 612_000_000, accn: C.quillonOldAccession,
                                 fy: 2024, filed: "2025-02-21"),
            ]],
            "CommonStockSharesOutstanding": ["shares": [
                BuilderSEC.entry(end: "2025-12-31", val: 52_000_000, accn: C.quillonAccession),
            ]],
        ])
        let client = BuilderFakeClient(C.quillonReplies(facts: .data(facts)))
        let snapshot = try await Self.builder(client).numbers(for: C.quillon)
        #expect(snapshot.filing.accession == C.quillonAccession)
        #expect(snapshot.metric(.revenue)?.current == nil)
    }

    // MARK: Progress

    @Test("The stage moves to reading the numbers once the report is found, after the submissions and before the facts")
    func progressBetweenSubmissionsAndFacts() async throws {
        let client = try Self.northwickClient()
        let seen = BuilderStageLog()
        _ = try await Self.builder(client).numbers(for: C.northwick, progress: { stage in
            seen.append(stage, urls: client.urls)
        })
        let reports = seen.reports
        try #require(reports.count == 1)
        #expect(reports[0].stage == .readingNumbers)
        #expect(reports[0].urls == [C.submissionsURL(C.northwick.cik)], "after the submissions, before the facts")
        #expect(client.urls == [C.submissionsURL(C.northwick.cik), C.factsURL(C.northwick.cik)])
    }

    @Test("A filer stopped at the submissions reports no stage")
    func noProgressForAFund() async throws {
        let listing = CompanyListing(cik: 9_900_107, name: "OSTRAVA MINING TRUST", tickers: ["OSTV"], exchange: "CBOE")
        let client = BuilderFakeClient([C.submissionsURL(9_900_107): .data(try RepoFiles.fixture("Data-submissions-fund.json"))])
        let seen = BuilderStageLog()
        await #expect(throws: BuildError.unsupportedFiler) {
            try await Self.builder(client).numbers(for: listing, progress: { stage in seen.append(stage, urls: []) })
        }
        #expect(seen.reports.isEmpty)
    }

    // MARK: The filer's thrown cases

    @Test("A fund is unsupported, and its facts are never fetched")
    func fund() async throws {
        let listing = CompanyListing(cik: 9_900_107, name: "OSTRAVA MINING TRUST", tickers: ["OSTV"], exchange: "CBOE")
        let client = BuilderFakeClient([C.submissionsURL(9_900_107): .data(try RepoFiles.fixture("Data-submissions-fund.json"))])
        await #expect(throws: BuildError.unsupportedFiler) { try await Self.builder(client).numbers(for: listing) }
        #expect(client.urls == [C.submissionsURL(9_900_107)])
    }

    @Test("A fund that also lists a 20-F is still a fund (the fund check comes first)")
    func fundBeforeForeign() async {
        let cik = 9_900_304
        let rows: [BuilderSEC.Row] = [
            .init("20-F", "0009900304-26-000002", filed: "2026-03-01", report: "2025-12-31"),
            .init("N-CSR", "0009900304-25-000011", filed: "2025-08-29", report: "2025-06-30"),
        ]
        let submissions = BuilderSEC.submissions(cik: cik, name: "Tessaly Income Fund", rows: rows)
        let client = BuilderFakeClient([C.submissionsURL(cik): .data(submissions)])
        let listing = CompanyListing(cik: cik, name: "TESSALY INCOME FUND", tickers: [], exchange: nil)
        await #expect(throws: BuildError.unsupportedFiler) { try await Self.builder(client).numbers(for: listing) }
        #expect(client.urls == [C.submissionsURL(cik)])
    }

    @Test("No 10-K family form and a foreign annual form: a foreign filer, named by its form",
          arguments: [("20-F", "20-F"), ("40-F", "40-F"), ("20-F/A", "20-F"), ("40-F/A", "40-F")])
    func foreignFiler(form: String, expected: String) async {
        let cik = 9_900_303
        let rows: [BuilderSEC.Row] = [
            .init("6-K", "0009900303-26-000007", filed: "2026-04-10", report: "2026-04-10"),
            .init(form, "0009900303-26-000004", filed: "2026-03-20", report: "2025-12-31"),
        ]
        let submissions = BuilderSEC.submissions(cik: cik, name: "Fjordane Shipping ASA", rows: rows)
        let client = BuilderFakeClient([C.submissionsURL(cik): .data(submissions)])
        let listing = CompanyListing(cik: cik, name: "FJORDANE SHIPPING ASA", tickers: [], exchange: nil)
        await #expect(throws: BuildError.foreignFiler(expected)) {
            try await Self.builder(client).numbers(for: listing)
        }
        #expect(client.urls == [C.submissionsURL(cik)])
    }

    @Test("No annual report at all")
    func noAnnualReport() async {
        let rows: [BuilderSEC.Row] = [
            .init("10-Q", "0009900305-26-000003", filed: "2026-02-12", report: "2025-12-31"),
            .init("8-K", "0009900305-26-000001", filed: "2026-01-08", report: "2026-01-08"),
            .init("S-1", "0009900305-25-000009", filed: "2025-10-02", report: ""),
        ]
        let cik = 9_900_305
        let submissions = BuilderSEC.submissions(cik: cik, name: "Brindlemoor Freight Systems, Inc.", rows: rows)
        let client = BuilderFakeClient([C.submissionsURL(cik): .data(submissions)])
        let listing = CompanyListing(cik: cik, name: "BRINDLEMOOR FREIGHT SYSTEMS INC", tickers: [], exchange: nil)
        await #expect(throws: BuildError.noAnnualReport) { try await Self.builder(client).numbers(for: listing) }
        #expect(client.urls == [C.submissionsURL(cik)])
    }

    // MARK: The numbers' thrown cases

    @Test("The facts file missing (404): the numbers are not ready")
    func factsNotFound() async {
        let client = BuilderFakeClient(C.quillonReplies(facts: .failure(SECError.notFound)))
        await #expect(throws: BuildError.numbersNotReady) { try await Self.builder(client).numbers(for: C.quillon) }
        #expect(client.urls == [C.submissionsURL(C.quillonCIK), C.factsURL(C.quillonCIK)])
    }

    @Test("The submissions file missing (404) is a network error, not 'numbers not ready'")
    func submissionsNotFound() async {
        let client = BuilderFakeClient(C.quillonReplies(submissions: .failure(SECError.notFound)))
        await #expect(throws: BuildError.network(.notFound)) { try await Self.builder(client).numbers(for: C.quillon) }
        #expect(client.urls == [C.submissionsURL(C.quillonCIK)])
    }

    @Test("No us-gaap facts: not ready when the filing is not in XBRL, unsupported when it is",
          arguments: [(false, BuildError.numbersNotReady), (true, BuildError.unsupportedFiler)])
    func emptyUSGAAP(isXBRL: Bool, expected: BuildError) async throws {
        let client = BuilderFakeClient(C.quillonReplies(
            submissions: .data(C.quillonSubmissions(isXBRL: isXBRL)),
            facts: .data(try RepoFiles.fixture("Data-companyfacts-nousgaap.json"))))
        await #expect(throws: expected) { try await Self.builder(client).numbers(for: C.quillon) }
    }

    @Test("An empty us-gaap object behaves like a missing one",
          arguments: [(false, BuildError.numbersNotReady), (true, BuildError.unsupportedFiler)])
    func emptyUSGAAPObject(isXBRL: Bool, expected: BuildError) async {
        let facts = BuilderSEC.companyFacts(cik: C.quillonCIK, entityName: "Quillon Health, Inc.", usGaap: [:])
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(isXBRL: isXBRL)),
                                                        facts: .data(facts)))
        await #expect(throws: expected) { try await Self.builder(client).numbers(for: C.quillon) }
    }

    @Test("No us-gaap entry from the latest 10-K: the numbers are not ready", arguments: [false, true])
    func noEntryFromLatestFiling(isXBRL: Bool) async {
        let facts = BuilderSEC.companyFacts(cik: C.quillonCIK, entityName: "Quillon Health, Inc.", usGaap: [
            "Revenues": ["USD": [
                BuilderSEC.entry(start: "2023-01-01", end: "2023-12-31", val: 580_000_000, accn: C.quillonOldAccession,
                                 fy: 2024, filed: "2025-02-21"),
                BuilderSEC.entry(start: "2024-01-01", end: "2024-12-31", val: 612_000_000, accn: C.quillonOldAccession,
                                 fy: 2024, filed: "2025-02-21"),
            ]],
        ])
        let client = BuilderFakeClient(C.quillonReplies(submissions: .data(C.quillonSubmissions(isXBRL: isXBRL)),
                                                        facts: .data(facts)))
        await #expect(throws: BuildError.numbersNotReady) { try await Self.builder(client).numbers(for: C.quillon) }
    }

    // MARK: Network and bad data

    nonisolated struct ErrorCase: Sendable, CustomTestStringConvertible {
        nonisolated enum Stage: Sendable { case submissions, facts }
        let stage: Stage
        let thrown: any Error
        let expected: BuildError
        var testDescription: String { "\(stage): \(thrown) → \(expected)" }
    }

    nonisolated static let errorCases: [ErrorCase] = [
        ErrorCase(stage: .submissions, thrown: SECError.offline, expected: .network(.offline)),
        ErrorCase(stage: .submissions, thrown: SECError.blocked, expected: .network(.blocked)),
        ErrorCase(stage: .submissions, thrown: SECError.http(500), expected: .network(.http(500))),
        ErrorCase(stage: .submissions, thrown: SECError.badData, expected: .network(.badData)),
        ErrorCase(stage: .facts, thrown: SECError.offline, expected: .network(.offline)),
        ErrorCase(stage: .facts, thrown: SECError.blocked, expected: .network(.blocked)),
        ErrorCase(stage: .facts, thrown: SECError.http(503), expected: .network(.http(503))),
        ErrorCase(stage: .facts, thrown: SECError.badData, expected: .network(.badData)),
        ErrorCase(stage: .submissions, thrown: URLError(.notConnectedToInternet), expected: .network(.offline)),
        ErrorCase(stage: .facts, thrown: URLError(.networkConnectionLost), expected: .network(.offline)),
        ErrorCase(stage: .submissions, thrown: URLError(.timedOut),
                  expected: .network(.http(URLError.Code.timedOut.rawValue))),
        ErrorCase(stage: .facts, thrown: BuilderOddError(), expected: .network(.badData)),
    ]

    @Test("Every request error becomes the matching network error", arguments: errorCases)
    func networkErrors(_ errorCase: ErrorCase) async {
        let replies = errorCase.stage == .submissions
            ? C.quillonReplies(submissions: .failure(errorCase.thrown))
            : C.quillonReplies(facts: .failure(errorCase.thrown))
        let client = BuilderFakeClient(replies)
        await #expect(throws: errorCase.expected) { try await Self.builder(client).numbers(for: C.quillon) }
        let expectedURLs = errorCase.stage == .submissions
            ? [C.submissionsURL(C.quillonCIK)] : [C.submissionsURL(C.quillonCIK), C.factsURL(C.quillonCIK)]
        #expect(client.urls == expectedURLs)
    }

    @Test("A file that does not parse is bad data",
          arguments: [ErrorCase.Stage.submissions, .facts], ["not json", "{\"cik\": \"0009900302\"}", "[]"])
    func badData(stage: ErrorCase.Stage, body: String) async {
        let replies = stage == .submissions
            ? C.quillonReplies(submissions: .data(Data(body.utf8)))
            : C.quillonReplies(facts: .data(Data(body.utf8)))
        let client = BuilderFakeClient(replies)
        await #expect(throws: BuildError.network(.badData)) { try await Self.builder(client).numbers(for: C.quillon) }
    }

    // MARK: Cancellation

    @Test("A CancellationError from either request is rethrown as it is", arguments: [ErrorCase.Stage.submissions, .facts])
    func cancellationRethrown(stage: ErrorCase.Stage) async {
        let replies = stage == .submissions
            ? C.quillonReplies(submissions: .failure(CancellationError()))
            : C.quillonReplies(facts: .failure(CancellationError()))
        let client = BuilderFakeClient(replies)
        await #expect(throws: CancellationError.self) { try await Self.builder(client).numbers(for: C.quillon) }
    }

    @Test("URLError.cancelled from either request is rethrown as it is", arguments: [ErrorCase.Stage.submissions, .facts])
    func urlCancellationRethrown(stage: ErrorCase.Stage) async {
        let replies = stage == .submissions
            ? C.quillonReplies(submissions: .failure(URLError(.cancelled)))
            : C.quillonReplies(facts: .failure(URLError(.cancelled)))
        let client = BuilderFakeClient(replies)
        let error = await #expect(throws: URLError.self) { try await Self.builder(client).numbers(for: C.quillon) }
        #expect(error?.code == .cancelled)
    }

    @Test("A task cancelled while its request runs stops before parsing, even when the data comes back")
    func cancelledTaskStops() async {
        let client = BuilderFakeClient([C.submissionsURL(C.quillonCIK): .dataAfterCancellation(C.quillonSubmissions())])
        let builder = Self.builder(client)
        let task = Task { try await builder.numbers(for: C.quillon) }
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(client.urls == [C.submissionsURL(C.quillonCIK)])
    }

    @Test("A task cancelled during the facts request stops before reading them, even when they come back")
    func cancelledDuringFactsStops() async {
        let client = BuilderFakeClient(C.quillonReplies(facts: .cancelTaskThenReturn(C.quillonFacts())))
        let builder = Self.builder(client)
        let result = await Task { try await builder.numbers(for: C.quillon) }.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(client.urls == [C.submissionsURL(C.quillonCIK), C.factsURL(C.quillonCIK)])
    }

    nonisolated struct CancelledFailure: Sendable, CustomTestStringConvertible {
        let stage: ErrorCase.Stage
        let thrown: any Error
        var testDescription: String { "\(stage): \(thrown)" }
    }

    nonisolated static let cancelledFailures: [CancelledFailure] = [
        CancelledFailure(stage: .submissions, thrown: SECError.http(503)),
        CancelledFailure(stage: .submissions, thrown: SECError.notFound),
        CancelledFailure(stage: .facts, thrown: SECError.notFound),
        CancelledFailure(stage: .facts, thrown: SECError.offline),
        CancelledFailure(stage: .facts, thrown: URLError(.timedOut)),
        CancelledFailure(stage: .facts, thrown: BuilderOddError()),
    ]

    @Test("A task cancelled while its request fails another way stops with CancellationError, never a build error",
          arguments: cancelledFailures)
    func cancelledFailureIsCancellation(_ failure: CancelledFailure) async {
        let replies = failure.stage == .submissions
            ? C.quillonReplies(submissions: .cancelTaskThenThrow(failure.thrown))
            : C.quillonReplies(facts: .cancelTaskThenThrow(failure.thrown))
        let client = BuilderFakeClient(replies)
        let builder = Self.builder(client)
        let result = await Task { try await builder.numbers(for: C.quillon) }.result
        #expect(throws: CancellationError.self) { try result.get() }
        let expectedURLs = failure.stage == .submissions
            ? [C.submissionsURL(C.quillonCIK)] : [C.submissionsURL(C.quillonCIK), C.factsURL(C.quillonCIK)]
        #expect(client.urls == expectedURLs)
    }

    @Test("A cancelled task's URLError.cancelled is still rethrown as it is", arguments: [ErrorCase.Stage.submissions, .facts])
    func cancelledTaskURLCancellation(stage: ErrorCase.Stage) async {
        let replies = stage == .submissions
            ? C.quillonReplies(submissions: .cancelTaskThenThrow(URLError(.cancelled)))
            : C.quillonReplies(facts: .cancelTaskThenThrow(URLError(.cancelled)))
        let builder = Self.builder(BuilderFakeClient(replies))
        let result = await Task { try await builder.numbers(for: C.quillon) }.result
        let error = #expect(throws: URLError.self) { try result.get() }
        #expect(error?.code == .cancelled)
    }
}

// MARK: - businessText(for:)

@MainActor
@Suite("SnapshotBuilder: the business text")
struct BuilderBusinessTextTests {
    typealias C = BuilderCompanies

    static func builder(_ client: BuilderFakeClient) -> SnapshotBuilder { SnapshotBuilder(client: client) }

    @Test("The document's URL is built from the snapshot's CIK, accession and primary document")
    func documentURL() {
        #expect(C.quillonDocumentURL.absoluteString
                == "https://www.sec.gov/Archives/edgar/data/9900302/000990030226000004/qlhc-20251231.htm")
    }

    @Test("An Item 1 of 160 words is found by its heading")
    func itemOneFound() async throws {
        let paragraphs = TextSamples.body(160, seed: 1)
        let html = C.filingHTML(item1: paragraphs)
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(html)])
        let business = try await Self.builder(client).businessText(for: C.quillonSnapshot())

        #expect(client.urls == [C.quillonDocumentURL])
        let found = try #require(business)
        #expect(found.foundBy == .heading)
        #expect(found.words == 160)
        #expect(found.truncated == false)
        #expect(found.text == paragraphs.joined(separator: "\n"))
        #expect(found == Item1Locator.businessText(in: FilingText.plainText(fromHTML: html)))
    }

    @Test("The Text module's made-up filing goes through end to end")
    func textFixtureFiling() async throws {
        let html = try RepoFiles.fixture("Text-filing.html")
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(html)])
        let business = try await Self.builder(client).businessText(for: C.quillonSnapshot())
        let found = try #require(business)
        #expect(found.foundBy == .heading)
        #expect(found.words >= Item1Locator.minimumWords)
        #expect(found == Item1Locator.businessText(in: FilingText.plainText(fromHTML: html)))
    }

    @Test("A document with no Item 1 gives nil")
    func noItemOne() async throws {
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(C.filingHTML(item1: nil))])
        let business = try await Self.builder(client).businessText(for: C.quillonSnapshot())
        #expect(business == nil)
        #expect(client.urls == [C.quillonDocumentURL])
    }

    @Test("An Item 1 under 150 words gives nil")
    func shortItemOne() async throws {
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(C.filingHTML(item1: TextSamples.body(120)))])
        let business = try await Self.builder(client).businessText(for: C.quillonSnapshot())
        #expect(business == nil)
    }

    @Test("No primary document: nil, with no request", arguments: ["", "  ", "\n"])
    func noPrimaryDocument(document: String) async throws {
        let client = BuilderFakeClient([:])
        let business = try await Self.builder(client).businessText(for: C.quillonSnapshot(primaryDocument: document))
        #expect(business == nil)
        #expect(client.urls.isEmpty)
    }

    @Test("The document's request errors become network errors (a 404 included)",
          arguments: [(SECError.notFound, BuildError.network(.notFound)), (.offline, .network(.offline)),
                      (.blocked, .network(.blocked)), (.http(502), .network(.http(502))),
                      (.badData, .network(.badData))])
    func documentErrors(thrown: SECError, expected: BuildError) async {
        let client = BuilderFakeClient([C.quillonDocumentURL: .failure(thrown)])
        await #expect(throws: expected) { try await Self.builder(client).businessText(for: C.quillonSnapshot()) }
    }

    @Test("A cancellation of the document's request is rethrown as it is")
    func documentCancellation() async {
        let cancelled = BuilderFakeClient([C.quillonDocumentURL: .failure(CancellationError())])
        await #expect(throws: CancellationError.self) {
            try await Self.builder(cancelled).businessText(for: C.quillonSnapshot())
        }
        let urlCancelled = BuilderFakeClient([C.quillonDocumentURL: .failure(URLError(.cancelled))])
        let error = await #expect(throws: URLError.self) {
            try await Self.builder(urlCancelled).businessText(for: C.quillonSnapshot())
        }
        #expect(error?.code == .cancelled)
    }

    @Test("A task cancelled while the document downloads stops before reading it, even when the data comes back")
    func documentCancelledTaskStops() async {
        let html = C.filingHTML(item1: TextSamples.body(160))
        let client = BuilderFakeClient([C.quillonDocumentURL: .dataAfterCancellation(html)])
        let builder = Self.builder(client)
        let task = Task { try await builder.businessText(for: C.quillonSnapshot()) }
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(client.urls == [C.quillonDocumentURL])
    }

    @Test("A task cancelled while the document request fails stops with CancellationError, never a build error",
          arguments: [SECError.notFound, .offline, .http(502)])
    func documentCancelledFailureIsCancellation(thrown: SECError) async {
        let client = BuilderFakeClient([C.quillonDocumentURL: .cancelTaskThenThrow(thrown)])
        let builder = Self.builder(client)
        let result = await Task { try await builder.businessText(for: C.quillonSnapshot()) }.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(client.urls == [C.quillonDocumentURL])
    }
}

// MARK: - texts(from:writer:)

@MainActor
@Suite("SnapshotBuilder: the texts")
struct BuilderTextsTests {
    static let business = TextSamples.business(TextSamples.body(160, seed: 2))
    static let overviewAnswer = "Quillon Health runs outpatient clinics and a home care service in three states."
    static let businessAnswer = "It earns fees from patient visits, paid mostly by insurers, and monthly fees for "
        + "home care plans."

    static let builder = SnapshotBuilder(client: BuilderFakeClient([:]))

    @Test("Available: the composer's texts, overview then business, each from the business text")
    func available() async {
        let writer = BuilderProbeWriter(answers: [.overview: Self.overviewAnswer, .business: Self.businessAnswer])
        let texts = await Self.builder.texts(from: Self.business, writer: writer)
        #expect(texts == CompanyTexts(overview: .written(Self.overviewAnswer, shortened: false),
                                      business: .written(Self.businessAnswer, shortened: false)))
        #expect(writer.calls.map(\.section) == [.overview, .business])
        #expect(writer.calls.allSatisfy { $0.text == Self.business.text })
    }

    @Test("Unavailable: the same texts as the composer gives", arguments: [
        WriterAvailability.Reason.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .other])
    func unavailable(reason: WriterAvailability.Reason) async {
        let writer = BuilderProbeWriter(availability: .unavailable(reason))
        let texts = await Self.builder.texts(from: Self.business, writer: writer)
        let expected = await SectionsComposer.compose(business: Self.business,
                                                      writer: TextFakeSectionWriter(availability: .unavailable(reason)))
        #expect(texts == expected)
        #expect(texts.business == .waitingForAppleIntelligence)
        #expect(texts.overview != nil)
        #expect(writer.calls.isEmpty)
    }

    @Test("No business text: the description was not found, and the writer is not called")
    func noBusinessText() async {
        let writer = BuilderProbeWriter(answers: [.overview: Self.overviewAnswer, .business: Self.businessAnswer])
        let texts = await Self.builder.texts(from: nil, writer: writer)
        #expect(texts == CompanyTexts(overview: .descriptionNotFound, business: .descriptionNotFound))
        #expect(writer.calls.isEmpty)
    }

    @Test("texts(from:writer:sections:) asks Apple's model for those sections only, through the protocol")
    func sections() async {
        let writer = BuilderProbeWriter(answers: [.overview: Self.overviewAnswer, .business: Self.businessAnswer])
        let builder: any SnapshotBuilding = Self.builder
        let texts = await builder.texts(from: Self.business, writer: writer, sections: [.business])
        #expect(writer.calls.map(\.section) == [.business])
        #expect(texts == CompanyTexts(overview: nil, business: .written(Self.businessAnswer, shortened: false)))
    }

    @Test("A writer error gives failed, as the composer stores it")
    func writerError() async {
        let writer = BuilderProbeWriter(answers: [.overview: Self.overviewAnswer])
        let texts = await Self.builder.texts(from: Self.business, writer: writer)
        #expect(texts == CompanyTexts(overview: .written(Self.overviewAnswer, shortened: false), business: .failed))
    }
}

// MARK: - Off the main thread

/// Two kinds of check, each calling the builder through `any SnapshotBuilding`, as the coordinator does.
/// - The probes: the fakes run on their caller's executor, so they record the main thread if, and only if, the builder's
///   method runs on the main actor when the main actor calls it (the control test proves the probes, through the same
///   protocols the builder uses).
/// - The blocked main thread: the test holds the main thread while the builder runs from a detached task. The build can
///   finish only if no step of it, a parse included, waits for the main actor.
@MainActor
@Suite("SnapshotBuilder: off the main thread")
struct BuilderThreadTests {
    typealias C = BuilderCompanies

    static func northwickClient() throws -> BuilderFakeClient {
        BuilderFakeClient([C.submissionsURL(C.northwick.cik): .data(try C.northwickSubmissions()),
                           C.factsURL(C.northwick.cik): .data(try C.northwickFacts())])
    }

    @Test("Control: the probes record the main thread when the main actor calls them through their protocols")
    func probeSeesMainThread() async throws {
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(Data())])
        let fetching: any SECFetching = client
        _ = try await fetching.data(from: C.quillonDocumentURL)
        #expect(client.calls.map(\.onMainThread) == [true])

        let probe = BuilderProbeWriter(answers: [.overview: "A made-up answer."])
        let writer: any SectionWriter = probe
        _ = writer.availability
        _ = try await writer.write(.overview, from: "A made-up text.")
        #expect(probe.availabilityReads == [true])
        #expect(probe.calls.map(\.onMainThread) == [true])
    }

    @Test("numbers(for:) fetches and parses off the main thread")
    func numbersOffMain() async throws {
        let client = try Self.northwickClient()
        let builder: any SnapshotBuilding = SnapshotBuilder(client: client)
        _ = try await builder.numbers(for: C.northwick)
        #expect(client.calls.count == 2)
        #expect(client.calls.allSatisfy { !$0.onMainThread })
    }

    @Test("A thrown case is also decided off the main thread")
    func thrownOffMain() async throws {
        let client = BuilderFakeClient(C.quillonReplies(facts: .failure(SECError.notFound)))
        let builder: any SnapshotBuilding = SnapshotBuilder(client: client)
        await #expect(throws: BuildError.numbersNotReady) { try await builder.numbers(for: C.quillon) }
        #expect(client.calls.count == 2)
        #expect(client.calls.allSatisfy { !$0.onMainThread })
    }

    @Test("businessText(for:) fetches and reads the document off the main thread")
    func businessTextOffMain() async throws {
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(C.filingHTML(item1: TextSamples.body(160)))])
        let builder: any SnapshotBuilding = SnapshotBuilder(client: client)
        let business = try await builder.businessText(for: C.quillonSnapshot())
        #expect(business != nil)
        #expect(client.calls.count == 1)
        #expect(client.calls.allSatisfy { !$0.onMainThread })
    }

    @Test("texts(from:writer:) asks the writer off the main thread")
    func textsOffMain() async {
        let writer = BuilderProbeWriter(answers: [.overview: BuilderTextsTests.overviewAnswer,
                                                  .business: BuilderTextsTests.businessAnswer])
        let builder: any SnapshotBuilding = SnapshotBuilder(client: BuilderFakeClient([:]))
        _ = await builder.texts(from: BuilderTextsTests.business, writer: writer)
        #expect(!writer.availabilityReads.isEmpty)
        #expect(writer.availabilityReads.allSatisfy { !$0 })
        #expect(writer.calls.count == 2)
        #expect(writer.calls.allSatisfy { !$0.onMainThread })
    }

    @Test("numbers(for:) finishes while the main thread is held: no fetch, parse or metric waits for the main actor")
    func numbersWithMainThreadHeld() async throws {
        let builder: any SnapshotBuilding = SnapshotBuilder(client: try Self.northwickClient())
        let done = DispatchSemaphore(value: 0)
        let task = Task.detached {
            defer { done.signal() }
            return try await builder.numbers(for: C.northwick)
        }
        #expect(builderBlockThread(until: done, seconds: 10), "the build waited for the main actor")
        let snapshot = try await task.value
        #expect(snapshot.metrics.map(\.key) == MetricKey.allCases)
    }

    @Test("businessText(for:) finishes while the main thread is held: the document is read off the main actor")
    func businessTextWithMainThreadHeld() async throws {
        let client = BuilderFakeClient([C.quillonDocumentURL: .data(C.filingHTML(item1: TextSamples.body(160)))])
        let builder: any SnapshotBuilding = SnapshotBuilder(client: client)
        let done = DispatchSemaphore(value: 0)
        let task = Task.detached {
            defer { done.signal() }
            return try await builder.businessText(for: C.quillonSnapshot())
        }
        #expect(builderBlockThread(until: done, seconds: 10), "the document step waited for the main actor")
        let business = try await task.value
        #expect(business?.foundBy == .heading)
    }
}
