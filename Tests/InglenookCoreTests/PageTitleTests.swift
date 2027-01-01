import Foundation
import Testing
@testable import InglenookCore

/// A page is called what the row that opened it says. The rows of the search, and the features in Everyday
/// and Family, are named by `SettingsPlace` and `FeaturePlace`, so their pages are checked against those, read from the source.
@Suite("A page has its row's name")
struct PageTitleTests {
    /// Each case and the view it opens, from a `page` switch: "case .bills: BillsView()".
    static func pages(in block: String) -> [(place: String, view: String)] {
        var found: [(place: String, view: String)] = [], place: String?
        for line in block.components(separatedBy: "\n") {
            var words = line.trimmingCharacters(in: .whitespaces)
            if words.hasPrefix("case ."), let colon = words.firstIndex(of: ":") {
                place = String(words[..<colon].dropFirst("case .".count))
                words = words[words.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            // The view may be on a line of its own, for one platform.
            guard let opened = place, let bracket = words.firstIndex(of: "(") else { continue }
            let view = String(words[..<bracket])
            guard view.first?.isUppercase == true, view != "EmptyView" else { continue }
            found.append((place: opened, view: view))
            place = nil
        }
        return found
    }

    /// The lines that name a view's page, from its own part of the source.
    static func titles(of view: String, in files: [RepositoryRulesTests.SourceFile]) -> [String] {
        for file in files {
            guard let start = file.source.range(of: "\nstruct \(view): View {") else { continue }
            let rest = file.source[start.upperBound...]
            let own = rest.range(of: "\n}").map { rest[..<$0.lowerBound] } ?? rest
            return own.components(separatedBy: "\n").filter { $0.contains(".pushedTitle(") || $0.contains(".navigationTitle(") }
        }
        return []
    }

    @Test func everyPageInTheSearchIsCalledWhatItsRowSays() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"])
        let source = try OutsideClearingSourceTests.source("Shared/Views/FamilyTabView.swift")
            // A feature's page is this, with what it says of itself the first time.
            .replacingOccurrences(of: "private var bare: some View {", with: "var page: some View {")
        let parts = source.components(separatedBy: "@ViewBuilder var page: some View {")
        try #require(parts.count == 3, "The two lists of pages have moved: read them where they are now")
        let family = Self.pages(in: parts[1].components(separatedBy: "\n    }\n").first ?? "")
        let settings = Self.pages(in: parts[2].components(separatedBy: "\n    }\n").first ?? "")
        #expect(family.count == FeaturePlace.allCases.count)
        #expect(settings.count == SettingsPlace.allCases.filter { !$0.isASheet }.count)
        for (name, view) in family {
            let place = try #require(FeaturePlace(rawValue: name))
            let named = Self.titles(of: view, in: files).contains { $0.contains("\"\(place.title)\"") || $0.contains("SettingsPlace.\(name).title") }
            #expect(named, "\(view) isn't called \(place.title)")
        }
        for (name, view) in settings {
            let place = try #require(SettingsPlace(rawValue: name))
            let named = Self.titles(of: view, in: files).contains { $0.contains("\"\(place.title)\"") || $0.contains("SettingsPlace.\(name).title") }
            #expect(named, "\(view) isn't called \(place.title)")
        }
    }

    /// Home is the tab, and no page has its name.
    @Test func onlyTheTabIsCalledHome() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]) {
            #expect(!file.source.contains(".pushedTitle(\"Home\")"), "\(file.path)")
        }
    }
}
