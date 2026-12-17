//
//  NetworkMonitor.swift
//  Snapshot
//
//  Whether the phone is online (spec D7): `NWPathMonitor` read as an async sequence in a main-actor task, with no
//  `pathUpdateHandler`, so `isOnline` only ever changes on the main actor.
//

import Network
import Observation

@MainActor @Observable
final class NetworkMonitor: Connectivity {

    /// True at start, until the first path says otherwise.
    private(set) var isOnline = true

    @ObservationIgnored private var task: Task<Void, Never>?

    init() {}

    /// Starts following the network path. Calling it again while it runs does nothing.
    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            for await path in NWPathMonitor() {
                guard !Task.isCancelled, let self else { return }
                let online = path.status == .satisfied
                if self.isOnline != online { self.isOnline = online }
            }
        }
    }

    /// Stops following the network path; `isOnline` keeps its last value.
    func stop() {
        task?.cancel()
        task = nil
    }

    isolated deinit {
        task?.cancel()
    }
}
