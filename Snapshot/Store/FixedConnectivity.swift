//
//  FixedConnectivity.swift
//  Snapshot
//
//  A `Connectivity` whose state is set by hand, for previews and tests.
//

import Observation

@MainActor @Observable
final class FixedConnectivity: Connectivity {

    var isOnline: Bool

    init(isOnline: Bool = true) {
        self.isOnline = isOnline
    }
}
