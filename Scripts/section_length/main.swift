// Product 1, Amendment 1 (Specs/product-1-apple-models.md, L5): the Mac driver of the length safeguard. It applies the
// app's own `SectionLength` to saved section answers, so the criteria are measured on the real implementation.
//
//   Scripts/section_length.sh --answers FILE --out FILE
//
// Each input line is an answer line of `Scripts/afm_sections.swift` (or `Scripts/lora/section_generate.py`); an answer
// whose "finish" is "length" was cut by the token limit.
// - An unchanged answer is written as its original line, byte for byte.
// - A shortened answer gets its shortened text, "finish": "shortened" (so the checker does not count it as cut) and
//   "lengthSafeguard": {"outcome": "shortened", "droppedWords": n, "finishBefore": the old finish}.
// - An answer with no full sentence that fits keeps its text and finish, and gets "lengthSafeguard": {"outcome": "too long"}.
// Checked on every answer, and a failed check stops the driver with no output: an answer within its limit and not cut is
// unchanged (so every answer in format is: criterion 1), and every shortened answer passes
// `SectionLength.isValidShortening` (criterion 2). Prints counts only, never a text.
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var options: [String: String] = [:]
var arguments = CommandLine.arguments.dropFirst()
while let name = arguments.popFirst() {
    guard ["--answers", "--out"].contains(name), let value = arguments.popFirst() else { fail("usage: --answers FILE --out FILE") }
    options[name] = value
}
guard let input = options["--answers"], let output = options["--out"] else { fail("usage: --answers FILE --out FILE") }
guard URL(fileURLWithPath: input).standardized != URL(fileURLWithPath: output).standardized else { fail("--out is --answers") }
guard let content = try? String(contentsOf: URL(fileURLWithPath: input), encoding: .utf8) else { fail("cannot read \(input)") }

struct Counts { var answers = 0, unchanged = 0, shortened = 0, tooLong = 0, droppedWords = 0 }
var counts: [SectionLength.Section: Counts] = [:]
var lines: [String] = []
for (number, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
    guard var row = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
          let sectionName = row["section"] as? String, let section = SectionLength.Section(rawValue: sectionName),
          let answer = row["answer"] as? String else { fail("line \(number + 1): not a section answer") }
    let finish = row["finish"] as? String
    let wasCut = finish == "length"
    let result = SectionLength.apply(answer, section: section, wasCut: wasCut)
    let words = SectionLength.wordCount(answer)
    if !wasCut && words <= section.wordLimit && (result.outcome != .unchanged || result.text != answer) {
        fail("line \(number + 1): an answer within its limit was changed")
    }
    counts[section, default: Counts()].answers += 1
    switch result.outcome {
    case .unchanged:
        counts[section]!.unchanged += 1
        lines.append(String(line))
        continue
    case .shortened(let dropped):
        guard SectionLength.isValidShortening(original: answer, shortened: result.text, limit: section.wordLimit) else {
            fail("line \(number + 1): a shortened answer fails the check of criterion 2")
        }
        counts[section]!.shortened += 1
        counts[section]!.droppedWords += dropped
        row["answer"] = result.text
        row["finish"] = "shortened"
        row["lengthSafeguard"] = ["outcome": "shortened", "droppedWords": dropped, "finishBefore": (finish as Any?) ?? NSNull()]
    case .tooLong:
        counts[section]!.tooLong += 1
        row["lengthSafeguard"] = ["outcome": "too long"]
    }
    let data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
    lines.append(String(decoding: data, as: UTF8.self))
}
try (lines.joined(separator: "\n") + "\n").write(to: URL(fileURLWithPath: output), atomically: true, encoding: .utf8)

print("length safeguard on \(URL(fileURLWithPath: input).lastPathComponent), written to \(URL(fileURLWithPath: output).lastPathComponent)")
for section in SectionLength.Section.allCases {
    guard let c = counts[section] else { continue }
    print("\(section.rawValue): answers \(c.answers), unchanged \(c.unchanged), shortened \(c.shortened) "
          + "(\(c.droppedWords) words dropped), too long \(c.tooLong)")
}
print("checks: every answer within its limit unchanged, every shortened answer an opening full sentence within the limit")
