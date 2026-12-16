//
//  MetricEngine.swift
//  Snapshot
//
//  Applies the reading rules of spec D3 to every reported metric, then the computed ones (D4). Stub until Step 3.
//

import Foundation

nonisolated enum MetricEngine {
    /// Every metric, reported and computed, for the filing's fiscal year. No value is non-finite.
    static func report(facts: CompanyFacts, filing: AnnualFiling) -> MetricReport {
        fatalError("Step 3")
    }
}
