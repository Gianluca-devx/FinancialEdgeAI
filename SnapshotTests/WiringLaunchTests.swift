//
//  WiringLaunchTests.swift
//  SnapshotTests
//
//  The app's wiring at launch: the development launch arguments (`LaunchOptions`), and `AppEnvironment.live()`, which
//  must send no request, keep the company list in Application Support, and apply -snapshotOffline, -snapshotReset and
//  -snapshotSkipWelcome. Every live environment here uses a temporary folder, its own UserDefaults suite and a
//  recording transport, so nothing reaches the SEC or the app's real files.
//

import Foundation
@testable import Snapshot
import Testing

// MARK: - The launch arguments

@Suite("Wiring: launch options")
struct WiringLaunchOptionsTests {

    @Test("No argument leaves every option off")
    func defaults() {
        #expect(LaunchOptions.parse([]) == LaunchOptions())
        #expect(LaunchOptions.parse(["/path/to/Snapshot"]) == LaunchOptions())
        #expect(LaunchOptions() == LaunchOptions(offline: false, skipWelcome: false, reset: false))
    }

    @Test("Each argument followed by YES turns its option on, and only its own")
    func each() {
        #expect(LaunchOptions.parse(["app", "-snapshotOffline", "YES"]) == LaunchOptions(offline: true))
        #expect(LaunchOptions.parse(["app", "-snapshotSkipWelcome", "YES"]) == LaunchOptions(skipWelcome: true))
        #expect(LaunchOptions.parse(["app", "-snapshotReset", "YES"]) == LaunchOptions(reset: true))
    }

    @Test("All three together, in any order, with other arguments between")
    func together() {
        let arguments = ["app", "-snapshotReset", "YES", "-NSDoubleLocalizedStrings", "NO", "-snapshotOffline", "1",
                         "-snapshotSkipWelcome", "true"]
        #expect(LaunchOptions.parse(arguments) == LaunchOptions(offline: true, skipWelcome: true, reset: true))
    }

    @Test("YES, true and 1 in any case are on; NO, false, 0 and other words are off",
          arguments: [("YES", true), ("yes", true), ("True", true), ("1", true), (" YES ", true),
                      ("NO", false), ("false", false), ("0", false), ("Y", false), ("", false)])
    func values(_ value: String, _ isOn: Bool) {
        #expect(LaunchOptions.isOn(value) == isOn)
        #expect(LaunchOptions.parse(["app", "-snapshotOffline", value]).offline == isOn)
    }

    @Test("An argument with no value after it is off; another argument is not its value")
    func missingValue() {
        #expect(LaunchOptions.parse(["app", "-snapshotOffline"]) == LaunchOptions())
        #expect(LaunchOptions.parse(["app", "-snapshotOffline", "-snapshotReset", "YES"])
                == LaunchOptions(reset: true))
    }

    @Test("The last occurrence wins, as in the argument domain of UserDefaults")
    func lastWins() {
        #expect(LaunchOptions.parse(["app", "-snapshotOffline", "YES", "-snapshotOffline", "NO"]).offline == false)
        #expect(LaunchOptions.parse(["app", "-snapshotOffline", "NO", "-snapshotOffline", "YES"]).offline == true)
    }

    @Test("The names are matched exactly")
    func exactNames() {
        #expect(LaunchOptions.parse(["app", "-snapshotoffline", "YES"]) == LaunchOptions())
        #expect(LaunchOptions.parse(["app", "snapshotOffline", "YES"]) == LaunchOptions())
        #expect(LaunchOptions.parse(["app", "-snapshotOfflineMode", "YES"]) == LaunchOptions())
    }
}

// MARK: - The live environment

/// Records every request the SEC client sends, and answers none.
actor WiringRequestRecorder {
    private(set) var urls: [URL] = []

    func record(_ request: URLRequest) {
        if let url = request.url { urls.append(url) }
    }

    /// A transport that records the request, then fails as a server error would.
    nonisolated var transport: SECClient.Transport {
        { request in
            await self.record(request)
            throw URLError(.badServerResponse)
        }
    }
}

@Suite("Wiring: the live environment", .timeLimit(.minutes(1)))
@MainActor
struct WiringLiveEnvironmentTests {

    struct Setup {
        let environment: AppEnvironment
        let recorder: WiringRequestRecorder
        let base: URL
        let defaults: UserDefaults
    }

    static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "WiringTests-\(UUID().uuidString)",
                                                          directoryHint: .isDirectory)
    }

    func make(_ arguments: [String] = ["app"], base: URL = temporaryFolder(),
              defaults: UserDefaults? = nil) throws -> Setup {
        let suite = try #require(UserDefaults(suiteName: "WiringTests.\(UUID().uuidString)"))
        let defaults = defaults ?? suite
        let recorder = WiringRequestRecorder()
        let environment = AppEnvironment.live(arguments: arguments, transport: recorder.transport,
                                              baseDirectory: base, defaults: defaults)
        return Setup(environment: environment, recorder: recorder, base: base, defaults: defaults)
    }

    @Test("Building the live environment sends no request, and the company list is not refreshed")
    func noRequest() async throws {
        let setup = try make()
        await setup.environment.library.load()
        try await Task.sleep(for: .milliseconds(300))
        #expect(await setup.recorder.urls.isEmpty)
        #expect(await setup.environment.directory.state() == .empty)
        #expect(setup.environment.library.isLoaded)
        #expect(setup.environment.library.companies.isEmpty)
        #expect(setup.environment.options == LaunchOptions())
    }

    @Test("Online, the environment follows the network path and its one client uses the given transport")
    func online() async throws {
        let setup = try make()
        #expect(setup.environment.connectivity is NetworkMonitor)
        #expect(setup.environment.client is SECClient)
        // The client is the one the builder and the company list use: a request through it reaches the transport.
        await #expect(throws: SECError.self) {
            _ = try await setup.environment.client.data(from: SECEndpoints.tickers)
        }
        #expect(await setup.recorder.urls == [SECEndpoints.tickers])
    }

    @Test("-snapshotOffline YES: the phone counts as offline and no request leaves the app")
    func offline() async throws {
        let setup = try make(["app", "-snapshotOffline", "YES"])
        #expect(setup.environment.options.offline)
        #expect(setup.environment.connectivity.isOnline == false)
        #expect(!(setup.environment.connectivity is NetworkMonitor))
        await #expect(throws: SECError.offline) {
            _ = try await setup.environment.client.data(from: SECEndpoints.tickers)
        }
        // The company list, offline with no cache, says so (Search's "Connect to the internet once…").
        #expect(await setup.environment.directory.refresh(online: setup.environment.connectivity.isOnline)
                == .failed(.offline))
        #expect(await setup.recorder.urls.isEmpty)
    }

    @Test("-snapshotReset YES deletes the saved companies and the Welcome flag, and keeps the company list")
    func reset() async throws {
        let base = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let defaults = try #require(UserDefaults(suiteName: "WiringTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: RootView.welcomeKey)

        // A saved company and a cached list, written where the live environment keeps them.
        let store = CompanyStore(directory: AppEnvironment.companiesDirectory(in: base))
        try await store.save(PreviewSamples.northvale())
        let list = AppEnvironment.companyListDirectory(in: base)
        try FileManager.default.createDirectory(at: list, withIntermediateDirectories: true)
        let cached = list.appending(path: TickerDirectory.cacheFileName)
        try Data("{}".utf8).write(to: cached)
        #expect(await store.all().count == 1)

        let setup = try make(["app", "-snapshotReset", "YES"], base: base, defaults: defaults)
        await setup.environment.library.load()
        #expect(setup.environment.library.companies.isEmpty)
        #expect(await setup.environment.store.all().isEmpty)
        #expect(defaults.object(forKey: RootView.welcomeKey) == nil)
        #expect(FileManager.default.fileExists(atPath: cached.path(percentEncoded: false)))
    }

    @Test("Without -snapshotReset the saved companies are loaded into the Library at launch")
    func loadsSaved() async throws {
        let base = Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let store = CompanyStore(directory: AppEnvironment.companiesDirectory(in: base))
        try await store.save(PreviewSamples.northvale())

        let setup = try make(base: base)
        await setup.environment.library.load()
        #expect(setup.environment.library.contains(cik: PreviewSamples.northvaleCIK))
        #expect(await setup.recorder.urls.isEmpty)
    }

    @Test("-snapshotSkipWelcome YES marks the Welcome screen as seen; after a reset in the same launch too")
    func skipWelcome() throws {
        let setup = try make(["app", "-snapshotSkipWelcome", "YES"])
        #expect(setup.defaults.bool(forKey: RootView.welcomeKey))

        let both = try make(["app", "-snapshotReset", "YES", "-snapshotSkipWelcome", "YES"])
        #expect(both.defaults.bool(forKey: RootView.welcomeKey))

        let neither = try make()
        #expect(neither.defaults.object(forKey: RootView.welcomeKey) == nil)
    }

    @Test("The saved companies live where CompanyStore says; the company list in Application Support, not Caches")
    func folders() {
        let support = URL.applicationSupportDirectory
        #expect(AppEnvironment.companiesDirectory(in: support) == CompanyStore.defaultDirectory)
        let list = AppEnvironment.companyListDirectory(in: support).standardizedFileURL.path(percentEncoded: false)
        #expect(list.hasPrefix(support.standardizedFileURL.path(percentEncoded: false)))
        #expect(!list.contains("/Caches/"))
        #expect(AppEnvironment.companyListDirectory(in: support) != CompanyStore.defaultDirectory)
    }
}
