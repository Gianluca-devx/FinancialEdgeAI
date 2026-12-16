//
//  SECEndpoints.swift
//  Snapshot
//
//  The SEC's public URLs (spec "What we know").
//

import Foundation

nonisolated enum SECEndpoints {
    static let tickers = URL(string: "https://www.sec.gov/files/company_tickers_exchange.json")!

    static func submissions(cik: Int) -> URL {
        URL(string: "https://data.sec.gov/submissions/CIK\(paddedCIK(cik)).json")!
    }

    static func companyFacts(cik: Int) -> URL {
        URL(string: "https://data.sec.gov/api/xbrl/companyfacts/CIK\(paddedCIK(cik)).json")!
    }

    /// The primary document of a filing: the accession without dashes, then the file name.
    static func document(cik: Int, accession: String, primaryDocument: String) -> URL {
        let folder = accession.replacingOccurrences(of: "-", with: "")
        let file = primaryDocument.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? primaryDocument
        return URL(string: "https://www.sec.gov/Archives/edgar/data/\(cik)/\(folder)/\(file)")!
    }

    /// The CIK as 10 digits, zero-padded.
    static func paddedCIK(_ cik: Int) -> String {
        let digits = String(cik)
        return String(repeating: "0", count: max(0, 10 - digits.count)) + digits
    }
}
