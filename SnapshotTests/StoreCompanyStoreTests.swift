//
//  StoreCompanyStoreTests.swift
//  SnapshotTests
//
//  CompanyStore (spec D6): the round trip, the order, delete, bad files skipped, the folder created on first use, an atomic
//  overwrite, a save that all() would skip refused, and the version 1 file format. Each test uses its own temporary folder.
//  The companies are made up.
//

import Foundation
@testable import Snapshot
import Testing

// MARK: - Fixtures

nonisolated enum StoreFixtures {

    static func date(_ string: String) -> Date { SECDate.parse(string)! }

    /// Made-up CIKs, above the SEC's range, so none is a real filer.
    static let northvale = 9_900_001

    /// A fresh temporary folder path (not created), removed when `body` returns.
    static func withTemporaryFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "StoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    static func accession(cik: Int, sequence: Int = 4) -> String {
        "000\(cik)-26-\(String(format: "%06d", sequence))"
    }

    static func filing(cik: Int) -> AnnualFiling {
        AnnualFiling(form: "10-K", accession: accession(cik: cik), filingDate: date("2026-02-24"),
                     reportDate: date("2025-12-31"), primaryDocument: "nvli-20251231.htm", isXBRL: true)
    }

    static func source(_ tags: [String], accession: String, form: String = "10-K", instant: Bool = false) -> MetricSource {
        MetricSource(tags: tags, accession: accession, form: form, filed: date("2026-02-24"),
                     periodStart: instant ? nil : date("2025-01-01"), periodEnd: date("2025-12-31"))
    }

    static func history(_ values: [Double]) -> [AnnualPoint] {
        let firstYear = 2025 - values.count + 1
        return values.enumerated().map { offset, value in
            AnnualPoint(fiscalYear: firstYear + offset, periodEnd: date("\(firstYear + offset)-12-31"), value: value)
        }
    }

    static func reported(_ key: MetricKey, current: Double?, previous: Double?, missing: MissingReason? = nil,
                         previousMissing: MissingReason? = nil, isBasicEPS: Bool = false,
                         includesRestrictedCash: Bool = false, source: MetricSource?, history: [AnnualPoint] = [],
                         historyBroken: Bool = false) -> MetricResult {
        MetricResult(key: key, current: current, previous: previous, missing: missing, previousMissing: previousMissing,
                     isComputed: false, isBasicEPS: isBasicEPS, includesRestrictedCash: includesRestrictedCash,
                     source: source, history: history, historyBroken: historyBroken)
    }

    static func computed(_ key: MetricKey, current: Double?, previous: Double?, missing: MissingReason? = nil,
                         history: [AnnualPoint] = []) -> MetricResult {
        MetricResult(key: key, current: current, previous: previous, missing: missing, previousMissing: nil,
                     isComputed: true, isBasicEPS: false, includesRestrictedCash: false, source: nil, history: history,
                     historyBroken: false)
    }

    /// Metrics of every shape: a 5-year history, negative and fractional values, an instant, a composite, a revised
    /// source, and every missing reason.
    static func metrics(cik: Int) -> [MetricResult] {
        let filingAccession = accession(cik: cik)
        return [
            reported(.revenue, current: 4_210_000_000, previous: 3_860_000_000,
                     source: source(["Revenues"], accession: filingAccession),
                     history: history([2_950_000_000, 3_120_000_000.5, 3_480_000_000, 3_860_000_000, 4_210_000_000])),
            reported(.epsDiluted, current: -0.42, previous: nil, previousMissing: .notInFiling, isBasicEPS: true,
                     source: source(["EarningsPerShareBasic"], accession: filingAccession), history: history([-0.42]),
                     historyBroken: true),
            reported(.cash, current: 612_400_000, previous: 588_100_000, includesRestrictedCash: true,
                     source: source(["CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents"],
                                    accession: filingAccession, instant: true),
                     history: history([588_100_000, 612_400_000])),
            reported(.totalDebt, current: 1_250_000_000, previous: 1_310_000_000,
                     source: source(["LongTermDebt", "ShortTermBorrowings", "CommercialPaper"],
                                    accession: Self.accession(cik: cik, sequence: 9), form: "10-K/A", instant: true),
                     history: history([1_310_000_000, 1_250_000_000])),
            reported(.capitalSpending, current: nil, previous: nil, missing: .otherCurrency("CAD"), source: nil),
            reported(.interestExpense, current: nil, previous: nil, missing: .notInFiling, source: nil),
            computed(.operatingMargin, current: 18.25, previous: 17.1, history: history([16.4, 17.1, 18.25])),
            computed(.freeCashFlow, current: nil, previous: nil, missing: .inputMissing([.capitalSpending])),
            computed(.debtToEquity, current: nil, previous: nil, missing: .negativeEquity),
            computed(.interestCoverage, current: nil, previous: nil, missing: .divisorZero(.interestExpense)),
        ]
    }

    static func snapshot(cik: Int = northvale, name: String = "Northvale Instruments, Inc.", schemaVersion: Int = 1,
                         savedAt: Date = Date(timeIntervalSince1970: 1_797_400_000), texts: CompanyTexts = .pending,
                         businessText: BusinessText? = nil, metrics: [MetricResult]? = nil) -> CompanySnapshot {
        CompanySnapshot(schemaVersion: schemaVersion, cik: cik, name: name, tickers: ["NVLI", "NVLIW"],
                        exchange: "Nasdaq", industry: "Instruments for Measuring and Testing", fiscalYear: 2025,
                        filing: filing(cik: cik), metrics: metrics ?? Self.metrics(cik: cik),
                        businessText: businessText, texts: texts, savedAt: savedAt)
    }

    static let business = BusinessText(
        text: "Northvale Instruments designs and sells precision sensors for factories. It sells to plant operators.",
        words: 15, truncated: true, foundBy: .fallback)

    /// Every `SectionText` case, and nil, across five pairs.
    static let everyText: [CompanyTexts] = [
        .pending,
        CompanyTexts(overview: .written("Northvale Instruments makes precision sensors for factories.", shortened: true),
                     business: .notStated),
        CompanyTexts(overview: .written("Northvale Instruments makes precision sensors.", shortened: false),
                     business: nil),
        CompanyTexts(overview: .openingLines("Northvale Instruments designs and sells precision sensors."),
                     business: .waitingForAppleIntelligence),
        CompanyTexts(overview: .descriptionNotFound, business: .failed),
    ]

    /// The name of a case; the switch makes a new case a compile error here, so `everyText` is kept complete.
    static func caseName(_ text: SectionText) -> String {
        switch text {
        case .written(_, let shortened): shortened ? "written, shortened" : "written"
        case .notStated: "notStated"
        case .openingLines: "openingLines"
        case .waitingForAppleIntelligence: "waitingForAppleIntelligence"
        case .descriptionNotFound: "descriptionNotFound"
        case .failed: "failed"
        }
    }

    /// The snapshot that `SnapshotTests/Fixtures/Store-v1.json` holds.
    static var golden: CompanySnapshot {
        let cik = northvale
        let filingAccession = accession(cik: cik)
        let metrics = [
            reported(.revenue, current: 4_210_000_000, previous: 3_860_000_000,
                     source: source(["Revenues"], accession: filingAccession),
                     history: history([3_860_000_000, 4_210_000_000])),
            reported(.epsDiluted, current: -0.42, previous: nil, previousMissing: .notInFiling, isBasicEPS: true,
                     source: source(["EarningsPerShareBasic"], accession: filingAccession), history: history([-0.42]),
                     historyBroken: true),
            reported(.capitalSpending, current: nil, previous: nil, missing: .otherCurrency("CAD"), source: nil),
            computed(.freeCashFlow, current: nil, previous: nil, missing: .inputMissing([.capitalSpending])),
            computed(.debtToEquity, current: nil, previous: nil, missing: .negativeEquity),
            computed(.interestCoverage, current: nil, previous: nil, missing: .divisorZero(.interestExpense)),
        ]
        return CompanySnapshot(
            schemaVersion: 1, cik: cik, name: "Northvale Instruments, Inc.", tickers: ["NVLI"], exchange: "Nasdaq",
            industry: "Instruments for Measuring and Testing", fiscalYear: 2025, filing: filing(cik: cik),
            metrics: metrics,
            businessText: BusinessText(
                text: "Northvale Instruments designs and sells precision sensors for factories.", words: 9,
                truncated: false, foundBy: .heading),
            texts: CompanyTexts(overview: .written("Northvale Instruments makes precision sensors for factories.",
                                                   shortened: true),
                                business: .notStated),
            savedAt: Date(timeIntervalSince1970: 1_797_400_000))
    }

    static func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    /// The file-system number of the file at `url` (its inode): a write in place keeps it, a rename over the path changes it.
    static func fileNumber(_ url: URL) throws -> UInt64? {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}

// MARK: - Tests

@Suite("Store: CompanyStore")
struct StoreCompanyStoreTests {

    @Test("The text pairs cover every SectionText case")
    func everyTextIsComplete() {
        let names = StoreFixtures.everyText.flatMap { [$0.overview, $0.business] }.compactMap { $0 }
            .map(StoreFixtures.caseName)
        #expect(Set(names) == ["written", "written, shortened", "notStated", "openingLines",
                               "waitingForAppleIntelligence", "descriptionNotFound", "failed"])
        #expect(StoreFixtures.everyText.contains(.pending))
    }

    @Test("A snapshot round-trips through its file", arguments: StoreFixtures.everyText)
    func roundTrip(texts: CompanyTexts) async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let snapshot = StoreFixtures.snapshot(texts: texts, businessText: StoreFixtures.business)
            try await store.save(snapshot)
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "9900001.json")
                .path(percentEncoded: false)))
            #expect(await store.load(cik: snapshot.cik) == snapshot)
            #expect(await store.all() == [snapshot])
        }
    }

    @Test("The store works through the CompanyStoring protocol")
    func throughTheProtocol() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store: any CompanyStoring = CompanyStore(directory: folder)
            let snapshot = StoreFixtures.snapshot()
            try await store.save(snapshot)
            #expect(await store.load(cik: snapshot.cik) == snapshot)
            try await store.delete(cik: snapshot.cik)
            #expect(await store.all().isEmpty)
        }
    }

    @Test("all() returns the newest saved first, and the lower CIK first on a tie")
    func order() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let oldest = StoreFixtures.snapshot(cik: 9_900_001, savedAt: Date(timeIntervalSince1970: 1_797_000_000))
            let newest = StoreFixtures.snapshot(cik: 9_900_002, name: "Northwick Biolabs, Inc.",
                                                savedAt: Date(timeIntervalSince1970: 1_797_300_000))
            let middleB = StoreFixtures.snapshot(cik: 9_900_004, name: "Quillon Health Corp.",
                                                 savedAt: Date(timeIntervalSince1970: 1_797_200_000))
            let middleA = StoreFixtures.snapshot(cik: 9_900_003, name: "Harrowgate Freight Lines, Inc.",
                                                 savedAt: Date(timeIntervalSince1970: 1_797_200_000))
            for snapshot in [oldest, newest, middleB, middleA] { try await store.save(snapshot) }
            #expect(await store.all().map(\.cik) == [9_900_002, 9_900_003, 9_900_004, 9_900_001])
        }
    }

    @Test("delete removes the file; deleting again, or a company never saved, is fine")
    func delete() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            try await store.delete(cik: 9_900_009)  // no folder yet
            let kept = StoreFixtures.snapshot(cik: 9_900_002, name: "Northwick Biolabs, Inc.")
            let removed = StoreFixtures.snapshot()
            try await store.save(kept)
            try await store.save(removed)
            try await store.delete(cik: removed.cik)
            #expect(await store.load(cik: removed.cik) == nil)
            #expect(!FileManager.default.fileExists(atPath: store.fileURL(cik: removed.cik).path(percentEncoded: false)))
            try await store.delete(cik: removed.cik)
            #expect(await store.all() == [kept])
        }
    }

    @Test("A corrupt file and files of another schemaVersion are skipped; the valid one stays listed")
    func badFilesSkipped() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let valid = StoreFixtures.snapshot()
            try await store.save(valid)

            // Each of these files is named like a company and must be skipped.
            try StoreFixtures.write("{not json", to: store.fileURL(cik: 9_900_002))
            let versionTwo = StoreFixtures.snapshot(cik: 9_900_003, schemaVersion: 2)
            try CompanyStore.encoder().encode(versionTwo).write(to: store.fileURL(cik: 9_900_003))
            try StoreFixtures.write(#"{"schemaVersion": 2, "layout": "a later one"}"#, to: store.fileURL(cik: 9_900_004))
            try StoreFixtures.write("", to: store.fileURL(cik: 9_900_005))
            let wrongCIK = StoreFixtures.snapshot(cik: 9_900_007)
            try CompanyStore.encoder().encode(wrongCIK).write(to: store.fileURL(cik: 9_900_006))
            try StoreFixtures.write(#"{"cik": 9900008}"#, to: store.fileURL(cik: 9_900_008))
            try FileManager.default.createDirectory(at: store.fileURL(cik: 9_900_009), withIntermediateDirectories: false)

            // These are not named like a company and are ignored.
            for name in ["notes.txt", "readme.json", "0099.json", "+77.json", ".9900010.json"] {
                try StoreFixtures.write("{}", to: folder.appending(path: name))
            }

            #expect(await store.all() == [valid])
            #expect(await store.load(cik: valid.cik) == valid)
            for cik in 9_900_002...9_900_009 { #expect(await store.load(cik: cik) == nil, "CIK \(cik)") }
        }
    }

    @Test("A file name is a company only when it is exactly <cik>.json")
    func fileNames() {
        #expect(CompanyStore.cik(fromFileName: "9900001.json") == 9_900_001)
        for name in ["9900001.JSON", "9900001.json.tmp", "09900001.json", "+9900001.json", "-5.json", "0.json",
                     "abc.json", ".json", "9900001"] {
            #expect(CompanyStore.cik(fromFileName: name) == nil, "\(name)")
        }
    }

    @Test("A save into a missing nested folder creates it")
    func missingFolder() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let nested = folder.appending(path: "Library/Application Support/Companies", directoryHint: .isDirectory)
            let store = CompanyStore(directory: nested)
            #expect(await store.all().isEmpty)
            #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))  // all() creates nothing
            let snapshot = StoreFixtures.snapshot()
            try await store.save(snapshot)
            #expect(await store.load(cik: snapshot.cik) == snapshot)
        }
    }

    @Test("Saving again replaces the file: the old content is gone, and no other file is left")
    func overwrite() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let old = StoreFixtures.snapshot(
                savedAt: Date(timeIntervalSince1970: 1_797_000_000),
                businessText: BusinessText(text: "OLD-COPY-MARKER Northvale Instruments makes sensors.", words: 6,
                                           truncated: false, foundBy: .heading))
            let new = StoreFixtures.snapshot(savedAt: Date(timeIntervalSince1970: 1_797_400_000),
                                             texts: StoreFixtures.everyText[1], businessText: StoreFixtures.business)
            try await store.save(old)
            try await store.save(new)

            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
                    == ["9900001.json"])
            let bytes = try Data(contentsOf: store.fileURL(cik: new.cik))
            #expect(bytes == (try CompanyStore.encoder().encode(new)))
            #expect(!String(decoding: bytes, as: UTF8.self).contains("OLD-COPY-MARKER"))
            #expect(await store.load(cik: new.cik) == new)
        }
    }

    @Test("A save is atomic: a reader of the old file still reads all of it, and the path holds a new file")
    func overwriteIsAtomic() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let old = StoreFixtures.snapshot(savedAt: Date(timeIntervalSince1970: 1_797_000_000))
            let new = StoreFixtures.snapshot(savedAt: Date(timeIntervalSince1970: 1_797_400_000),
                                             texts: StoreFixtures.everyText[3], businessText: StoreFixtures.business)
            let url = store.fileURL(cik: old.cik)
            try await store.save(old)
            let oldBytes = try Data(contentsOf: url)
            let oldFile = try #require(try StoreFixtures.fileNumber(url))

            // A reader that opened the file before the save. A write in place would truncate the file under it; an
            // atomic save writes a new file and renames it over the path, so the reader keeps the whole old file.
            let reader = try FileHandle(forReadingFrom: url)
            defer { try? reader.close() }
            try await store.save(new)

            #expect(try reader.readToEnd() == oldBytes)
            #expect(try StoreFixtures.fileNumber(url) != oldFile)
            #expect(try Data(contentsOf: url) == (try CompanyStore.encoder().encode(new)))
        }
    }

    @Test("A snapshot that all() would skip is refused, and nothing is written",
          arguments: [(0, 1), (-9_900_001, 1), (StoreFixtures.northvale, 2), (StoreFixtures.northvale, 0)])
    func unlistableRefused(cik: Int, schemaVersion: Int) async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let bad = StoreFixtures.snapshot(cik: cik, schemaVersion: schemaVersion)
            await #expect(throws: CompanyStore.SaveError.notListable(cik: cik, schemaVersion: schemaVersion)) {
                try await store.save(bad)
            }
            #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))

            // Beside a saved copy of the same company, the saved file stays byte-identical.
            let good = StoreFixtures.snapshot()
            try await store.save(good)
            let before = try Data(contentsOf: store.fileURL(cik: good.cik))
            let sameCompany = StoreFixtures.snapshot(schemaVersion: 2)
            await #expect(throws: CompanyStore.SaveError.self) { try await store.save(sameCompany) }
            #expect(try Data(contentsOf: store.fileURL(cik: good.cik)) == before)
            #expect(await store.all() == [good])
            #expect(await store.load(cik: cik) == (cik == good.cik ? good : nil))
        }
    }

    @Test("A snapshot holding a non-finite number is not saved, and the old file stays byte-identical")
    func nonFiniteRefused() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let good = StoreFixtures.snapshot()
            try await store.save(good)
            let before = try Data(contentsOf: store.fileURL(cik: good.cik))
            for value in [Double.nan, .infinity, -.infinity] {
                var copy = good
                copy.metrics[0] = StoreFixtures.computed(.operatingMargin, current: value, previous: 17.1)
                let bad = copy
                await #expect(throws: EncodingError.self) { try await store.save(bad) }
            }
            #expect(try Data(contentsOf: store.fileURL(cik: good.cik)) == before)
        }
    }

    @Test("A version 1 file stays readable, and the store writes the same JSON")
    func versionOneFormat() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let fixture = try RepoFiles.fixture("Store-v1.json")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = CompanyStore(directory: folder)
            try fixture.write(to: store.fileURL(cik: StoreFixtures.northvale))
            #expect(await store.load(cik: StoreFixtures.northvale) == StoreFixtures.golden)

            let written = try CompanyStore.encoder().encode(StoreFixtures.golden)
            let expected = try #require(try JSONSerialization.jsonObject(with: fixture) as? NSDictionary)
            let actual = try #require(try JSONSerialization.jsonObject(with: written) as? NSDictionary)
            #expect(actual == expected)
        }
    }

    @Test("savedAt is stored as seconds since 1970; a fraction of a second comes back within a microsecond")
    func savedAtPrecision() async throws {
        try await StoreFixtures.withTemporaryFolder { folder in
            let store = CompanyStore(directory: folder)
            let savedAt = Date(timeIntervalSinceReferenceDate: 819_100_000.123_456_7)
            try await store.save(StoreFixtures.snapshot(savedAt: savedAt))
            let loaded = try #require(await store.load(cik: StoreFixtures.northvale))
            #expect(abs(loaded.savedAt.timeIntervalSince(savedAt)) < 0.000_001)
        }
    }

    @Test("The app's folder is Application Support/Companies")
    func defaultDirectory() {
        let directory = CompanyStore.defaultDirectory
        #expect(directory.lastPathComponent == "Companies")
        #expect(directory.deletingLastPathComponent().lastPathComponent == "Application Support")
    }
}
