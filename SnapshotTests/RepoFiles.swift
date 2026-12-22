//
//  RepoFiles.swift
//  SnapshotTests
//
//  Reads files of the repository and the test fixtures. The tests run in the simulator, which can read the Mac's files.
//

import Foundation
@testable import Snapshot

nonisolated enum RepoFiles {
    /// The repository root: this file is in `SnapshotTests/`, one level below it.
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    static func url(_ path: String) -> URL { root.appending(path: path) }

    static func data(_ path: String) throws -> Data { try Data(contentsOf: url(path)) }

    /// A fixture of `SnapshotTests/Fixtures/`, named `<Module>-<case>.<ext>`.
    static func fixture(_ name: String) throws -> Data { try data("SnapshotTests/Fixtures/\(name)") }
}
