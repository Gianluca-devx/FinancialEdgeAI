//
//  PromptsTests.swift
//  SnapshotTests
//
//  The four bundled prompt files are the frozen Phase 3 v8 prompts (spec D5 rule 2, Tests > Prompts).
//

import CryptoKit
import Foundation
@testable import Snapshot
import Testing

@Suite("Bundled prompts")
struct PromptsTests {
    /// The order of `sections.load_prompts()`.
    static let names = ["overview.instructions", "overview.template", "business.instructions", "business.template"]

    static func bundled(_ name: String) throws -> Data {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: "txt"), "\(name).txt not at the bundle root")
        return try Data(contentsOf: url)
    }

    @Test("The bundled files hash to eb246e80bd26, like the research checker")
    func hash() throws {
        var joined = Data()
        for name in Self.names { joined.append(try Self.bundled(name)) }
        let digest = SHA256.hash(data: joined).map { String(format: "%02x", $0) }.joined()
        #expect(digest.hasPrefix("eb246e80bd26"))
    }

    @Test("Each bundled file is byte-identical to Prompts/", arguments: names)
    func identical(name: String) throws {
        #expect(try Self.bundled(name) == RepoFiles.data("Prompts/\(name).txt"))
    }
}
