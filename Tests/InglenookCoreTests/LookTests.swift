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

    /// `colour` over `ground`, as a see-through fill draws it.
    private static func blend(_ colour: LookColour, _ amount: Double, over ground: LookColour) -> LookColour {
        func channel(_ top: Int, _ under: Int) -> Int { Int((Double(top) * amount + Double(under) * (1 - amount)).rounded()) }
        var mixed = ground
        mixed.red = channel(colour.red, ground.red)
        mixed.green = channel(colour.green, ground.green)
        mixed.blue = channel(colour.blue, ground.blue)
        return mixed
    }

    /// A person's disc holds their letter, and in dark stands out on a card. The bar beside an event is the deeper of their
    /// two colours in light and dark.
    @Test(arguments: Look.allCases)
    func aPersonsColourShowsOnACard(_ look: Look) {
        #expect(LookInk.people.count == 6)
        for (slot, person) in LookInk.people.enumerated() {
            for dark in [false, true] {
                let card = look.colours.card.colour(dark: dark)
                let letter = LookInk.ink.colour(dark: dark).contrast(with: person.colour(dark: dark))
                #expect(letter >= 4.5, "\(look.name), person \(slot + 1): the letter is \(letter)")
                let bar = person.dark.contrast(with: card)
                #expect(bar >= 3, "\(look.name), person \(slot + 1): the bar on a card is \(bar)")
            }
        }
    }

    /// The symbol of a row in Settings and Connections, on its quiet square in dark and in white on its colour in light.
    @Test(arguments: Look.allCases)
    func aRowsSymbolShowsOnItsSquare(_ look: Look) {
        // The system's grey, for the device's own apps.
        let tints = [("tint", look.colours.accent), ("brass", LookInk.brass), ("grey", LookPair("#8E8E93", "#8E8E93"))]
        let card = look.colours.card
        for (name, tint) in tints {
            let square = Self.blend(tint.dark, LookInk.squareInDark, over: card.dark)
            let dark = tint.dark.contrast(with: square), light = card.light.contrast(with: tint.light)
            #expect(dark >= 3, "\(look.name), dark: \(name) on its square is \(dark)")
            #expect(light >= 3, "\(look.name), light: the symbol on \(name) is \(light)")
        }
    }

    /// A button that can't be used yet still says what it is, in muted ink on the grey the system fills it with.
    @Test(arguments: Look.allCases)
    func aButtonThatIsOffIsStillRead(_ look: Look) {
        for dark in [false, true] {
            for ground in [look.colours.page, look.colours.card] {
                let fill = Self.blend(LookColour("#767680"), dark ? 0.24 : 0.12, over: ground.colour(dark: dark))
                let ratio = LookInk.inkMuted.colour(dark: dark).contrast(with: fill)
                #expect(ratio >= 4.5, "\(look.name), \(dark ? "dark" : "light"): \(ratio)")
            }
        }
    }

    /// The bar with Undo is on the accent wash: its words and Undo are checked with every pair, and this is the mark of a
    /// problem.
    @Test(arguments: Look.allCases)
    func aProblemShowsOnTheUndoBar(_ look: Look) {
        for dark in [false, true] {
            let ratio = LookInk.danger.colour(dark: dark).contrast(with: look.colours.accentWash.colour(dark: dark))
            #expect(ratio >= 3, "\(look.name), \(dark ? "dark" : "light"): \(ratio)")
        }
    }

    /// The colour sets the apps draw with are the colours checked here.
    @Test func theColourSetsAreTheOnesChecked() throws {
        struct ColourSet: Decodable {
            struct Entry: Decodable {
                struct Appearance: Decodable { let value: String }
                struct Colour: Decodable { let components: [String: String] }
                let appearances: [Appearance]?
                let color: Colour
            }
            let colors: [Entry]
        }
        let tile = Look.standard.colours
        var sets: [(String, LookPair)] = [
            ("AccentColor", tile.accent), ("TileInk", tile.accentInk), ("OnTile", tile.onAccent), ("TileWash", tile.accentWash),
            ("InkMuted", LookInk.inkMuted), ("Ember", LookInk.ember), ("EmberInk", LookInk.emberInk),
            ("Brass", LookInk.brass), ("BrassInk", LookInk.brassInk), ("Danger", LookInk.danger)
        ]
        for (slot, person) in LookInk.people.enumerated() { sets.append(("Person\(slot + 1)", person)) }
        for catalogue in ["iOS", "macOS", "Widget"] {
            for (name, pair) in sets {
                let file = RepositoryRulesTests.repo.appendingPathComponent("Assets/\(catalogue)/Assets.xcassets/\(name).colorset/Contents.json")
                let read = try JSONDecoder().decode(ColourSet.self, from: Data(contentsOf: file))
                func hex(_ appearances: [String]) -> String? {
                    let entry = read.colors.first { ($0.appearances ?? []).map(\.value) == appearances }
                    guard let parts = entry?.color.components else { return nil }
                    let digits = ["red", "green", "blue"].compactMap { parts[$0]?.dropFirst(2) }
                    return "#" + digits.joined()
                }
                let light = hex([]), dark = hex(["dark"])
                #expect(light == pair.light.hex, "\(catalogue), \(name), light")
                #expect(dark == pair.dark.hex, "\(catalogue), \(name), dark")
            }
        }
    }

    /// Every prominent button in the tint is `.tile`, whose label is read on and off. The red Stop on a dark screen is not
    /// in the tint.
    @Test func prominentButtonsShareOneStyle() throws {
        let own = ["Shared/Views/TileButtonStyle.swift", "Shared/Views/DarkScreen.swift"]
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where !own.contains(where: { file.path.hasSuffix($0) }) {
            let plain = file.source.contains(".buttonStyle(.borderedProminent)")
            #expect(!plain, "Use .buttonStyle(.tile) in \(file.path)")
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
        #expect(Look.standard.suggestedVoices == LookVoices(woman: ["Emma"], man: ["George"], womanKeepsChosen: true))
        #expect(Look.warm.suggestedVoices == LookVoices(woman: ["Family voice 1", "Crisp and cheerful"],
                                                        man: ["Family voice 2", "Calm and deep"]))
        #expect(Look.future.suggestedVoices == LookVoices(woman: ["Clear and bright"], man: ["Steady and low"]))
        #expect(LookColour("#1f4fc0").hex == "#1F4FC0")
    }

    /// Each look offers two voices, found by name. Warm's are starters in every build, since the
    /// family voices are never starters anyone sees; a name this build hasn't got is passed over.
    @Test func eachLookFindsItsVoicesByName() throws {
        let warm = Look.warm.suggestedVoices
        #expect(LookVoices.first(of: warm.woman)?.name == "Crisp and cheerful")
        #expect(LookVoices.first(of: warm.man)?.name == "Calm and deep")
        #expect(LookVoices.first(of: Look.standard.suggestedVoices.woman)?.name == "Emma")
        #expect(LookVoices.first(of: ["Nobody's voice"]) == nil)
        #expect(LookVoices.first(of: []) == nil)
        // The first name found wins, whatever the order of the voices it is looked for among.
        let heart = try #require(MadeVoice.starters.first { $0.name == "Heart" })
        let emma = try #require(MadeVoice.starters.first { $0.name == "Emma" })
        #expect(LookVoices.first(of: ["Heart", "Emma"], among: [emma, heart])?.name == "Heart")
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

    // MARK: - One modifier on every Form and List, and one on every Section

    /// The share extension's sheet keeps the standard look, as the widget does: it is built without
    /// InglenookCore and never reads the vault's choice.
    static let standardOnly = ["Shared/Capture/ShareSheetView.swift"]

    /// Every container of the kinds given in `Shared/` that lacks a modifier, as "file:line kind",
    /// and how many of those kinds the scan found.
    static func missing(_ modifier: String, on kinds: Set<String>,
                        waiting: [String] = []) throws -> (found: Int, missing: [String]) {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"])
        var found = 0
        var missing: [String] = []
        let skipped = standardOnly + waiting
        for file in files where !skipped.contains(where: { file.path.hasSuffix($0) }) {
            for container in SwiftScan.containers(in: file.source) where kinds.contains(container.kind) {
                found += 1
                if !container.modifiers.contains(modifier) {
                    let name = file.path.components(separatedBy: "/Shared/").last ?? file.path
                    missing.append("Shared/\(name):\(container.line) \(container.kind)")
                }
            }
        }
        return (found, missing)
    }

    /// Every `Form` and `List` the apps draw takes `.lookPage()` in its own chain of modifiers, so
    /// Standard sets nothing and the other looks set their page in one place.
    @Test func everyFormAndListTakesTheLook() throws {
        let (found, missing) = try Self.missing("lookPage", on: ["Form", "List"])
        #expect(found > 50, "The scan found only \(found) Forms and Lists: has it stopped seeing them?")
        #expect(missing.isEmpty, "Add .lookPage() to: \(missing.joined(separator: ", "))")
    }

    /// Every `Section` takes `.lookRows()`, so its rows sit on the look's card colour and not the
    /// system's grey on the look's page (design pass round 2, item 1). Standard sets nothing.
    @Test func everySectionTakesTheLooksRows() throws {
        // The voice screens were being changed alongside this round, so they take the rows when that
        // work lands. Take each off this list as it does.
        let waiting: [String] = []
        let (found, missing) = try Self.missing("lookRows", on: ["Section"], waiting: waiting)
        #expect(found > 100, "The scan found only \(found) Sections: has it stopped seeing them?")
        #expect(missing.isEmpty, "Add .lookRows() to: \(missing.joined(separator: ", "))")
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
        var rows: some View {
            Section("Sam") { Text("Swimming") } footer: { Text("On Tuesdays") }
                .lookRows()
            Section { Text("Bare") }
            SectionHeader { }
        }
        """#
        let found = SwiftScan.containers(in: source)
        #expect(found.map(\.kind) == ["Form", "List", "Section", "Section"])
        #expect(found.first?.modifiers == ["navigationTitle", "toolbar", "alert", "lookPage"])
        #expect(found.first?.line == 3)
        #expect(found[1].modifiers == ["listStyle"])
        #expect(found[2].modifiers == ["lookRows"])
        #expect(found[3].modifiers.isEmpty)
    }
}

/// A small reader of Swift source: enough to find `Form {` and `List {` and the modifiers chained on
/// them, past comments and strings.
enum SwiftScan {
    struct Container {
        let kind: String
        let line: Int
        let modifiers: [String]
        /// The index of the character after the last modifier, or after the content with none.
        let end: Int
    }

    static let kinds: Set<String> = ["Form", "List", "Section"]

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
                if kinds.contains(word), let afterOpen = opening(chars, end) {
                    let (modifiers, chainEnd) = chain(chars, afterOpen)
                    found.append(Container(kind: word, line: line, modifiers: modifiers, end: chainEnd))
                }
                i = end
                continue
            }
            i += 1
        }
        return found
    }

    /// After `Form`, `List` or `Section`: optional arguments, then the content's braces and any
    /// labelled closures after them (`} footer: {`). The index after them.
    private static func opening(_ chars: [Character], _ start: Int) -> Int? {
        var i = skipSpace(chars, start, newlines: false)
        if i < chars.count, chars[i] == "(" {
            guard let close = matching(chars, i) else { return nil }
            i = skipSpace(chars, close, newlines: false)
        }
        guard i < chars.count, chars[i] == "{", var end = matching(chars, i) else { return nil }
        while let next = labelledClosure(chars, end) { end = next }
        return end
    }

    /// The index after a labelled trailing closure starting at `start`, such as ` footer: { }`.
    private static func labelledClosure(_ chars: [Character], _ start: Int) -> Int? {
        let j = skipSpace(chars, start, newlines: false)
        var k = j
        while k < chars.count, isIdentifierPart(chars[k]) { k += 1 }
        guard k > j, k < chars.count, chars[k] == ":" else { return nil }
        let b = skipSpace(chars, k + 1, newlines: false)
        guard b < chars.count, chars[b] == "{" else { return nil }
        return matching(chars, b)
    }

    /// The names of the modifiers chained after `start`, and the index after the last of them.
    private static func chain(_ chars: [Character], _ start: Int) -> ([String], Int) {
        var names: [String] = []
        var i = start
        var last = start
        while true {
            i = skipSpace(chars, i, newlines: true)
            guard i < chars.count, chars[i] == "." else { return (names, last) }
            var end = i + 1
            while end < chars.count, isIdentifierPart(chars[end]) { end += 1 }
            guard end > i + 1 else { return (names, last) }
            names.append(String(chars[(i + 1)..<end]))
            i = end
            while true {
                let j = skipSpace(chars, i, newlines: false)
                if j < chars.count, chars[j] == "(" || chars[j] == "{", let close = matching(chars, j) {
                    i = close
                    continue
                }
                // A labelled trailing closure: `} message: {`.
                guard let close = labelledClosure(chars, i) else { break }
                i = close
            }
            last = i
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

/// Light, dark or as the device is set.
@Suite("Light or dark") struct LookAppearanceTests {
    @Test func itStartsAutomaticIsKeptAndAnUnknownOneIsAutomatic() throws {
        #expect(AppSettings.standard.appearance == .automatic)
        var settings = AppSettings()
        settings.look = .warm
        settings.appearance = .dark
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(read.appearance == .dark && read.look == .warm)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"sepia"}"#.utf8)).appearance == .automatic)
    }
}
