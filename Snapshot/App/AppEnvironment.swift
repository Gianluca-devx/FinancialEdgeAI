//
//  AppEnvironment.swift
//  Snapshot
//
//  The app's services, built once at launch and kept for the app's lifetime (spec, Files: App; D2, D6, D7): the one
//  SEC client, the saved companies' store, the company list, Apple's section writer, the builder, the online state,
//  the Library and the BuildCoordinator. The screens take what they need from it.
//
//  Building it touches no network. The company list is refreshed by Search's `start()`; the Library reads the saved
//  files from disk at launch.
//

import Foundation
import os

@MainActor
final class AppEnvironment {

    /// The one SEC client of the app (spec D2): every request goes through it, spaced 125 ms apart.
    let client: any SECFetching
    let store: any CompanyStoring
    let directory: any CompanyDirectory
    let writer: any SectionWriter
    let builder: any SnapshotBuilding
    let connectivity: any Connectivity
    let library: Library
    let coordinator: BuildCoordinator
    /// Where the Welcome flag lives (`RootView.welcomeKey`).
    let defaults: UserDefaults
    /// The development options this launch was started with (always the defaults in a Release build).
    let options: LaunchOptions

    private nonisolated static let logger = Logger(subsystem: "GianlucaPascarella.Dev.Snapshot",
                                                   category: "AppEnvironment")

    init(client: any SECFetching, store: any CompanyStoring, directory: any CompanyDirectory,
         writer: any SectionWriter, builder: any SnapshotBuilding, connectivity: any Connectivity,
         defaults: UserDefaults = .standard, options: LaunchOptions = LaunchOptions()) {
        self.client = client
        self.store = store
        self.directory = directory
        self.writer = writer
        self.builder = builder
        self.connectivity = connectivity
        self.defaults = defaults
        self.options = options
        library = Library(store: store)
        coordinator = BuildCoordinator(builder: builder, store: store, writer: writer, library: library,
                                       connectivity: connectivity)
    }

    // MARK: - The live app

    /// The folder of the cached company list: in Application Support, not Caches, so the system never purges it and
    /// search keeps working offline (D7).
    nonisolated static func companyListDirectory(in base: URL) -> URL {
        base.appending(path: "CompanyList", directoryHint: .isDirectory)
    }

    /// The folder of the saved companies (D6): Application Support/Companies.
    nonisolated static func companiesDirectory(in base: URL) -> URL {
        base.appending(path: "Companies", directoryHint: .isDirectory)
    }

    /// The app's services. Starts the network monitor and loads the Library from disk; sends no request.
    /// - Parameters:
    ///   - arguments: the process's arguments; read for the development options in Debug builds only.
    ///   - transport: what the SEC client sends requests over (tests pass a recorder).
    ///   - baseDirectory: the parent of the saved companies and the company list (tests pass a temporary folder).
    ///   - defaults: where the Welcome flag lives.
    static func live(arguments: [String] = ProcessInfo.processInfo.arguments,
                     transport: @escaping SECClient.Transport = { try await URLSession.shared.data(for: $0) },
                     baseDirectory: URL = .applicationSupportDirectory,
                     defaults: UserDefaults = .standard) -> AppEnvironment {
        #if DEBUG
        let options = LaunchOptions.parse(arguments)
        #else
        let options = LaunchOptions()
        #endif
        let companies = companiesDirectory(in: baseDirectory)
        if options.reset { reset(companies: companies, defaults: defaults) }
        if options.skipWelcome { defaults.set(true, forKey: RootView.welcomeKey) }

        let client: SECClient
        let connectivity: any Connectivity
        if options.offline {
            // As if the phone were offline: every request fails as URLSession fails with no network.
            client = SECClient(transport: { _ in throw URLError(.notConnectedToInternet) })
            connectivity = FixedConnectivity(isOnline: false)
        } else {
            client = SECClient(transport: transport)
            let monitor = NetworkMonitor()
            monitor.start()
            connectivity = monitor
        }

        let environment = AppEnvironment(
            client: client,
            store: CompanyStore(directory: companies),
            directory: TickerDirectory(directory: companyListDirectory(in: baseDirectory), client: client),
            writer: AppleSectionWriter(),
            builder: SnapshotBuilder(client: client),
            connectivity: connectivity,
            defaults: defaults,
            options: options)
        environment.loadLibrary()
        return environment
    }

    /// Loads the saved companies early, so Search's "Saved" marks and the snapshot's badge are right from the start.
    func loadLibrary() {
        guard !library.isLoaded else { return }
        Task { await library.load() }
    }

    /// `-snapshotReset YES`: deletes the saved companies and the Welcome flag (the cached company list stays).
    private static func reset(companies: URL, defaults: UserDefaults) {
        defaults.removeObject(forKey: RootView.welcomeKey)
        let path = companies.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return }
        do {
            try FileManager.default.removeItem(at: companies)
        } catch {
            logger.error("Couldn't reset the saved companies: \(String(describing: error), privacy: .public)")
        }
    }
}
