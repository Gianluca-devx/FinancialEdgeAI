//
//  SnapshotApp.swift
//  Snapshot
//
//  The app's entry point. Under a test host it starts no services (spec D1); otherwise it builds the app's services
//  once (`AppEnvironment.live()`) and shows the RootView.
//

import SwiftUI

@main
struct SnapshotApp: App {
    /// True when the app is the host of a unit-test run.
    static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// The app's services, built once; nil under a test host.
    @State private var environment: AppEnvironment? = SnapshotApp.isTestHost ? nil : AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            if let environment {
                RootView(environment: environment)
            } else {
                Color.clear
            }
        }
    }
}
