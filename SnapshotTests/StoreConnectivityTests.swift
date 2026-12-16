//
//  StoreConnectivityTests.swift
//  SnapshotTests
//
//  FixedConnectivity toggles and is observable. NetworkMonitor is only constructed, started and stopped: its state
//  comes from the system's network path, which a unit test does not control.
//

import Foundation
import Observation
@testable import Snapshot
import Synchronization
import Testing

/// Counts observation callbacks, which may arrive on any thread.
nonisolated final class StoreChangeCounter: Sendable {
    private let value = Mutex(0)
    func increment() { value.withLock { $0 += 1 } }
    var count: Int { value.withLock { $0 } }
}

@Suite("Store: connectivity")
@MainActor
struct StoreConnectivityTests {

    @Test("FixedConnectivity starts online by default and toggles")
    func fixedToggles() {
        #expect(FixedConnectivity().isOnline)
        let connectivity = FixedConnectivity(isOnline: false)
        #expect(!connectivity.isOnline)
        connectivity.isOnline = true
        #expect(connectivity.isOnline)
        connectivity.isOnline = false
        #expect(!connectivity.isOnline)
    }

    @Test("A change of FixedConnectivity reaches its observers")
    func fixedIsObservable() {
        let connectivity = FixedConnectivity(isOnline: true)
        let changes = StoreChangeCounter()
        withObservationTracking {
            _ = connectivity.isOnline
        } onChange: {
            changes.increment()
        }
        #expect(changes.count == 0)
        connectivity.isOnline = false
        #expect(changes.count == 1)
    }

    @Test("FixedConnectivity is a Connectivity")
    func fixedConforms() {
        let connectivity: any Connectivity = FixedConnectivity(isOnline: false)
        #expect(!connectivity.isOnline)
    }

    @Test("NetworkMonitor starts online, and starts and stops without trouble")
    func monitorLifecycle() async {
        let monitor = NetworkMonitor()
        #expect(monitor.isOnline)
        monitor.start()
        monitor.start()  // a second start while running does nothing
        await Task.yield()
        monitor.stop()
        monitor.stop()
        monitor.start()
        await Task.yield()
        monitor.stop()
        let connectivity: any Connectivity = monitor
        _ = connectivity.isOnline
    }

    @Test("A started NetworkMonitor is released when nothing else holds it")
    func monitorIsReleased() {
        weak var released: NetworkMonitor?
        do {
            let monitor = NetworkMonitor()
            monitor.start()
            released = monitor
        }
        #expect(released == nil)
    }
}
