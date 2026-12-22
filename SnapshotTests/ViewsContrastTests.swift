//
//  ViewsContrastTests.swift
//  SnapshotTests
//
//  Spec D8: text at least 4.5:1. The system `.secondary` style (#3C3C43 at 60%) is about 3.4:1 on a white card and
//  3.9:1 on the grouped background in light mode, and the system list header grey is under 4.5:1 too. So no view
//  draws in the system secondary style, every list section header sets the canvas's secondary colour
//  (`Theme.neutralText`), and that colour's pairs on the screen and on a card are checked with the other Theme pairs.
//

import Foundation
@testable import Snapshot
import Testing

@Suite("Views: secondary text contrast")
struct ViewsContrastTests {

    /// The folders of the app's SwiftUI code.
    static let folders = ["Snapshot/Views", "Snapshot/App"]

    /// The Swift files of `folders`, by their path from the repository root.
    static func swiftFiles() throws -> [String] {
        try folders.flatMap { folder in
            try FileManager.default.contentsOfDirectory(atPath: RepoFiles.url(folder).path)
                .filter { $0.hasSuffix(".swift") }
                .map { "\(folder)/\($0)" }
        }
        .sorted()
    }

    /// The file's lines with their numbers, comments left out.
    static func codeLines(_ file: String) throws -> [(number: Int, text: String)] {
        let source = try String(contentsOf: RepoFiles.url(file), encoding: .utf8)
        return source.components(separatedBy: "\n").enumerated().compactMap { index, line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("//") ? nil : (index + 1, line)
        }
    }

    @Test("The neutral text colour is checked on the screen and on a card, as text")
    func neutralPairs() throws {
        for background in [Theme.groupedBackground, Theme.cardBackground] {
            let pair = try #require(Theme.pairs.first {
                $0.foreground == Theme.neutralText && $0.background == background
            })
            #expect(pair.minimum == Theme.textMinimum)
        }
    }

    @Test("No view draws in the system secondary style")
    func noSystemSecondary() throws {
        let files = try Self.swiftFiles()
        #expect(files.contains("Snapshot/Views/StateViews.swift"))
        #expect(files.contains("Snapshot/Views/SearchView.swift"))
        #expect(files.contains("Snapshot/Views/LibraryView.swift"))
        #expect(files.contains("Snapshot/Views/WelcomeView.swift"))
        let secondary = #/\.secondary(?![A-Za-z])/#
        for file in files {
            for line in try Self.codeLines(file) where line.text.contains(secondary) {
                Issue.record("\(file):\(line.number) uses the system secondary style: \(line.text)")
            }
        }
    }

    @Test("Saved's swipe to delete keeps the system red over the accent tint")
    func deleteSwipeIsRed() throws {
        let lines = try Self.codeLines("Snapshot/Views/LibraryView.swift").map(\.text)
        let start = try #require(lines.firstIndex { $0.contains(".swipeActions(") })
        let button = try #require(lines[start...].firstIndex { $0.contains("Button(role: .destructive)") })
        // The swipe action's own modifiers: from the button to the end of the swipeActions closure.
        let end = try #require(lines[button...].firstIndex { $0.trimmingCharacters(in: .whitespaces) == "}" &&
            $0.prefix { $0 == " " }.count < lines[button].prefix { $0 == " " }.count })
        #expect(lines[button..<end].contains { $0.contains(".tint(.red)") },
                "the destructive button inherits the accent tint and shows blue")
    }

    @Test("Every list section header sets the neutral text colour")
    func sectionHeaders() throws {
        var headers = 0
        for file in try Self.swiftFiles() {
            let lines = try Self.codeLines(file)
            for (index, line) in lines.enumerated() where line.text.contains("} header: {") {
                headers += 1
                // The header's content: the lines up to its closing brace.
                let body = lines[(index + 1)...].prefix { !$0.text.trimmingCharacters(in: .whitespaces).hasPrefix("}") }
                #expect(body.contains { $0.text.contains("Theme.neutralText") },
                        "\(file):\(line.number): a section header in the system header grey")
            }
        }
        #expect(headers >= 4)  // Search's two, Saved's one, All numbers' one
    }
}
