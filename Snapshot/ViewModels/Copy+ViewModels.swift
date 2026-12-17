//
//  Copy+ViewModels.swift
//  Snapshot
//
//  The one string the view models need that `Copy` does not have yet. To be moved into Copy.swift (and its advice-word
//  scan) by the integration step.
//

import Foundation

nonisolated extension Copy {

    nonisolated enum Company {
        /// The name in an edge state when nothing is known of the company yet ("This company isn't on this iPhone yet…").
        static let unknownName = "This company"
    }
}
