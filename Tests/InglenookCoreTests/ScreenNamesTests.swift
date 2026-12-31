import Foundation
import Testing
@testable import InglenookCore

/// The tabs are Home, Calendar, Family and Settings, and Home holds the conversation. Words on screen
/// once sent people to an Ask tab that had gone (29 Dec 2026), so this reads the source for them, and for
/// the pages that have moved since (30 Dec 2026).
/// Comments don't count: only what someone could see or hear.
@Suite("Screens named in the words people see")
struct ScreenNamesTests {
    /// Ask as a place. As a verb, a button or the start of a name it is fine.
    static let gone = [#"\bin Ask\b"#, #"\bAsk tab\b"#]

    /// Paths to pages that aren't in Settings any more, or have another name there, and menus that have gone.
    static let moved = [#"Settings, (Brain|Meals|Travel|Briefing|Voice|Look|Money|The house|Week names|Chore stars|Check-ins|Extra support|Sent log|What Inglenook knows|Encrypted copy|Find a setting)\b"#,
                        #"\bMore menu\b"#, #"\bMore on Home\b"#, #"\bToday in full\b"#, #"\b(Board|To do|Today) tab\b"#, #"\bAI, Spending\b"#, #"\bSearch in Family to\b"#]

    /// Names that hold the same words and are real.
    static let allowed = ["in Ask AI to build it"]

    @Test func nothingSendsAnyoneToAsk() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders)
        #expect(!files.isEmpty)
        // The sentences iOS shows when it asks for the microphone and the rest.
        let project = RepositoryRulesTests.repo.appendingPathComponent("project.yml")
        files.append(.init(path: project.path, source: try String(contentsOf: project, encoding: .utf8)))
        for file in files {
            let found = Self.lines(naming: Self.gone, in: file.source)
            #expect(found.isEmpty, "\(file.path) names Ask as a place. Say \"in the conversation\": \(found)")
        }
    }

    @Test func nothingSendsAnyoneWhereAPageUsedToBe() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) {
            let found = Self.lines(naming: Self.moved, in: file.source)
            #expect(found.isEmpty, "\(file.path) names an old place (see SettingsPlace.path): \(found)")
        }
    }

    /// The check above, on invented lines, so a check that finds nothing can't pass by mistake.
    @Test func aPlaceThatHasGoneIsFound() {
        let source = """
        // Shown in Ask while it speaks.
        Text("Shown in Ask.") // The answer
        let words = "Fine" // Said in Ask
        Open the Ask tab to carry on.
        Text("Type a sentence in Ask AI to build it.")
        Button("Ask Inglenook") {}
        ForEach(tools) { tool in AskRow(tool) }
        """
        #expect(Self.lines(naming: Self.gone, in: source) == ["Text(\"Shown in Ask.\")", "Open the Ask tab to carry on."])
    }

    /// On screen a brain is called AI. The code keeps its own word.
    @Test func whatAnswersIsCalledAIOnScreen() throws {
        // Names kept before, still read; a word to search by; and a line only an AI is given.
        let allowed = ["Apple's on-device brain", "brain model claude", "in photos for a brain"]
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) {
            let found = Self.quoted(in: file.source).filter { words in
                guard words.contains(" "), words.range(of: #"\b[Bb]rains?\b"#, options: .regularExpression) != nil else { return false }
                return !allowed.contains { words.contains($0) }
            }
            #expect(found.isEmpty, "\(file.path) says brain on screen. Say AI: \(found)")
        }
        let source = """
        Text("Ask \\(brain.kind.noun)") // A brain answers.
        Text("Choose a brain")
        """
        #expect(Self.quoted(in: source) == ["Ask ", "Choose a brain"])
    }

    /// The words between quotation marks on each line, without what is worked out inside them. Comments and longer blocks
    /// of text are left out.
    static func quoted(in source: String) -> [String] {
        var found: [String] = []
        var inBlock = false
        for line in source.components(separatedBy: "\n") {
            let marks = line.components(separatedBy: "\"\"\"").count - 1
            if marks > 0 {
                if marks % 2 == 1 { inBlock.toggle() }
                continue
            }
            // Quick to pass over: most lines have no words in them.
            guard !inBlock, line.contains("\"") else { continue }
            let characters = Array(line)
            var index = 0, depth = 0, words = "", inWords = false, inInnerWords = false
            while index < characters.count {
                let character = characters[index]
                if depth > 0 {
                    if character == "\"" {
                        inInnerWords.toggle()
                    } else if !inInnerWords {
                        if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
                    }
                } else if inWords {
                    if character == "\\" {
                        index += 1
                        if index < characters.count, characters[index] == "(" {
                            depth = 1
                            inInnerWords = false
                        }
                    } else if character == "\"" {
                        found.append(words)
                        words = ""
                        inWords = false
                    } else {
                        words.append(character)
                    }
                } else if character == "\"" {
                    inWords = true
                } else if character == "/", index + 1 < characters.count, characters[index + 1] == "/" {
                    break
                }
                index += 1
            }
        }
        return found
    }

    /// Lines with one of these patterns outside a comment. Whole lines, not only what is between
    /// quotation marks, so the lines of a longer string are read too.
    static func lines(naming patterns: [String], in source: String) -> [String] {
        source.components(separatedBy: "\n").compactMap { line in
            var text = line.trimmingCharacters(in: .whitespaces)
            guard !text.hasPrefix("//"), !text.hasPrefix("#") else { return nil }
            if let comment = text.range(of: " // ") { text = String(text[..<comment.lowerBound]) }
            let read = allowed.reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
            return patterns.contains { read.range(of: $0, options: .regularExpression) != nil } ? text : nil
        }
    }
}
