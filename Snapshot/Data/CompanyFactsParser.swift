//
//  CompanyFactsParser.swift
//  Snapshot
//
//  Reads the companyfacts file, leniently, keeping only us-gaap (spec Logic). Stub until Step 3.
//

import Foundation

nonisolated enum CompanyFactsParser {
    /// Throws `SECError.badData` when the file is not a companyfacts file.
    static func parse(_ data: Data) throws -> CompanyFacts {
        fatalError("Step 3")
    }
}
