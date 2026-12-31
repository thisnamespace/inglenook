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

    /// Everything the apps, the widget, the share extension, the watch app and the connector helper are built from.
    static let appFolders = ["Shared", "Sources", "Widget", "ShareExtension", "Watch", "WatchWidget"]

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
        // Steps together, device to device (Michael's decision, 30 Dec 2026): the one other file that opens a
        // connection, and `NearbyRulesTests` holds it to the local link.
        let nearbyFile = "Shared/Sources/StepsNearby.swift", nearby: Set = ["NWConnection", "NWListener", "import Network"]
        let files = try Self.swiftFiles(in: Self.appFolders)
        let guardIsThere = files.contains { $0.path.hasSuffix(guardFile) && $0.source.contains("enum GuardedHTTP") }
        #expect(guardIsThere, "GuardedHTTP has moved: name its new file here")
        let reaches = ["URLSession", "NSURLConnection", "NWConnection", "NWListener", "import Network",
                       "CFStream", "WKWebView", "SFSafariViewController", "AsyncImage("]
        for file in files where !file.path.hasSuffix(guardFile) {
            for word in reaches where !(file.path.hasSuffix(nearbyFile) && nearby.contains(word)) {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word): send it through GuardedHTTP (rule 2)")
            }
        }
    }

    /// Whose device this is changes in one place, which asks for the phone's owner first (`OwnerChange`). The rest are
    /// a UI test's throwaway vaults.
    @Test func whoYouAreIsChangedInOnePlace() throws {
        let asks = "Shared/Model/AppModel+OwnerChange.swift"
        let seeds = ["Shared/Model/AppModel+ToDoSeed.swift", "Shared/Model/FoodPhotoSeed.swift", "Shared/Model/TestHousehold.swift"]
        let changes = ["$0.chooseOwner(", "$0.claimJustMe(", "$0.deleteJustMeAside(", "vault.chooseOwner(", "vault.claimJustMe(", "vault.deleteJustMeAside("]
        let files = try Self.swiftFiles(in: ["Shared", "Widget", "ShareExtension", "Watch", "WatchWidget"])
        let asking = files.first { $0.path.hasSuffix(asks) }?.source ?? ""
        for word in changes.prefix(3) { #expect(asking.contains(word), "\(word) has moved: name its new file here") }
        for file in files where !file.path.hasSuffix(asks) && !seeds.contains(where: { file.path.hasSuffix($0) }) {
            for word in changes {
                #expect(!file.source.contains(word), "\(file.path) has \(word): go through AppModel, which asks first")
            }
        }
    }

    /// Every way to delete a profile asks `mayDeleteProfile` first, which wants the phone's owner for your own, and adult or
    /// child is set in one place.
    @Test func yourOwnProfileGoesOnlyAfterAsking() throws {
        let files = try Self.swiftFiles(in: ["Shared"])
        let deletes = ["profiles.people.removeAll", "profiles.remove(", " deleteProfile(id)", "model.deleteProfile("]
        // A seed takes someone out of a UI test's throwaway vault.
        for file in files where !file.path.hasSuffix("AppModel+Stories.swift") {
            let source = file.source.replacingOccurrences(of: "func deleteProfile(", with: "")
            let isUsed = deletes.contains { source.contains($0) }
            if isUsed { #expect(source.contains("await mayDeleteProfile(") || source.contains("await model.mayDeleteProfile("), "\(file.path) deletes a profile without asking") }
            #expect(!source.contains("binding(\\.stage"), "\(file.path) sets adult or child without asking")
        }
    }

    /// A copy is taken in at one place, once `mayRestore` has agreed.
    @Test func aCopyIsTakenInOnlyAfterAsking() throws {
        let backup = "Shared/Model/AppModel+Backup.swift"
        let files = try Self.swiftFiles(in: ["Shared"])
        let source = files.first { $0.path.hasSuffix(backup) }?.source ?? ""
        let asks = try #require(source.range(of: "guard await mayRestore(copy) else")), takes = try #require(source.range(of: ".restoring(copy)"))
        #expect(asks.lowerBound < takes.lowerBound)
        for file in files where !file.path.hasSuffix(backup) { #expect(!file.source.contains("$0.restoring("), "\(file.path)") }
    }

    /// Apple has one model on the device and one on its servers. Everything said to stay on the device
    /// names the first, in one place, and the second is used only by the brain the user has to choose.
    @Test func whatStaysOnTheDeviceNamesApplesOnDeviceModel() throws {
        let named = "Shared/Brain/OnDeviceModel.swift", server = "Shared/Brain/BrainClients.swift"
        let files = try Self.swiftFiles(in: Self.appFolders)
        #expect(files.contains { $0.path.hasSuffix(named) && $0.source.contains("LanguageModelSession(model: SystemLanguageModel.default,") })
        for file in files where !file.path.hasSuffix(named) {
            let opens = file.source.components(separatedBy: "LanguageModelSession(").count - 1
            #expect(opens == (file.path.hasSuffix(server) ? 1 : 0), "\(file.path) opens a session of its own: use OnDeviceModel.session")
            if !file.path.hasSuffix(server) {
                #expect(!file.source.contains("PrivateCloudComputeLanguageModel"), "\(file.path) names Apple's server model")
            }
        }
        // The one session there is the server brain's own, never the on-device brain's.
        let brains = try #require(files.first { $0.path.hasSuffix(server) }).source
        let onDevice = try #require(brains.range(of: "enum OnDeviceBrain")), cloud = try #require(brains.range(of: "enum PrivateCloudBrain"))
        let session = try #require(brains.range(of: "LanguageModelSession("))
        #expect(onDevice.lowerBound < cloud.lowerBound && session.lowerBound > cloud.lowerBound)
    }

    /// Every send to a brain on the user's own key is counted (`AppModel.counted`), so a new one can't be left out of
    /// what is spent. These are the only files that send without it, and none of them asks a brain anything.
    @Test func everySendToABrainIsCounted() throws {
        let sends = ["GuardedHTTP.send(", "GuardedHTTP.stream("]
        let plain: [String: Int] = [
            // The one counted send itself, and in AppModel Check key, which asks for a list of models, and the
            // streamed answer, which is counted beside it.
            "AppModel+Costs.swift": 1, "AppModel.swift": 2,
            // An everyday answer, counted beside it as it ends, and after an error.
            "AppModel+Everyday.swift": 1,
            "AppModel+HomeLink.swift": 1, "AppModel+OutsideLists.swift": 1, "AppModel+MailSignIn.swift": 4, "AppModel+MailCleanUp.swift": 1,
            "AppModel+FoodLabels.swift": 1, "AppModel+BookLookUp.swift": 1
        ]
        for file in try Self.swiftFiles(in: ["Shared"]) {
            let name = URL(fileURLWithPath: file.path).lastPathComponent
            let count = sends.map { file.source.components(separatedBy: $0).count - 1 }.reduce(0, +)
            #expect(count == plain[name] ?? 0, "\(name) sends without counting what it costs: use `counted`")
            // Whoever counts a send looks at the limits before it.
            if file.source.contains("await counted(") || file.source.contains("await self.counted("), name != "AppModel+Costs.swift" {
                #expect(["agreeCost(", "holdsForCost(", "costStop("].contains { file.source.contains($0) }, "\(name) never looks at the limits")
            }
        }
        let app = try #require(try Self.swiftFiles(in: ["Shared/Model"]).first { $0.path.hasSuffix("/AppModel.swift") }).source
        #expect(app.contains("result.spent = count(stream, from: counting)") && app.contains("count(stream, from: counting, after: error)"))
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

    /// Apple's required-reason APIs: a target whose code reads file timestamps declares it in its
    /// privacy manifest, with C617.1 (only files in its own container or app group). The app, the
    /// widget and the share extension each link `CaptureInbox`, which ages its files that way.
    @Test func everyTargetThatReadsFileTimestampsDeclaresIt() throws {
        let timestampAPIs = ["attributesOfItem", ".modificationDate", "contentModificationDateKey",
                             "creationDateKey", "fileModificationDate", "lstat(", "fstat("]
        let targets: [(manifest: String, folders: [String])] = [
            ("Shared/PrivacyInfo.xcprivacy", ["Shared", "Sources/InglenookCore"]),
            ("Widget/PrivacyInfo.xcprivacy", ["Widget", "Shared/Briefing", "Sources/InglenookCore"]),
            ("ShareExtension/PrivacyInfo.xcprivacy", ["ShareExtension", "Sources/InglenookCore/Capture"])
        ]
        for target in targets {
            let files = try Self.swiftFiles(in: target.folders)
            let reads = files.contains { file in timestampAPIs.contains { file.source.contains($0) } }
            let url = Self.repo.appendingPathComponent(target.manifest)
            let manifest = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            #expect(!manifest.isEmpty, "\(target.manifest) is missing")
            guard reads else { continue }
            #expect(Self.declaredReasons(in: manifest, category: "NSPrivacyAccessedAPICategoryFileTimestamp") == ["C617.1"],
                    "\(target.manifest) must declare file timestamps with C617.1")
        }
    }

    /// The reason codes a privacy manifest gives for one category of API, read from the plist.
    static func declaredReasons(in manifest: String, category: String) -> [String] {
        guard let data = manifest.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let types = plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] else { return [] }
        return types.first { $0["NSPrivacyAccessedAPIType"] as? String == category }?["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
    }

    /// The app switcher's snapshot must show nothing private, even with a sheet open. A cover laid
    /// over the root view sits under sheets, so the cover has a window of its own above alerts,
    /// shown as the scene stops being active, and the app installs it. UI tests can't take that
    /// snapshot, so this checks the code is there.
    @Test func theAppSwitcherCoverIsAWindowAboveSheets() throws {
        let files = try Self.swiftFiles(in: ["Shared"])
        let cover = try #require(files.first { $0.path.hasSuffix("Shared/PrivacyCoverWindow.swift") }, "the cover's window has moved: name its new file here")
        #expect(cover.source.contains("UIWindow.Level.alert + 1"))
        #expect(cover.source.contains("UIScene.willDeactivateNotification"))
        #expect(cover.source.contains("PrivacyCover()"))
        let app = try #require(files.first { $0.path.hasSuffix("Shared/InglenookApp.swift") })
        #expect(app.source.contains("PrivacyCoverWindows.shared.install"))
    }

    /// Nothing Inglenook writes goes into a backup: the vault, and the files outside it (rule 10's
    /// four, and any other). A file that writes to disk marks what it writes, unless it writes only
    /// into the temporary folder, which iOS never backs up.
    @Test func everyFileWrittenIsKeptOutOfBackups() throws {
        let writes = [".write(to:", "AVAudioFile(forWriting:", "FileHandle(forWritingTo", "createFile(atPath"]
        let marks = ["BackupExclusion.exclude", "isExcludedFromBackup", "excludeFromBackup"]
        // Each writes only into `FileManager.default.temporaryDirectory`.
        let temporaryOnly = ["Shared/Sources/PhotoSharing.swift", "Shared/Model/AppModel.swift"]
        let files = try Self.swiftFiles(in: Self.appFolders)
        var writers = 0
        for file in files where writes.contains(where: file.source.contains) {
            writers += 1
            if temporaryOnly.contains(where: file.path.hasSuffix) {
                #expect(file.source.contains("temporaryDirectory"), "\(file.path) no longer writes to the temporary folder")
                continue
            }
            #expect(marks.contains(where: file.source.contains), "\(file.path) writes a file without keeping it out of backups")
        }
        #expect(writers >= 5)
    }
}
