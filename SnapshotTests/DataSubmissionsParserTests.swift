//
//  DataSubmissionsParserTests.swift
//  SnapshotTests
//
//  SubmissionsParser (spec Logic, Contracts > FilerProfile, Tests > Parsers): the latest annual report, foreign filers,
//  funds, no annual report, the industry, and malformed files. Made-up filers in the SEC's format.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Data: SubmissionsParser")
struct DataSubmissionsParserTests {

    /// A minimal submissions file whose `recent` lists `forms`, newest first. Annual and quarterly forms get a report
    /// date; filing dates run back one week per row from 2026-03-27.
    static func submissions(forms: [String], sicDescription: Any? = "Surgical & Medical Instruments & Apparatus",
                            cik: Any = "0009900102", reportDate: (Int, String) -> String = { _, form in
                                form.hasPrefix("10-") || form.hasPrefix("20-F") || form.hasPrefix("40-F")
                                    || form.hasPrefix("N-CSR") ? "2025-12-31" : ""
                            }) -> Data {
        let start = SECDate.parse("2026-03-27")!
        let rows = forms.indices
        var file: [String: Any] = [
            "cik": cik,
            "name": "Northwick Biolabs Corp",
            "tickers": ["NWBL"],
            "exchanges": ["NYSE"],
            "filings": [
                "recent": [
                    "accessionNumber": rows.map { String(format: "0009900102-26-%06d", 100 - $0) },
                    "filingDate": rows.map { row in
                        let date = SECDate.calendar.date(byAdding: .day, value: -7 * row, to: start)!
                        let parts = SECDate.calendar.dateComponents([.year, .month, .day], from: date)
                        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
                    },
                    "reportDate": rows.map { reportDate($0, forms[$0]) },
                    "form": forms,
                    "isXBRL": forms.map { $0.hasPrefix("10-") ? 1 : 0 },
                    "primaryDocument": rows.map { "nwbl-doc\($0).htm" },
                ] as [String: Any],
                "files": [Any](),
            ] as [String: Any],
        ]
        if let sicDescription { file["sicDescription"] = sicDescription }
        return try! JSONSerialization.data(withJSONObject: file)
    }

    static func profile(_ forms: [String]) throws -> FilerProfile {
        try SubmissionsParser.parse(submissions(forms: forms))
    }

    // MARK: - The latest annual report

    @Test("A 10-K filer: the first 10-K wins over a newer 10-K/A, with every field read")
    func tenK() throws {
        let profile = try SubmissionsParser.parse(RepoFiles.fixture("Data-submissions-10k.json"))
        #expect(profile.cik == 9900101)
        #expect(profile.name == "Northvale Instruments, Inc.")
        #expect(profile.tickers == ["NVLI", "NVLIW"])
        #expect(profile.exchanges == ["Nasdaq"])
        #expect(profile.industry == "Measuring & Controlling Devices, NEC")
        #expect(profile.foreignAnnualForm == nil)
        #expect(!profile.isFund)

        let filing = try #require(profile.latestAnnual)
        #expect(filing == AnnualFiling(form: "10-K", accession: "0009900101-26-000004",
                                       filingDate: SECDate.parse("2026-02-24")!, reportDate: SECDate.parse("2025-12-31")!,
                                       primaryDocument: "nvli-20251231.htm", isXBRL: true))
        #expect(SECDate.format(filing.filingDate) == "Feb 24, 2026")
    }

    @Test("Only a 10-K/A: it is the latest annual report")
    func amendmentOnly() throws {
        let profile = try Self.profile(["8-K", "10-K/A", "10-Q"])
        #expect(profile.latestAnnual?.form == "10-K/A")
        #expect(profile.latestAnnual?.accession == "0009900102-26-000099")
        #expect(profile.foreignAnnualForm == nil)
        #expect(!profile.isFund)
    }

    @Test("10-KT and 10-KT/A count, the first in the list when there is no 10-K", arguments: [
        (["10-KT/A", "10-Q", "10-KT"], "10-KT/A"),
        (["8-K", "10-KT", "10-KT/A"], "10-KT"),
        (["10-KT/A", "10-K/A", "10-KT"], "10-KT/A"),
        (["10-KT", "10-K"], "10-K"),
    ])
    func transition(forms: [String], expected: String) throws {
        #expect(try Self.profile(forms).latestAnnual?.form == expected)
    }

    @Test("The isXBRL flag is read from its 0/1 array")
    func xbrlFlag() throws {
        let data = Self.submissions(forms: ["10-K"]).replacingFirst(#""isXBRL":[1]"#, with: #""isXBRL":[0]"#)
        #expect(try SubmissionsParser.parse(data).latestAnnual?.isXBRL == false)
        #expect(try Self.profile(["10-K"]).latestAnnual?.isXBRL == true)
    }

    @Test("An annual row with an unreadable date is skipped for the next one")
    func unreadableRow() throws {
        let data = Self.submissions(forms: ["10-K", "10-Q", "10-K"]) { row, form in
            row == 0 ? "" : (form.hasPrefix("10-") ? "2024-12-31" : "")
        }
        let profile = try SubmissionsParser.parse(data)
        #expect(profile.latestAnnual?.accession == "0009900102-26-000098")
        #expect(profile.latestAnnual?.reportDate == SECDate.parse("2024-12-31"))
    }

    // MARK: - Foreign filers

    @Test("A 20-F or 40-F (or its amendment) before any 10-K family form is the foreign annual form", arguments: [
        (["6-K", "20-F", "10-K"], "20-F" as String?, "10-K" as String?),
        (["20-F/A", "20-F"], "20-F", nil),
        (["40-F/A", "6-K"], "40-F", nil),
        (["40-F", "10-K/A"], "40-F", "10-K/A"),
        (["10-K", "20-F"], nil, "10-K"),
        (["10-KT", "6-K", "40-F"], nil, "10-KT"),
    ])
    func foreign(forms: [String], foreign: String?, annual: String?) throws {
        let profile = try Self.profile(forms)
        #expect(profile.foreignAnnualForm == foreign)
        #expect(profile.latestAnnual?.form == annual)
        #expect(!profile.isFund)
    }

    // MARK: - Funds and no annual report

    @Test("A fund: no 10-K family form and N-CSR, N-CSRS, N-CEN or NPORT-P; an empty industry is nil")
    func fund() throws {
        let profile = try SubmissionsParser.parse(RepoFiles.fixture("Data-submissions-fund.json"))
        #expect(profile.isFund)
        #expect(profile.latestAnnual == nil)
        #expect(profile.foreignAnnualForm == nil)
        #expect(profile.industry == nil)
        #expect(profile.cik == 9900107)
    }

    @Test("Each fund form alone marks a fund", arguments: ["N-CSR", "N-CSRS", "N-CEN", "NPORT-P"])
    func fundForms(form: String) throws {
        #expect(try Self.profile(["497", form, "8-K"]).isFund)
    }

    @Test("A fund form beside a 10-K family form is not a fund")
    func fundWithTenK() throws {
        let profile = try Self.profile(["N-CSR", "10-K"])
        #expect(!profile.isFund)
        #expect(profile.latestAnnual?.form == "10-K")
    }

    @Test("No annual report: no annual filing, no foreign form, not a fund")
    func noAnnual() throws {
        let profile = try Self.profile(["8-K", "S-1", "10-Q", "424B4"])
        #expect(profile.latestAnnual == nil)
        #expect(profile.foreignAnnualForm == nil)
        #expect(!profile.isFund)

        let empty = try Self.profile([])
        #expect(empty.latestAnnual == nil && !empty.isFund && empty.foreignAnnualForm == nil)
    }

    // MARK: - Fields

    @Test("An empty, blank, null or missing sicDescription gives no industry",
          arguments: ["empty", "blank", "null", "missing"])
    func emptyIndustry(kind: String) throws {
        let value: Any? = switch kind {
        case "empty": ""
        case "blank": "   "
        case "null": NSNull()
        default: nil
        }
        let data = Self.submissions(forms: ["10-K"], sicDescription: value)
        #expect(try SubmissionsParser.parse(data).industry == nil)
    }

    @Test("A CIK written as a number is read too")
    func numericCIK() throws {
        #expect(try SubmissionsParser.parse(Self.submissions(forms: ["10-K"], cik: 9900102)).cik == 9900102)
        #expect(try SubmissionsParser.parse(Self.submissions(forms: ["10-K"])).cik == 9900102)
    }

    // MARK: - Malformed files

    @Test("A file that is not a submissions file is bad data", arguments: [
        "<html>Not found</html>", "[]", "{}", #"{"cik":"0009900102","name":"Northwick Biolabs Corp"}"#,
        #"{"cik":"0009900102","name":"Northwick Biolabs Corp","filings":{"recent":{}}}"#,
    ])
    func malformed(text: String) {
        #expect(throws: SECError.badData) { try SubmissionsParser.parse(Data(text.utf8)) }
    }

    @Test("Parallel arrays of different lengths, or a CIK that is not a number, are bad data")
    func inconsistent() {
        let short = Self.submissions(forms: ["10-K", "8-K"])
            .replacingFirst(#""primaryDocument":["nwbl-doc0.htm","nwbl-doc1.htm"]"#, with: #""primaryDocument":["nwbl-doc0.htm"]"#)
        #expect(throws: SECError.badData) { try SubmissionsParser.parse(short) }
        #expect(throws: SECError.badData) {
            try SubmissionsParser.parse(Self.submissions(forms: ["10-K"], cik: "CIK-unknown"))
        }
    }
}

extension Data {
    /// The same JSON with the first occurrence of `target` replaced; it fails the test when `target` is absent.
    fileprivate func replacingFirst(_ target: String, with replacement: String) -> Data {
        let text = String(decoding: self, as: UTF8.self)
        guard let range = text.range(of: target) else {
            Issue.record("\(target) not found in \(text)")
            return self
        }
        return Data(text.replacingCharacters(in: range, with: replacement).utf8)
    }
}
