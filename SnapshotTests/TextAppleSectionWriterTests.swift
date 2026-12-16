//
//  TextAppleSectionWriterTests.swift
//  SnapshotTests
//
//  AppleSectionWriter is not unit-tested beyond its prompt loading: the model itself is checked by the live check on the
//  simulator, and later on the phone.
//

import Foundation
@testable import Snapshot
import Testing

/// A class of the test bundle, to find a bundle that holds no prompt files.
private final class TestBundleToken {}

@Suite("AppleSectionWriter")
struct TextAppleSectionWriterTests {
    @Test("The four prompt files are found at the root of the app bundle, trimmed")
    func promptsLoad() throws {
        let prompts = try #require(AppleSectionWriter.loadPrompts(from: .main))
        #expect(Set(prompts.keys) == Set(SectionLength.Section.allCases))
        for section in SectionLength.Section.allCases {
            let prompt = try #require(prompts[section])
            for (part, loaded) in [("instructions", prompt.instructions), ("template", prompt.template)] {
                let url = try #require(Bundle.main.url(forResource: "\(section.rawValue).\(part)", withExtension: "txt"))
                let file = try String(contentsOf: url, encoding: .utf8)
                #expect(loaded == file.trimmingCharacters(in: .whitespacesAndNewlines))
                #expect(!loaded.isEmpty)
            }
            #expect(prompt.template.components(separatedBy: "{text}").count == 2)
        }
    }

    @Test("A bundle without the prompt files gives nil")
    func promptsMissing() {
        #expect(AppleSectionWriter.loadPrompts(from: Bundle(for: TestBundleToken.self)) == nil)
    }
}
