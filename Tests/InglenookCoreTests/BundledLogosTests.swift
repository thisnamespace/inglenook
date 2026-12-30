import Foundation
import Testing
@testable import InglenookCore

/// Logos that come with a build (Michael, 30 Dec 2026): which picture shows, that none is ever in the repository, and that
/// a TestFlight build has them only on purpose.
@Suite("Logos that come with the app")
struct BundledLogosTests {
    /// Runs one of the repository's scripts, or git, and gives back how it ended and what it said.
    private static func run(_ tool: String, _ arguments: [String], environment: [String: String] = [:]) throws -> (status: Int32, said: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [tool] + arguments
        process.currentDirectoryURL = RepositoryRulesTests.repo
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let said = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: said, as: UTF8.self))
    }

    private static func text(_ path: String) throws -> String {
        try String(contentsOf: RepositoryRulesTests.repo.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: Which shows

    @Test func theOrderIsChosenThenBundledThenDownloadedThenTheTile() {
        let face = PlaceFace(payee: "TESCO STORES 3021"), id = "tesco.com", photo = Data([7])
        #expect(face.sources(look: PlaceLook(photo: photo), bundled: [id], downloads: true) == [.chosen(photo)])
        #expect(face.sources(look: PlaceLook(symbol: "star.fill", colour: .teal), bundled: [id], downloads: true).isEmpty, "A symbol chosen is a tile")
        #expect(face.sources(look: nil, bundled: [id], downloads: true) == [.bundled(id), .downloaded(id)])
        #expect(face.sources(look: nil, bundled: [id], downloads: false) == [.bundled(id)], "It needs no switch")
        #expect(face.sources(look: nil, bundled: ["asda.com"], downloads: true) == [.downloaded(id)])
        #expect(face.sources(look: nil, bundled: [], downloads: false).isEmpty)
        #expect(PlaceFace(payee: "QUAYSIDE GIFTS").sources(look: nil, bundled: [id], downloads: true).isEmpty, "Nobody on the list")
    }

    @Test func aFileIsFoundOnlyByAnIdOnTheList() {
        #expect(BundledLogos.file(for: "tesco.com") == "tesco.com.png")
        for asked in ["../tesco.com", "tesco.com/../../vault", "TESCO STORES 3021", "Tesco", "quayside.example", "", "."] {
            #expect(BundledLogos.file(for: asked) == nil, "\(asked)")
        }
        #expect(BundledLogos.ids(among: [".keep", "tesco.com.png", "asda.com.jpg", "quayside.example.png", "shell.co.uk"]) == ["tesco.com"])
        // Each id is a plain file name.
        for place in KnownPlaces.all {
            #expect(place.id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" } && !place.id.hasPrefix(".") && !place.id.contains(".."), "\(place.id)")
        }
    }

    /// Read from the app by that name, with no request and no address made from anything else.
    @Test func theyAreReadFromTheAppAndNowhereElse() throws {
        let shelf = try Self.text("Shared/Model/BundledLogoShelf.swift")
        #expect(shelf.contains("BundledLogos.file(for: id)") && shelf.contains("Bundle.main.url(forResource: BundledLogos.folder"))
        for word in ["URLRequest", "GuardedHTTP", "http", "payee", "vault"] { #expect(!shelf.contains(word), "\(word)") }
        let project = try Self.text("project.yml")
        #expect(project.components(separatedBy: "- path: CompanyLogos\n        type: folder\n        buildPhase: resources").count == 3, "In the iPhone app and the Mac app")
        // One way and not two.
        let logos = try Self.text("Shared/Model/AppModel+CompanyLogos.swift")
        let ask = try #require(OutsideClearingSourceTests.body(of: "func askForCompanyLogos(", in: logos))
        #expect(ask.contains("offersLogoDownload"))
    }

    // MARK: Never in the repository

    /// What git holds, wherever it is: nothing in the folder but the file that keeps it there, and no picture anywhere
    /// named after a company on the list.
    @Test func noLogoIsEverTrackedByGit() throws {
        let ignored = try Self.text(".gitignore").split(separator: "\n").map(String.init)
        #expect(ignored.contains("/CompanyLogos/*") && ignored.contains("!/CompanyLogos/.keep") && ignored.contains("/Config/logos-leave-out.txt"))
        // Nor the pictures saved by hand for the script, which are never copied into a build themselves.
        #expect(ignored.contains("/LogosByHand/"))
        let project = try Self.text("project.yml")
        #expect(!project.contains("LogosByHand"))
        #expect(!ignored.contains { $0.hasPrefix("!/CompanyLogos") && $0 != "!/CompanyLogos/.keep" })
        // A copy of the repository with no git, or no git here, has nothing to list.
        guard FileManager.default.fileExists(atPath: RepositoryRulesTests.repo.appendingPathComponent(".git").path) else { return }
        // In CI's container the checkout belongs to somebody else, which git refuses to read unless a settings file allows it.
        let settings = FileManager.default.temporaryDirectory.appendingPathComponent("git-\(UUID().uuidString)")
        try Data("[safe]\n\tdirectory = *\n".utf8).write(to: settings)
        defer { try? FileManager.default.removeItem(at: settings) }
        let listed = try Self.run("git", ["ls-files"], environment: ["GIT_CONFIG_GLOBAL": settings.path])
        guard listed.status != 127 else { return }
        #expect(listed.status == 0)
        let files = listed.said.split(separator: "\n").map(String.init)
        #expect(files.contains("project.yml"))
        #expect(files.filter { $0.lowercased().hasPrefix("companylogos/") } == ["CompanyLogos/.keep"])
        #expect(!files.contains { $0.lowercased().hasPrefix("logosbyhand/") })
        let ids = Set(KnownPlaces.all.map(\.id)), pictures: Set<String> = ["png", "jpg", "jpeg", "svg", "pdf", "webp", "ico", "avif", "gif", "heic"]
        for file in files {
            let url = URL(fileURLWithPath: "/" + file)
            guard pictures.contains(url.pathExtension.lowercased()) else { continue }
            #expect(!ids.contains(url.deletingPathExtension().lastPathComponent.lowercased()), "\(file) is a company's logo")
        }
    }

    // MARK: Never in a release by accident

    @Test func theReleaseScriptRefusesThemUnlessToldTo() throws {
        let lines = try Self.text("scripts/testflight.sh").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let archive = try #require(lines.firstIndex { $0.hasPrefix("xcodebuild archive") })
        let export = try #require(lines.firstIndex { $0.hasPrefix("xcodebuild -exportArchive") })
        let before = try #require(lines.firstIndex { $0 == "scripts/company-logos.sh check" })
        let after = try #require(lines.firstIndex { $0.contains("! scripts/company-logos.sh check \"$OUT/Inglenook.xcarchive\"") })
        #expect(before < archive && archive < after && after < export)
        #expect(lines[before - 1] == "if [ \"$LOGOS\" = 0 ]; then" && lines[after].hasPrefix("if [ \"$LOGOS\" = 0 ] &&"))
        #expect(lines.contains("LOGOS=0") && lines.filter { $0.contains("LOGOS=1") } == ["--with-company-logos) LOGOS=1 ;;"], "Only the flag lets them in")
    }

    @Test func theCheckFindsOneInAnArchive() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("logos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        let app = place.appendingPathComponent("Products/Applications/Inglenook.app/CompanyLogos")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data().write(to: app.appendingPathComponent(".keep"))
        let empty = try Self.run("sh", ["scripts/company-logos.sh", "check", place.path])
        #expect(empty.status == 0)
        try Data([1]).write(to: app.appendingPathComponent("quayside.example.png"))
        let full = try Self.run("sh", ["scripts/company-logos.sh", "check", place.path])
        #expect(full.status == 1)
    }

    /// The script that gets them, against a pretend server on this computer: scripts/tests/test_company_logos.py.
    @Test func theScriptKeepsToItsRules() throws {
        let python = try Self.run("python3", ["-c", "import sys; sys.exit(sys.version_info < (3, 9))"])
        // Not every machine that runs these tests has it.
        guard python.status == 0 else { return }
        let tests = try Self.run("python3", ["scripts/tests/test_company_logos.py"])
        #expect(tests.status == 0, "Run python3 scripts/tests/test_company_logos.py to see which failed")
        // And it draws and paces as the app does. How many places it looks in is its own: it runs on one Mac, now and then.
        let script = try Self.text("scripts/fetch-company-logos.py")
        #expect(script.contains("\nSIDE = \(CompanyLogos.side)\n") && script.contains("\nGOOD = \(LogoHunt.good)\n") && script.contains("\nLEAST = \(LogoHunt.least)\n"))
        #expect(script.contains("\nMOST_REDIRECTS = \(ShopAddress.mostRedirects)\n"))
        #expect(script.contains("\nGIVES_UP_AFTER = \(CompanyLogos.givesUpAfter)\n") && script.contains("\nPAUSE = \(CompanyLogos.pause)\n"))
    }
}
