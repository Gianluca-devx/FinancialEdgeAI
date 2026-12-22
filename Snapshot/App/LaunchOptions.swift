//
//  LaunchOptions.swift
//  Snapshot
//
//  The development launch arguments (Debug builds only; a Release build ignores them). They exist for the simulator
//  run, where the network can't be switched off from the app and a clean first launch is needed:
//  - `-snapshotOffline YES`: the app behaves as if the phone were offline (no request leaves it);
//  - `-snapshotSkipWelcome YES`: the Welcome screen counts as seen;
//  - `-snapshotReset YES`: the saved companies and the Welcome flag are deleted before the app starts.
//  The values follow the argument domain of UserDefaults: YES, true or 1 turn an option on; anything else leaves it off.
//

import Foundation

nonisolated struct LaunchOptions: Equatable, Sendable {
    var offline = false
    var skipWelcome = false
    var reset = false

    static let offlineArgument = "-snapshotOffline"
    static let skipWelcomeArgument = "-snapshotSkipWelcome"
    static let resetArgument = "-snapshotReset"

    init(offline: Bool = false, skipWelcome: Bool = false, reset: Bool = false) {
        self.offline = offline
        self.skipWelcome = skipWelcome
        self.reset = reset
    }

    /// Reads the options from the process's arguments. An argument counts only when a value follows it; the last
    /// occurrence wins, as in the argument domain of UserDefaults.
    static func parse(_ arguments: [String]) -> LaunchOptions {
        LaunchOptions(offline: flag(offlineArgument, in: arguments),
                      skipWelcome: flag(skipWelcomeArgument, in: arguments),
                      reset: flag(resetArgument, in: arguments))
    }

    private static func flag(_ name: String, in arguments: [String]) -> Bool {
        guard let index = arguments.lastIndex(of: name), arguments.indices.contains(index + 1) else { return false }
        return isOn(arguments[index + 1])
    }

    /// YES, true and 1 (any case) are on.
    static func isOn(_ value: String) -> Bool {
        ["yes", "true", "1"].contains(value.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
