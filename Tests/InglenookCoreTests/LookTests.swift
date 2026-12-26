import Foundation
import Testing
@testable import InglenookCore

/// Looks (design pass group 7): every text and control pair passes in every look, in light, dark and
/// Increase Contrast, and every Form and List takes the look through one modifier.
@Suite("Looks")
struct LookTests {
    /// One appearance to check a look in.
    struct Appearance: CustomStringConvertible {
        let dark: Bool
        let increasedContrast: Bool
        var description: String { (dark ? "dark" : "light") + (increasedContrast ? ", Increase Contrast" : "") }
    }

    static let appearances = [false, true].flatMap { dark in
        [false, true].map { Appearance(dark: dark, increasedContrast: $0) }
    }

    /// Text at 4.5:1 and controls, symbols and fills at 3:1, on the page and on a card.
    @Test(arguments: Look.allCases)
    func everyPairPasses(_ look: Look) {
        let c = look.colours
        for appearance in Self.appearances {
            let d = appearance.dark
            let muted = appearance.increasedContrast ? LookInk.inkMutedHigh : LookInk.inkMuted
            let text: [(String, LookPair)] = [
                ("ink", LookInk.ink), ("muted ink", muted), ("accent ink", c.accentInk),
                ("ember ink", LookInk.emberInk), ("brass ink", LookInk.brassInk), ("danger", LookInk.danger)
            ]
            let controls: [(String, LookPair)] = [
                ("accent", c.accent), ("control outline", LookInk.borderControl),
                ("ember", LookInk.ember), ("brass", LookInk.brass), ("danger", LookInk.danger)
            ]
            for (surfaceName, surface) in [("page", c.page), ("card", c.card)] {
                let ground = surface.colour(dark: d)
                for (name, colour) in text {
                    let ratio = colour.colour(dark: d).contrast(with: ground)
                    #expect(ratio >= 4.5, "\(look.name), \(appearance): \(name) on the \(surfaceName) is \(ratio)")
                }
                for (name, colour) in controls {
                    let ratio = colour.colour(dark: d).contrast(with: ground)
                    #expect(ratio >= 3, "\(look.name), \(appearance): \(name) on the \(surfaceName) is \(ratio)")
                }
            }
            let onFill = c.onAccent.colour(dark: d).contrast(with: c.accent.colour(dark: d))
            #expect(onFill >= 4.5, "\(look.name), \(appearance): text on the accent is \(onFill)")
            for (name, colour) in [("ink", LookInk.ink), ("accent ink", c.accentInk)] {
                let ratio = colour.colour(dark: d).contrast(with: c.accentWash.colour(dark: d))
                #expect(ratio >= 4.5, "\(look.name), \(appearance): \(name) on the accent wash is \(ratio)")
            }
        }
    }

    /// The accent is the only colour a look may change, and it never takes a meaning's hue.
    @Test func theAccentKeepsClearOfTheFourMeanings() throws {
        for look in Look.allCases {
            for dark in [false, true] {
                let accent = try #require(look.colours.accent.colour(dark: dark).hue)
                for meaning in LookInk.meanings {
                    let hue = try #require(meaning.colour.colour(dark: dark).hue)
                    let apart = min(abs(accent - hue), 360 - abs(accent - hue))
                    #expect(apart >= 30, "\(look.name)'s accent is close to \(meaning.name)")
                }
            }
        }
    }

    /// Warm and Standard keep the tile; only Future brings its own accent.
    @Test func onlyFutureChangesTheAccent() {
        #expect(Look.warm.colours.accent == Look.standard.colours.accent)
        #expect(Look.warm.colours.accentInk == Look.standard.colours.accentInk)
        #expect(Look.future.colours.accent != Look.standard.colours.accent)
        #expect(Look.allCases.filter(\.setsAccent) == [.future])
        #expect(Look.allCases.filter(\.setsColours) == [.warm, .future])
    }

    @Test func theTableIsKept() {
        #expect(Look.warm.colours.page == LookPair("#F7F1E7", "#16120E"))
        #expect(Look.warm.colours.card == LookPair("#FFFEFC", "#26201B"))
        #expect(Look.future.colours.page == LookPair("#E8EEFB", "#070B18"))
        #expect(Look.future.colours.card == LookPair("#FFFFFF", "#141C32"))
        #expect(Look.standard.displayTitles == .serif)
        #expect(Look.warm.displayTitles == .serif)
        #expect(Look.future.displayTitles == .expanded)
        #expect(Look.standard.suggestedVoiceName == nil)
        #expect(Look.warm.suggestedVoiceName == "Crisp and cheerful")
        #expect(Look.future.suggestedVoiceName == "Robot")
        #expect(LookColour("#1f4fc0").hex == "#1F4FC0")
    }

    /// Warm's voice is one that comes with Inglenook. Robot is found by name once it is added, and
    /// until then choosing Future leaves the voice as it is.
    @Test func warmsVoiceIsAStarter() {
        #expect(MadeVoice.starters.contains { $0.name == Look.warm.suggestedVoiceName })
    }

    /// The look is kept with the app's settings, and a vault from before looks, or from a newer build
    /// with a look this one doesn't know, opens in the standard look.
    @Test func theChoiceIsKeptAndFallsBack() throws {
        var settings = AppSettings()
        #expect(settings.look == .standard)
        settings.look = .future
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).look == .future)
        let older = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(older.look == .standard)
        let newer = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"look":"neon"}"#.utf8))
        #expect(newer.look == .standard)
    }

    // MARK: - One modifier on every Form and List

    /// Every `Form` and `List` the apps draw takes `.lookPage()` in its own chain of modifiers, so
    /// Standard sets nothing and the other looks set their page in one place.
    @Test func everyFormAndListTakesTheLook() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"])
        // The share extension's sheet keeps the standard look, as the widget does: it is built
        // without InglenookCore and never reads the vault's choice.
        let standardOnly = ["Shared/Capture/ShareSheetView.swift"]
        // Owned by the helper making the Robot voice on 26 Dec 2026, so not changed with the rest.
        // Take each off this list as `.lookPage()` is added to it.
        let waiting = ["Shared/Views/MakeVoiceView.swift", "Shared/Views/VoiceSettingsSection.swift"] + standardOnly
        var found = 0
        var missing: [String] = []
        for file in files where !waiting.contains(where: { file.path.hasSuffix($0) }) {
            for container in SwiftScan.containers(in: file.source) {
                found += 1
                if !container.modifiers.contains("lookPage") {
                    let name = file.path.components(separatedBy: "/Shared/").last ?? file.path
                    missing.append("Shared/\(name):\(container.line) \(container.kind)")
                }
            }
        }
        #expect(found > 50, "The scan found only \(found) Forms and Lists: has it stopped seeing them?")
        #expect(missing.isEmpty, "Add .lookPage() to: \(missing.joined(separator: ", "))")
    }

    @Test func theScanReadsChains() {
        let source = #"""
        var body: some View {
            // List { in a comment }
            Form {
                Text("List { in a string \(a ? "x" : "y")")
            }
            .navigationTitle("Look")
            .toolbar { Button("Done") { } }
            .alert("Stop?", isPresented: $asking) { Button("Stop") { } } message: { Text("Sure?") }
            .lookPage()
        }
        var other: some View { List(items) { Text($0) }.listStyle(.plain) }
        var name: some View { ReadingList { } }
        """#
        let found = SwiftScan.containers(in: source)
        #expect(found.map(\.kind) == ["Form", "List"])
        #expect(found.first?.modifiers == ["navigationTitle", "toolbar", "alert", "lookPage"])
        #expect(found.first?.line == 3)
        #expect(found.last?.modifiers == ["listStyle"])
    }
}

/// A small reader of Swift source: enough to find `Form {` and `List {` and the modifiers chained on
/// them, past comments and strings.
enum SwiftScan {
    struct Container {
        let kind: String
        let line: Int
        let modifiers: [String]
    }

    static func containers(in source: String) -> [Container] {
        let chars = Array(source)
        var found: [Container] = []
        var i = 0
        var line = 1
        while i < chars.count {
            let c = chars[i]
            if c == "\n" { line += 1; i += 1; continue }
            if let next = skipCommentOrString(chars, i) {
                line += chars[i..<next].filter { $0 == "\n" }.count
                i = next
                continue
            }
            if isIdentifierStart(c), i == 0 || !isIdentifierPart(chars[i - 1]) && chars[i - 1] != "." {
                var end = i
                while end < chars.count, isIdentifierPart(chars[end]) { end += 1 }
                let word = String(chars[i..<end])
                if word == "Form" || word == "List", let afterOpen = opening(chars, end) {
                    let modifiers = chain(chars, afterOpen)
                    found.append(Container(kind: word, line: line, modifiers: modifiers))
                }
                i = end
                continue
            }
            i += 1
        }
        return found
    }

    /// After `Form` or `List`: optional arguments, then the content's braces. The index after them.
    private static func opening(_ chars: [Character], _ start: Int) -> Int? {
        var i = skipSpace(chars, start, newlines: false)
        if i < chars.count, chars[i] == "(" {
            guard let close = matching(chars, i) else { return nil }
            i = skipSpace(chars, close, newlines: false)
        }
        guard i < chars.count, chars[i] == "{" else { return nil }
        return matching(chars, i)
    }

    /// The names of the modifiers chained after `start`.
    private static func chain(_ chars: [Character], _ start: Int) -> [String] {
        var names: [String] = []
        var i = start
        while true {
            i = skipSpace(chars, i, newlines: true)
            guard i < chars.count, chars[i] == "." else { return names }
            var end = i + 1
            while end < chars.count, isIdentifierPart(chars[end]) { end += 1 }
            guard end > i + 1 else { return names }
            names.append(String(chars[(i + 1)..<end]))
            i = end
            while true {
                let j = skipSpace(chars, i, newlines: false)
                if j < chars.count, chars[j] == "(" || chars[j] == "{", let close = matching(chars, j) {
                    i = close
                    continue
                }
                // A labelled trailing closure: `} message: {`.
                var k = j
                while k < chars.count, isIdentifierPart(chars[k]) { k += 1 }
                guard k > j, k < chars.count, chars[k] == ":" else { break }
                let b = skipSpace(chars, k + 1, newlines: false)
                guard b < chars.count, chars[b] == "{", let close = matching(chars, b) else { break }
                i = close
            }
        }
    }

    /// The index after the bracket that closes the one at `open`.
    private static func matching(_ chars: [Character], _ open: Int) -> Int? {
        var depth = 0
        var i = open
        while i < chars.count {
            if let next = skipCommentOrString(chars, i) { i = next; continue }
            switch chars[i] {
            case "(", "{", "[": depth += 1
            case ")", "}", "]":
                depth -= 1
                if depth == 0 { return i + 1 }
            default: break
            }
            i += 1
        }
        return nil
    }

    /// Past a comment or a string literal starting at `i`, or nil if there is none there.
    private static func skipCommentOrString(_ chars: [Character], _ i: Int) -> Int? {
        guard i < chars.count else { return nil }
        if chars[i] == "/", i + 1 < chars.count {
            if chars[i + 1] == "/" {
                var j = i
                while j < chars.count, chars[j] != "\n" { j += 1 }
                return j
            }
            if chars[i + 1] == "*" {
                var j = i + 2
                while j + 1 < chars.count, !(chars[j] == "*" && chars[j + 1] == "/") { j += 1 }
                return min(j + 2, chars.count)
            }
        }
        var start = i
        var hashes = 0
        while start < chars.count, chars[start] == "#" { hashes += 1; start += 1 }
        guard start < chars.count, chars[start] == "\"" else { return nil }
        let multiline = start + 2 < chars.count && chars[start + 1] == "\"" && chars[start + 2] == "\""
        let quote = multiline ? 3 : 1
        var j = start + quote
        let interpolation: [Character] = ["\\"] + Array(repeating: "#", count: hashes) + ["("]
        while j < chars.count {
            if chars[j] == "\\", Array(chars[j..<min(j + interpolation.count, chars.count)]) == interpolation {
                guard let close = matching(chars, j + interpolation.count - 1) else { return chars.count }
                j = close
                continue
            }
            if chars[j] == "\\", hashes == 0 { j += 2; continue }
            if chars[j] == "\"" {
                let closesQuote = (0..<quote).allSatisfy { j + $0 < chars.count && chars[j + $0] == "\"" }
                let closesHashes = (0..<hashes).allSatisfy { j + quote + $0 < chars.count && chars[j + quote + $0] == "#" }
                if closesQuote && closesHashes { return j + quote + hashes }
            }
            j += 1
        }
        return chars.count
    }

    private static func skipSpace(_ chars: [Character], _ start: Int, newlines: Bool) -> Int {
        var i = start
        while i < chars.count {
            if chars[i] == " " || chars[i] == "\t" || (newlines && chars[i] == "\n") { i += 1; continue }
            if newlines, let next = skipCommentOnly(chars, i) { i = next; continue }
            // `#if os(iOS)` and its partners inside a chain: both branches count as the chain.
            if newlines, chars[i] == "#", i + 1 < chars.count, chars[i + 1].isLetter {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            break
        }
        return i
    }

    private static func skipCommentOnly(_ chars: [Character], _ i: Int) -> Int? {
        guard i + 1 < chars.count, chars[i] == "/", chars[i + 1] == "/" || chars[i + 1] == "*" else { return nil }
        return skipCommentOrString(chars, i)
    }

    private static func isIdentifierStart(_ c: Character) -> Bool { c.isLetter || c == "_" }
    private static func isIdentifierPart(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
}
