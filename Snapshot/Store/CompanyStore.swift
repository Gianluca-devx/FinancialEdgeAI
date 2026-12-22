//
//  CompanyStore.swift
//  Snapshot
//
//  The saved companies (spec D6): one JSON file per CIK, named "<cik>.json", in the folder given at init (the app passes
//  Application Support/Companies). The folder is created, with its parents, on the first save. Each save is atomic.
//  A file that fails to decode, or has another schemaVersion, is skipped with a log: it never empties the list (D6 rule 6).
//

import Foundation
import os

actor CompanyStore: CompanyStoring {

    /// The folder the app uses: Application Support/Companies.
    nonisolated static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Companies", directoryHint: .isDirectory)
    }

    /// The folder of the files. It may not exist until the first save.
    nonisolated let directory: URL

    private let logger = Logger(subsystem: "GianlucaPascarella.Dev.Snapshot", category: "CompanyStore")

    init(directory: URL) {
        self.directory = directory
    }

    /// The file of one company: "<cik>.json" in `directory`.
    nonisolated func fileURL(cik: Int) -> URL {
        directory.appending(path: "\(cik).json", directoryHint: .notDirectory)
    }

    // MARK: - Coding

    /// The file format: dates as seconds since 1970, keys sorted, so the same snapshot always gives the same bytes.
    /// A non-finite number throws (the default), so no file ever holds one.
    nonisolated static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    nonisolated static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// Why a save was refused before anything was written.
    nonisolated enum SaveError: Error, Equatable, Sendable {
        /// `all()` would skip the file: its CIK is not positive, or its schemaVersion is not the current one.
        case notListable(cik: Int, schemaVersion: Int)
    }

    /// Read first, so a file of another version is skipped before its shape is checked.
    private nonisolated struct VersionProbe: Decodable {
        let schemaVersion: Int
    }

    // MARK: - CompanyStoring

    /// Every readable file of the current version, the newest saved first (the lower CIK first on a tie).
    func all() -> [CompanySnapshot] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
        let urls: [URL]
        do {
            urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                       options: [.skipsHiddenFiles])
        } catch {
            logger.error("Couldn't list the saved companies: \(String(describing: error), privacy: .public)")
            return []
        }
        return urls
            .compactMap { url in Self.cik(fromFileName: url.lastPathComponent).flatMap { read(url, cik: $0) } }
            .sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.cik < $1.cik }
    }

    /// The saved copy of one company, or nil when there is none or it is skipped (as in `all()`).
    func load(cik: Int) -> CompanySnapshot? {
        guard cik > 0 else { return nil }
        let url = fileURL(cik: cik)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return read(url, cik: cik)
    }

    /// Writes "<cik>.json" atomically: a reader sees the old file or the new one, never a part. Encoding comes first, so
    /// a snapshot that can't be encoded leaves the old file as it was. A snapshot that `all()` would skip (a CIK that is
    /// not positive, or another schemaVersion) is refused, so a save never vanishes from the list.
    func save(_ snapshot: CompanySnapshot) throws {
        guard snapshot.cik > 0, snapshot.schemaVersion == CompanySnapshot.currentSchemaVersion else {
            throw SaveError.notListable(cik: snapshot.cik, schemaVersion: snapshot.schemaVersion)
        }
        let data = try Self.encoder().encode(snapshot)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(cik: snapshot.cik), options: .atomic)
    }

    /// Removes the file. A file already gone is not an error.
    func delete(cik: Int) throws {
        let url = fileURL(cik: cik)
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { throw error }
        }
    }

    // MARK: - Reading

    /// The CIK of a file named exactly "<cik>.json" (a positive number, no sign and no leading zero); nil for any other.
    nonisolated static func cik(fromFileName name: String) -> Int? {
        guard name.hasSuffix(".json"), let cik = Int(name.dropLast(".json".count)), cik > 0, name == "\(cik).json"
        else { return nil }
        return cik
    }

    private func read(_ url: URL, cik: Int) -> CompanySnapshot? {
        let name = url.lastPathComponent
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            logger.error("Skipped \(name, privacy: .public): unreadable, \(String(describing: error), privacy: .public)")
            return nil
        }
        let decoder = Self.decoder()
        do {
            let version = try decoder.decode(VersionProbe.self, from: data).schemaVersion
            guard version == CompanySnapshot.currentSchemaVersion else {
                let current = CompanySnapshot.currentSchemaVersion
                logger.notice("Skipped \(name, privacy: .public): schemaVersion \(version), not \(current)")
                return nil
            }
            let snapshot = try decoder.decode(CompanySnapshot.self, from: data)
            guard snapshot.cik == cik else {
                logger.error("Skipped \(name, privacy: .public): it holds CIK \(snapshot.cik)")
                return nil
            }
            return snapshot
        } catch {
            logger.error("Skipped \(name, privacy: .public): it doesn't decode, \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
