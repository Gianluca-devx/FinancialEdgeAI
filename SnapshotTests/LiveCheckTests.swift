//
//  LiveCheckTests.swift
//  SnapshotTests
//
//  The live check of the spec, on the simulator, counts only. It runs only with TEST_RUNNER_SNAPSHOT_LIVE=1, and then it
//  fails, rather than skips, when the private draw file is missing. It reads the CIKs of the git-ignored
//  RealSet/snapshot-live/draw.json, builds each filer from the live SEC data with the app's own client, builder and writer,
//  and writes its results to the same git-ignored folder: results.json (counts and kinds per filer) and out/<cik>.json
//  (the built snapshot, texts included, for the number check and for reading by hand). Nothing here is committed but this
//  file, which holds no company data.
//

import Foundation
import Testing
@testable import Snapshot

@Suite("Live check (TEST_RUNNER_SNAPSHOT_LIVE=1)", .serialized)
struct LiveCheckTests {
    static var enabled: Bool { ProcessInfo.processInfo.environment["SNAPSHOT_LIVE"] == "1" }

    nonisolated struct Draw: Decodable {
        nonisolated struct Entry: Decodable { let cik: Int; let groups: [String] }
        let draw: [Entry]
    }

    nonisolated struct Record: Encodable {
        let index: Int
        let cik: Int
        let groups: [String]
        var built = false
        var error: String?
        var reportedPresent = 0
        var computedPresent = 0
        var missing: [String: String] = [:]          // metric key → reason kind
        var historyPoints: [String: Int] = [:]
        var historyBroken: [String] = []
        var item1: String?                           // heading, fallback, notFound, or an error
        var item1Words: Int?
        var item1Truncated: Bool?
        var openingLinesFound: Bool?
        var openingLinesWords: Int?
        var writer: String?
        var overview: String?
        var business: String?
        var seconds: Double = 0
    }

    @Test("Each drawn filer, built from the live SEC data", .enabled(if: LiveCheckTests.enabled),
          .timeLimit(.minutes(30)))
    func drawnFilers() async throws {
        // The private folder: TEST_RUNNER_SNAPSHOT_LIVE_DIR when the check runs from a worktree (RealSet/ is git-ignored,
        // so a worktree has none), otherwise the repository's own RealSet/snapshot-live.
        let folder = ProcessInfo.processInfo.environment["SNAPSHOT_LIVE_DIR"].map { URL(fileURLWithPath: $0) }
            ?? RepoFiles.url("RealSet/snapshot-live")
        guard let data = try? Data(contentsOf: folder.appending(path: "draw.json")) else {
            Issue.record("The live check is enabled but draw.json is missing from \(folder.path).")
            return
        }
        let draw = try JSONDecoder().decode(Draw.self, from: data)
        let out = folder.appending(path: "out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let builder = SnapshotBuilder(client: SECClient())
        let writer = AppleSectionWriter()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        var records: [Record] = []
        for (index, entry) in draw.draw.enumerated() {
            var record = Record(index: index, cik: entry.cik, groups: entry.groups)
            let start = ContinuousClock.now
            do {
                let listing = CompanyListing(cik: entry.cik, name: "", tickers: [], exchange: nil)
                var snapshot = try await builder.numbers(for: listing)
                record.built = true
                for metric in snapshot.metrics {
                    if metric.current != nil {
                        if metric.isComputed { record.computedPresent += 1 } else { record.reportedPresent += 1 }
                        record.historyPoints[metric.key.rawValue] = metric.history.count
                        if metric.historyBroken { record.historyBroken.append(metric.key.rawValue) }
                    } else if let reason = metric.missing {
                        record.missing[metric.key.rawValue] = Self.kind(of: reason)
                    }
                }
                do {
                    let business = try await builder.businessText(for: snapshot)
                    snapshot.businessText = business
                    record.item1 = business?.foundBy.rawValue ?? "notFound"
                    record.item1Words = business?.words
                    record.item1Truncated = business?.truncated
                    if let business {
                        let opening = OpeningLines.text(from: business)
                        record.openingLinesFound = opening != nil
                        record.openingLinesWords = opening.map { SectionLength.wordCount($0) }
                    }
                    switch writer.availability {
                    case .available: record.writer = "available"
                    case .unavailable(let reason): record.writer = reason.rawValue
                    }
                    snapshot.texts = await builder.texts(from: business, writer: writer)
                    record.overview = snapshot.texts.overview.map(Self.kind(of:))
                    record.business = snapshot.texts.business.map(Self.kind(of:))
                } catch {
                    record.item1 = "error: \(error)"
                }
                try encoder.encode(snapshot).write(to: out.appending(path: "\(entry.cik).json"), options: .atomic)
            } catch {
                record.error = "\(error)"
            }
            record.seconds = (ContinuousClock.now - start) / .seconds(1)
            records.append(record)
        }
        try encoder.encode(records).write(to: folder.appending(path: "results.json"), options: .atomic)
        #expect(records.count == draw.draw.count)
    }

    static func kind(of reason: MissingReason) -> String {
        switch reason {
        case .notInFiling: "notInFiling"
        case .otherCurrency: "otherCurrency"
        case .inputMissing: "inputMissing"
        case .divisorZero: "divisorZero"
        case .negativeEquity: "negativeEquity"
        }
    }

    static func kind(of text: SectionText) -> String {
        switch text {
        case .written(_, let shortened): shortened ? "written, shortened" : "written"
        case .notStated: "notStated"
        case .openingLines: "openingLines"
        case .waitingForAppleIntelligence: "waitingForAppleIntelligence"
        case .descriptionNotFound: "descriptionNotFound"
        case .failed: "failed"
        }
    }
}
