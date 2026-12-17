//
//  Copy+ViewsB.swift
//  Snapshot
//
//  Strings the snapshot, number detail and All numbers views need that `Copy` does not have yet. Kept here so the
//  views hold no literal English; to be moved into Presentation/Copy.swift (and `Copy.allConstants`) at integration.
//

import Foundation

nonisolated extension Copy {

    /// The axes of the number detail's chart, read by VoiceOver's audio graph.
    nonisolated enum ChartAxis {
        /// The categories of the chart: one bar per fiscal year.
        static let fiscalYear = "Fiscal year"
    }
}
