// Product 1 on the Mac (Specs/product-1-apple-models.md, A1 to A6): the overview and business answers of Apple's models.
//
// The frozen Phase 3 prompts (Prompts/): the instructions file becomes the session's instructions, and the template with
// the text in place of {text} becomes the prompt. A new session for each call, greedy sampling, at most 256 output
// tokens, one run (greedy gives the same answer each time, so there are no seeds). Condition A is the on-device model
// (SystemLanguageModel.default); condition P is Private Cloud Compute, which needs Apple's managed entitlement.
//
//   swift Scripts/afm_sections.swift --hash-only [--prompts DIR]
//   swift Scripts/afm_sections.swift --texts FILE --answers FILE [--model ondevice|pcc] [--sections overview business]
//                                    [--prompts DIR]
//
// Each answer line holds what `Scripts/sections.py check` reads: "id", "section", "seed" (always 1), "condition",
// "answer", "finish" ("stop"; "length" when the answer reached 256 output tokens; "error", with an empty answer). Also
// "promptTokens" and "generationTokens" (Apple's counts), "seconds", "prompts" (the hash of the four prompt files,
// computed as `sections.load_prompts()` does), "model", "os" and, on a failure, "error" (its kind). A run can be
// resumed: an (id, section) already in the answers file is skipped; a file written with another condition or other
// prompts is refused before any call. Nothing is printed from a text.

import CryptoKit
import Foundation
import FoundationModels

let sectionNames = ["overview", "business"]
let maxResponseTokens = 256

struct TextsFile: Decodable {
    struct Item: Decodable {
        let id: String
        let text: String
    }
    let texts: [Item]
}

struct AnswerLine: Codable {
    let id: String
    let section: String
    let seed: Int
    let condition: String
    let answer: String
    let finish: String
    let promptTokens: Int?
    let generationTokens: Int?
    let seconds: Double
    let prompts: String
    let model: String
    let os: String
    let error: String?
}

struct DoneLine: Decodable {
    let id: String
    let section: String
    let condition: String
    let prompts: String
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

// ---- the arguments ---------------------------------------------------------------------------------------------------

var options: [String: [String]] = [:]
var hashOnly = false
var current: String?
for argument in CommandLine.arguments.dropFirst() {
    if argument == "--hash-only" {
        hashOnly = true
        current = nil
    } else if argument.hasPrefix("--") {
        let name = String(argument.dropFirst(2))
        guard ["texts", "answers", "model", "sections", "prompts"].contains(name) else { fail("unknown option \(argument)") }
        options[name] = []
        current = name
    } else if let name = current {
        options[name, default: []].append(argument)
    } else {
        fail("unexpected argument \(argument)")
    }
}

func single(_ name: String) -> String? {
    guard let values = options[name] else { return nil }
    guard values.count == 1 else { fail("--\(name) takes one value") }
    return values[0]
}

// ---- the prompts (A2) ------------------------------------------------------------------------------------------------

let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let promptsDirectory = single("prompts").map { URL(fileURLWithPath: $0) } ?? repository.appendingPathComponent("Prompts")

var joined = Data()
var prompts: [String: (instructions: String, template: String)] = [:]
for section in sectionNames {
    var parts: [String] = []
    for part in ["instructions", "template"] {
        let file = promptsDirectory.appendingPathComponent("\(section).\(part).txt")
        guard let data = try? Data(contentsOf: file) else { fail("cannot read \(file.path)") }
        joined.append(data)
        parts.append(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
    guard parts[1].contains("{text}") else { fail("the \(section) template has no {text}") }
    prompts[section] = (parts[0], parts[1])
}
let promptsHash = String(SHA256.hash(data: joined).map { String(format: "%02x", $0) }.joined().prefix(12))

if hashOnly {
    print(promptsHash)
    exit(0)
}

// ---- the run (A1, A3, A5, A6) ----------------------------------------------------------------------------------------

guard let textsPath = single("texts"), let answersPath = single("answers") else { fail("--texts and --answers are needed") }
let modelName = single("model") ?? "ondevice"
guard let condition = ["ondevice": "A", "pcc": "P"][modelName] else { fail("--model is ondevice or pcc") }
let chosen = options["sections"] ?? sectionNames
guard !chosen.isEmpty, chosen.allSatisfy(sectionNames.contains) else { fail("--sections takes overview and/or business") }

let texts: [TextsFile.Item]
do {
    texts = try JSONDecoder().decode(TextsFile.self, from: Data(contentsOf: URL(fileURLWithPath: textsPath))).texts
} catch {
    fail("cannot read the texts in \(textsPath)")
}

let answersURL = URL(fileURLWithPath: answersPath)
var done = Set<String>()
if let existing = try? String(contentsOf: answersURL, encoding: .utf8) {
    for line in existing.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
        guard let row = try? JSONDecoder().decode(DoneLine.self, from: Data(line.utf8)) else { fail("\(answersPath): a line is not an answer") }
        if row.condition != condition || row.prompts != promptsHash {
            fail("\(answersPath) holds answers of condition \(row.condition) with prompts \(row.prompts), "
                 + "not condition \(condition) with prompts \(promptsHash)")
        }
        done.insert("\(row.id)|\(row.section)")
    }
}

let modelLabel: String
switch modelName {
case "pcc":
    let model = PrivateCloudComputeLanguageModel()
    guard model.isAvailable else { fail("Private Cloud Compute is not available: \(model.availability)") }
    modelLabel = "PrivateCloudComputeLanguageModel"
default:
    let model = SystemLanguageModel.default
    guard model.isAvailable else { fail("the on-device model is not available: \(model.availability)") }
    modelLabel = "SystemLanguageModel.default"
}

func makeSession(_ instructions: String) -> LanguageModelSession {
    modelName == "pcc"
        ? LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
        : LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
}

/// The kind of a failure: a short name for the printed counts, and the detail kept in the answers file.
func kind(of error: Error) -> (short: String, detail: String) {
    if let error = error as? LanguageModelError {
        switch error {
        case .guardrailViolation: return ("guardrail", "guardrail violation")
        case .refusal: return ("refusal", "refusal")
        case .contextSizeExceeded(let info):
            return ("context", "context size exceeded: \(info.tokenCount) of \(info.contextSize) tokens")
        case .rateLimited: return ("rate limited", "rate limited")
        case .timeout: return ("timeout", "timeout")
        default: return ("other", "language model error: \(error)")
        }
    }
    if let error = error as? PrivateCloudComputeLanguageModel.Error {
        switch error {
        case .networkFailure: return ("network", "network failure")
        case .quotaLimitReached: return ("quota", "quota limit reached")
        case .serviceUnavailable: return ("service", "service unavailable")
        @unknown default: return ("other", "Private Cloud Compute error: \(error)")
        }
    }
    return ("other", "\(type(of: error)): \(error)")
}

let operatingSystem = ProcessInfo.processInfo.operatingSystemVersionString
let generation = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: maxResponseTokens)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

if !FileManager.default.fileExists(atPath: answersURL.path) {
    FileManager.default.createFile(atPath: answersURL.path, contents: nil)
}
let handle = try FileHandle(forWritingTo: answersURL)
try handle.seekToEnd()

var written = 0, cut = 0
var failures: [String: Int] = [:]
var seconds: [Double] = []
var promptTokens: [Int] = []
for section in chosen {
    let (instructions, template) = prompts[section]!
    for item in texts where !done.contains("\(item.id)|\(section)") {
        let session = makeSession(instructions)
        let prompt = template.replacingOccurrences(of: "{text}", with: item.text)
        let start = Date()
        var answer = "", finish = "stop", failure: String?
        var inputTokens: Int?, outputTokens: Int?
        do {
            let response = try await session.respond(to: prompt, options: generation)
            answer = response.content
            inputTokens = response.usage.input.totalTokenCount
            outputTokens = response.usage.output.totalTokenCount
            if outputTokens! >= maxResponseTokens {
                finish = "length"
                cut += 1
            }
            promptTokens.append(inputTokens!)
        } catch {
            let (short, detail) = kind(of: error)
            finish = "error"
            failure = detail
            failures[short, default: 0] += 1
        }
        let elapsed = (Date().timeIntervalSince(start) * 100).rounded() / 100
        seconds.append(elapsed)
        let line = AnswerLine(id: item.id, section: section, seed: 1, condition: condition, answer: answer, finish: finish,
                              promptTokens: inputTokens, generationTokens: outputTokens, seconds: elapsed,
                              prompts: promptsHash, model: modelLabel, os: operatingSystem, error: failure)
        try handle.write(contentsOf: encoder.encode(line) + Data("\n".utf8))
        written += 1
    }
}
try handle.close()

let median = seconds.isEmpty ? 0 : seconds.sorted()[seconds.count / 2]
let tokens = promptTokens.isEmpty ? "none" : "\(promptTokens.min()!) to \(promptTokens.max()!)"
print("answers in \(answersURL.lastPathComponent): \(written) written, \(done.count) were already there "
      + "(condition \(condition), prompts \(promptsHash), \(operatingSystem))")
print("cut at \(maxResponseTokens) tokens: \(cut); errors: \(failures.isEmpty ? "none" : failures.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
print("seconds per call, median: \(median); prompt tokens (Apple's count): \(tokens)")
