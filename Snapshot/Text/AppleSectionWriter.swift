//
//  AppleSectionWriter.swift
//  Snapshot
//
//  Writes the two texts with Apple's on-device model (spec D5 rules 2, 3 and 5; Logic).
//

import Foundation
import FoundationModels

/// The `SectionWriter` of the app: Apple's on-device model (`SystemLanguageModel.default`), as Product 1 measured it.
///
/// - The prompts are the Phase 3 v8 files at the bundle root, trimmed: the instructions file is the session's
///   instructions, and the template with the business text in place of `{text}` is the prompt.
/// - A new session per text, greedy sampling, at most 256 output tokens.
/// - The context guard: when the instructions, the prompt and 256 output tokens do not fit the model's context
///   (4,096 tokens when the model reports none), it throws `.contextExceeded` without calling the model.
/// - `wasCut` is true when the answer used all 256 output tokens.
nonisolated struct AppleSectionWriter: SectionWriter {
    nonisolated struct SectionPrompt: Equatable, Sendable {
        let instructions: String
        let template: String
    }

    static let maximumResponseTokens = 256
    /// The context size of the on-device model by Apple's documentation, used when the model reports none.
    static let documentedContextSize = 4_096

    /// The bundled prompts, read once; nil when a file is missing.
    private static let prompts: [SectionLength.Section: SectionPrompt]? = loadPrompts(from: .main)

    init() {}

    var availability: WriterAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .unavailable(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled): .unavailable(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady): .unavailable(.modelNotReady)
        case .unavailable: .unavailable(.other)
        }
    }

    /// The four prompt files (`overview.instructions.txt`, `overview.template.txt`, `business.instructions.txt`,
    /// `business.template.txt`) at the root of `bundle`, trimmed. Nil when one is missing or a template has no `{text}`.
    static func loadPrompts(from bundle: Bundle) -> [SectionLength.Section: SectionPrompt]? {
        var prompts: [SectionLength.Section: SectionPrompt] = [:]
        for section in SectionLength.Section.allCases {
            guard let instructions = read("\(section.rawValue).instructions", from: bundle),
                  let template = read("\(section.rawValue).template", from: bundle),
                  !instructions.isEmpty, template.contains("{text}") else { return nil }
            prompts[section] = SectionPrompt(instructions: instructions, template: template)
        }
        return prompts
    }

    private static func read(_ name: String, from bundle: Bundle) -> String? {
        guard let url = bundle.url(forResource: name, withExtension: "txt"),
              let data = try? Data(contentsOf: url) else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func write(_ section: SectionLength.Section, from text: String) async throws -> RawSection {
        guard let prompt = Self.prompts?[section] else {
            throw SectionWriterError.other("The bundled prompt files are missing.")
        }
        let model = SystemLanguageModel.default
        let request = prompt.template.replacingOccurrences(of: "{text}", with: text)
        try await Self.checkContext(model: model, instructions: prompt.instructions, prompt: request)
        let session = LanguageModelSession(model: model, instructions: prompt.instructions)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.maximumResponseTokens)
        do {
            let response = try await session.respond(to: request, options: options)
            return RawSection(text: response.content,
                              wasCut: response.usage.output.totalTokenCount >= Self.maximumResponseTokens)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw Self.writerError(from: error)
        }
    }

    /// D5 rule 5: throws `.contextExceeded` when the call cannot fit. When the tokens cannot be counted, the call goes
    /// ahead and the model's own error is mapped instead.
    private static func checkContext(model: SystemLanguageModel, instructions: String, prompt: String) async throws {
        let instructionTokens: Int
        let promptTokens: Int
        do {
            instructionTokens = try await model.tokenCount(for: Instructions(instructions))
            promptTokens = try await model.tokenCount(for: Prompt(prompt))
        } catch let error as CancellationError {
            throw error
        } catch {
            return
        }
        guard fits(instructionTokens: instructionTokens, promptTokens: promptTokens,
                   reportedContextSize: model.contextSize) else { throw SectionWriterError.contextExceeded }
    }

    /// D5 rule 5: the instructions, the prompt and 256 output tokens fit the context, which is 4,096 tokens when the
    /// model reports 0 or less.
    static func fits(instructionTokens: Int, promptTokens: Int, reportedContextSize: Int) -> Bool {
        let contextSize = reportedContextSize > 0 ? reportedContextSize : documentedContextSize
        return instructionTokens + promptTokens + maximumResponseTokens <= contextSize
    }

    /// The model's errors as the contract names them; `LanguageModelSession.GenerationError` is deprecated and not used.
    static func writerError(from error: any Error) -> SectionWriterError {
        if let error = error as? SectionWriterError { return error }
        if let error = error as? LanguageModelError {
            switch error {
            case .contextSizeExceeded: return .contextExceeded
            case .guardrailViolation: return .guardrail
            case .refusal: return .refusal
            case .rateLimited: return .rateLimited
            default: return .other(String(describing: error))
            }
        }
        return .other(String(describing: error))
    }
}
