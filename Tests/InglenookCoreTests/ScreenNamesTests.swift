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
                        #"\bMore menu\b"#, #"\bMore on Home\b"#, #"\bToday in full\b"#, #"\b(Board|To do|Today) tab\b"#]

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
