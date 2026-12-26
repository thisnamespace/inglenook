import Foundation
import Testing
@testable import InglenookCore

/// Rules in AGENTS.md that one line in a source file can break with no other test noticing. Each
/// test reads the repository's own Swift files, as the share extension's test does
/// (`CaptureInboxTests`). They need no Apple framework, so they run on Linux with every pull request.
///
/// A word in a comment counts too. If a test fails on a comment, reword the comment.
@Suite("Rules checked in the source")
struct RepositoryRulesTests {
    /// One Swift file: where it is, and what it says.
    struct SourceFile {
        let path: String
        let source: String
    }

    /// The repository's root, from this file's place in `Tests/InglenookCoreTests`.
    static var repo: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Everything the apps, the widget, the share extension and the connector helper are built from.
    static let appFolders = ["Shared", "Sources", "Widget", "ShareExtension"]

    /// Every Swift file under these folders, however deep.
    static func swiftFiles(in folders: [String]) throws -> [SourceFile] {
        var found: [SourceFile] = []
        for folder in folders {
            let root = repo.appendingPathComponent(folder)
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            while let next = walker.nextObject() {
                guard let file = next as? URL, file.pathExtension == "swift" else { continue }
                found.append(SourceFile(path: file.path, source: try String(contentsOf: file, encoding: .utf8)))
            }
        }
        return found
    }

    /// Rule 2: every network request goes through `NetworkGuard`, by way of `GuardedHTTP.send`.
    /// `GuardedHTTP` lives in one file, and nothing else may open a connection of its own.
    @Test func onlyTheGuardReachesTheNetwork() throws {
        let guardFile = "Shared/Brain/BrainClients.swift"
        let files = try Self.swiftFiles(in: Self.appFolders)
        let guardIsThere = files.contains { $0.path.hasSuffix(guardFile) && $0.source.contains("enum GuardedHTTP") }
        #expect(guardIsThere, "GuardedHTTP has moved: name its new file here")
        let reaches = ["URLSession", "NSURLConnection", "NWConnection", "NWListener", "import Network",
                       "CFStream", "WKWebView", "SFSafariViewController", "AsyncImage("]
        for file in files where !file.path.hasSuffix(guardFile) {
            for word in reaches {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word): send it through GuardedHTTP (rule 2)")
            }
        }
    }

    /// Rule 5: skills are data. No JavaScript engine, and no code loaded while the app runs.
    @Test func nothingRunsDownloadedOrGeneratedCode() throws {
        let files = try Self.swiftFiles(in: Self.appFolders)
        #expect(!files.isEmpty)
        let runsCode = ["JavaScriptCore", "JSContext", "JSVirtualMachine", "evaluateJavaScript", "dlopen(", "dlsym(",
                        "NSClassFromString("]
        for file in files {
            for word in runsCode {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word) (rule 5)")
            }
        }
    }

    /// Rule 11: the widget is built from `Widget` and `Shared/Briefing` alone (`project.yml`). It
    /// also gets InglenookCore, so the compiler would let it name the vault. Neither folder may
    /// reach the vault, a key, the brain or the network.
    @Test func theWidgetReachesNoVaultKeysBrainOrNetwork() throws {
        let files = try Self.swiftFiles(in: ["Widget", "Shared/Briefing"])
        #expect(!files.isEmpty)
        let forbidden = ["VaultStore", "KeyVault", "Vault(", "Vault.", "Keychain", "SecItem", "LAContext",
                         "URLSession", "GuardedHTTP", "NetworkGuard", "BrainSettings", "BrainKind", "BrainClient",
                         "AppModel"]
        for file in files {
            for word in forbidden {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word) (rule 11)")
            }
        }
    }

    /// "A new host or source updates the table in README.md." Every source that can be switched on
    /// has a row in "What it reads, writes and sends" that starts with its name.
    @Test func everySourceThatCanBeSwitchedOnHasAReadmeRow() throws {
        let readme = try String(contentsOf: Self.repo.appendingPathComponent("README.md"), encoding: .utf8)
        let rows = readme.split(separator: "\n").filter { $0.hasPrefix("| ") }
        #expect(!rows.isEmpty)
        for manifest in ConnectorManifest.all where manifest.status == .ready {
            let start = "| " + manifest.name
            let hasRow = rows.contains { $0.hasPrefix(start) }
            #expect(hasRow, "README.md has no row that starts with \(manifest.name)")
        }
    }

    /// The README once collected repeated rows and bullets: a union merge kept both sides of a line
    /// two branches had changed. No table row may share its first cell with another row of the same
    /// table, and no bullet or numbered step may start with the same eight words as another.
    /// Code blocks are left out.
    @Test func theReadmeRepeatsNoRowOrBullet() throws {
        let readme = try String(contentsOf: Self.repo.appendingPathComponent("README.md"), encoding: .utf8)
        #expect(Self.repeatedLines(in: readme).isEmpty, "README.md repeats: \(Self.repeatedLines(in: readme))")
    }

    /// The check above, on invented text, so a check that finds nothing can't pass by mistake.
    @Test func aRepeatedRowOrBulletIsFound() {
        let text = """
        | Source | Reads |
        | --- | --- |
        | Calendars | Events |
        | Calendars | Events, and more |

        | Level | Shows |
        | --- | --- |
        | Off | Nothing |

        - Opens on a walk-through the first time: the promise in three lines.
        - Opens on a walk-through the first time: the promise in three lines, then a question.
        - Locks behind Face ID.

        ```sh
        - not a bullet
        - not a bullet
        ```
        """
        #expect(Self.repeatedLines(in: text) == [
            "| Calendars | Events, and more |",
            "- Opens on a walk-through the first time: the promise in three lines, then a question."
        ])
        #expect(Self.repeatedLines(in: "| A | B |\n| --- | --- |\n| Off | x |\n\n| C | D |\n| --- | --- |\n| Off | y |").isEmpty,
                "the same first cell in two tables is fine")
    }

    /// Every row or bullet that repeats an earlier one, in order.
    static func repeatedLines(in text: String) -> [String] {
        var repeated: [String] = []
        var inCode = false
        var rowsInTable = Set<String>()
        var bullets = Set<String>()
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { inCode.toggle(); continue }
            if inCode { continue }
            guard trimmed.hasPrefix("|") else {
                rowsInTable = []
                let words = trimmed.split(separator: " ")
                guard let first = words.first,
                      first == "-" || first == "*" || (first.hasSuffix(".") && Int(first.dropLast()) != nil) else { continue }
                let key = words.dropFirst().prefix(8).joined(separator: " ").lowercased()
                if !bullets.insert(key).inserted { repeated.append(line) }
                continue
            }
            let firstCell = trimmed.split(separator: "|", omittingEmptySubsequences: false).dropFirst().first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if firstCell.allSatisfy({ $0 == "-" || $0 == ":" }) { continue }
            if !rowsInTable.insert(firstCell.lowercased()).inserted { repeated.append(line) }
        }
        return repeated
    }
}
