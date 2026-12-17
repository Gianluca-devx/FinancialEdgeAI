//
//  TextAppleSectionWriterTests.swift
//  SnapshotTests
//
//  AppleSectionWriter is not unit-tested beyond its prompt loading, its context guard's arithmetic and its error mapping:
//  the model itself is checked by the live check on the simulator, and later on the phone.
//

import Foundation
import FoundationModels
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

    @Test("The context guard: instructions, prompt and 256 output tokens must fit; 4,096 when no size is reported")
    func contextGuard() {
        // 3,000 + 840 + 256 = 4,096: the documented size, used when the model reports 0 or less, is filled exactly.
        for reported in [0, -1] {
            #expect(AppleSectionWriter.fits(instructionTokens: 3_000, promptTokens: 840, reportedContextSize: reported))
            #expect(!AppleSectionWriter.fits(instructionTokens: 3_000, promptTokens: 841, reportedContextSize: reported))
        }
        // A reported size is used as it is, larger or smaller than the documented one.
        #expect(AppleSectionWriter.fits(instructionTokens: 3_000, promptTokens: 841, reportedContextSize: 8_192))
        #expect(AppleSectionWriter.fits(instructionTokens: 400, promptTokens: 7_536, reportedContextSize: 8_192))
        #expect(!AppleSectionWriter.fits(instructionTokens: 400, promptTokens: 7_537, reportedContextSize: 8_192))
        #expect(!AppleSectionWriter.fits(instructionTokens: 400, promptTokens: 1_400, reportedContextSize: 2_048))
    }

    @Test("The model's errors map to the contract's (spec Logic); anything else is other")
    func errorMapping() {
        let context = LanguageModelError.contextSizeExceeded(
            .init(contextSize: 4_096, tokenCount: 5_000, debugDescription: "too long", metadata: [:]))
        #expect(AppleSectionWriter.writerError(from: context) == .contextExceeded)
        let guardrail = LanguageModelError.guardrailViolation(.init(debugDescription: "flagged", metadata: [:]))
        #expect(AppleSectionWriter.writerError(from: guardrail) == .guardrail)
        let refusal = LanguageModelError.refusal(.init(explanation: "no", debugDescription: "refused", metadata: [:]))
        #expect(AppleSectionWriter.writerError(from: refusal) == .refusal)
        let rateLimited = LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "busy", metadata: [:]))
        #expect(AppleSectionWriter.writerError(from: rateLimited) == .rateLimited)

        let timeout = LanguageModelError.timeout(.init(debugDescription: "slow", metadata: [:]))
        guard case .other = AppleSectionWriter.writerError(from: timeout) else {
            Issue.record("a timeout is not other")
            return
        }
        guard case .other = AppleSectionWriter.writerError(from: URLError(.timedOut)) else {
            Issue.record("a URLError is not other")
            return
        }
        #expect(AppleSectionWriter.writerError(from: SectionWriterError.refusal) == .refusal)   // passed through
    }
}
