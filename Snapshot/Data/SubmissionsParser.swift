//
//  SubmissionsParser.swift
//  Snapshot
//
//  Reads the submissions file into a FilerProfile (spec Logic, FilerProfile rules).
//

import Foundation

nonisolated enum SubmissionsParser {

    /// The annual-report forms that count (spec D3 rule 1).
    static let annualForms: Set<String> = ["10-K", "10-K/A", "10-KT", "10-KT/A"]
    /// The annual forms of foreign filers, each with its amendment, and the form it counts as.
    static let foreignForms: [String: String] = ["20-F": "20-F", "20-F/A": "20-F", "40-F": "40-F", "40-F/A": "40-F"]
    /// The forms that mark a fund (when there is no 10-K family form).
    static let fundForms: Set<String> = ["N-CSR", "N-CSRS", "N-CEN", "NPORT-P"]

    /// Throws `SECError.badData` when the file is not a submissions file: not JSON, no `cik` or `name`, no
    /// `filings.recent`, a missing parallel array (`form`, `accessionNumber`, `filingDate`, `reportDate`,
    /// `primaryDocument`, `isXBRL`), or arrays of different lengths.
    static func parse(_ data: Data) throws -> FilerProfile {
        let raw: RawSubmissions
        do {
            raw = try JSONDecoder().decode(RawSubmissions.self, from: data)
        } catch {
            throw SECError.badData
        }
        guard let cik = raw.cik.value, cik > 0 else { throw SECError.badData }
        let recent = raw.filings.recent
        let count = recent.form.count
        guard [recent.accessionNumber.count, recent.filingDate.count, recent.reportDate.count,
               recent.primaryDocument.count, recent.isXBRL.count].allSatisfy({ $0 == count })
        else { throw SECError.badData }

        let forms = recent.form.map { ($0 ?? "").trimmingCharacters(in: .whitespaces) }
        let firstAnnualIndex = forms.firstIndex { annualForms.contains($0) }
        let firstForeignIndex = forms.firstIndex { foreignForms[$0] != nil }

        // A row counts as the latest annual report only if it can be read in full.
        func filing(at index: Int) -> AnnualFiling? {
            guard let accession = recent.accessionNumber[index]?.trimmingCharacters(in: .whitespaces),
                  !accession.isEmpty,
                  let filed = recent.filingDate[index].flatMap(SECDate.parse),
                  let report = recent.reportDate[index].flatMap(SECDate.parse)
            else { return nil }
            return AnnualFiling(form: forms[index], accession: accession, filingDate: filed, reportDate: report,
                                primaryDocument: recent.primaryDocument[index] ?? "",
                                isXBRL: recent.isXBRL[index].value)
        }
        let latestAnnual = forms.indices.lazy.filter { forms[$0] == "10-K" }.compactMap(filing).first
            ?? forms.indices.lazy.filter { annualForms.contains(forms[$0]) && forms[$0] != "10-K" }
                .compactMap(filing).first

        var foreignAnnualForm: String?
        if let firstForeignIndex, firstAnnualIndex.map({ firstForeignIndex < $0 }) ?? true {
            foreignAnnualForm = foreignForms[forms[firstForeignIndex]]
        }

        let isFund = firstAnnualIndex == nil && forms.contains { fundForms.contains($0) }
        let industry = raw.sicDescription?.trimmingCharacters(in: .whitespacesAndNewlines)

        return FilerProfile(
            cik: cik,
            name: raw.name,
            tickers: (raw.tickers ?? []).compactMap { $0 },
            exchanges: (raw.exchanges ?? []).compactMap { $0 },
            industry: industry?.isEmpty == false ? industry : nil,
            latestAnnual: latestAnnual,
            foreignAnnualForm: foreignAnnualForm,
            isFund: isFund)
    }

    // MARK: - The file's shape (only the fields used)

    private nonisolated struct RawSubmissions: Decodable {
        let cik: LenientInt
        let name: String
        let tickers: [String?]?
        let exchanges: [String?]?
        let sicDescription: String?
        let filings: Filings

        nonisolated struct Filings: Decodable {
            let recent: Recent
        }

        /// Parallel arrays, newest filing first.
        nonisolated struct Recent: Decodable {
            let form: [String?]
            let accessionNumber: [String?]
            let filingDate: [String?]
            let reportDate: [String?]
            let primaryDocument: [String?]
            let isXBRL: [LenientFlag]
        }
    }

    /// The CIK, written as a string of digits ("0009900011"-style) or as a number.
    private nonisolated struct LenientInt: Decodable {
        let value: Int?

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let int = try? container.decode(Int.self) {
                value = int
            } else if let string = try? container.decode(String.self) {
                value = Int(string.trimmingCharacters(in: .whitespaces))
            } else {
                value = nil
            }
        }
    }

    /// 0 or 1 (or a JSON boolean); anything else is false.
    private nonisolated struct LenientFlag: Decodable {
        let value: Bool

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let int = try? container.decode(Int.self) {
                value = int != 0
            } else if let bool = try? container.decode(Bool.self) {
                value = bool
            } else {
                value = false
            }
        }
    }
}
