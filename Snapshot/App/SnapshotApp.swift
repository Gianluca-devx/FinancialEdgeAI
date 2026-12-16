//
//  SnapshotApp.swift
//  Snapshot
//
//  The app's entry point. Under a test host it starts no services (spec D1).
//

import SwiftUI

@main
struct SnapshotApp: App {
    /// True when the app is the host of a unit-test run.
    static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        WindowGroup {
            if Self.isTestHost {
                Color.clear
            } else {
                RootView()
            }
        }
    }
}
