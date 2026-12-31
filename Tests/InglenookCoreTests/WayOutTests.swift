import Foundation
import Testing

/// Every screen has one way out, at the top left, always in view and never turned off, and it is made in one place
/// (`WayOut.swift`). Read from the source, since a sheet that forgot it looks right until you are stuck in it.
@Suite struct WayOutTests {
    /// Shared/Views, with the comments and the words in strings blanked out, so that braces can be counted.
    private struct File {
        let name: String
        let code: String
    }

    private static let views: [File] = {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Shared/Views")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }.compactMap { url in
            (try? String(contentsOf: url, encoding: .utf8)).map { File(name: url.lastPathComponent, code: bare($0)) }
        }
    }()

    /// The only file that may make a way out.
    private static let ownWayOutFiles: Set<String> = ["WayOut.swift"]

    // MARK: The rule

    @Test func everySheetHasAWayOut() throws {
        #expect(Self.views.count > 100)
        var bodies: [String: String] = [:]
        var systemScreens: Set<String> = []
        for file in Self.views {
            for found in Self.matches(#"struct (\w+)[^{]*: [^{]*\bView\b[^{]*\{"#, in: file.code) {
                bodies[found.words[0]] = Self.withoutSheets(Self.block(file.code, from: found.end - 1))
            }
            for found in Self.matches(#"struct (\w+): UIViewControllerRepresentable"#, in: file.code) { systemScreens.insert(found.words[0]) }
        }
        #expect(systemScreens.contains("PhotoTaker"))

        /// Whether a screen has it, or is only a frame round one that has.
        func isLeft(_ code: String, depth: Int = 0) -> Bool {
            if code.contains(".wayOut(") { return true }
            let names = Self.names(in: code)
            if names.contains(where: { systemScreens.contains($0) }) { return true }
            guard depth < 2 else { return false }
            return names.contains { name in bodies[name].map { isLeft($0, depth: depth + 1) } ?? false }
        }

        for file in Self.views {
            for found in Self.matches(#"\.(?:sheet|fullScreenCover)\((?:item|isPresented):"#, in: file.code) {
                let shown = Self.sheet(file.code, at: found.start)
                let line = file.code.prefix(found.start).filter { $0 == "\n" }.count + 1
                let screens = Self.names(in: shown).compactMap { bodies[$0] == nil ? nil : $0 }
                let isFine: Bool
                if shown.contains(".wayOut(") {
                    isFine = true
                } else if screens.isEmpty {
                    // Made by a function or a property beside it, or handed in by whoever uses the row.
                    let helpers = Self.matches(#"\b([a-z]\w*)\b"#, in: shown).compactMap { Self.helper($0.words[0], in: file.code) }
                    isFine = isLeft(shown) || helpers.contains { isLeft($0) } || shown.contains("form()")
                } else {
                    // Each screen it can show, and not only one of them.
                    isFine = screens.allSatisfy { name in
                        systemScreens.contains(name) || isLeft(bodies[name] ?? "")
                    }
                }
                #expect(isFine, "\(file.name), line \(line): a sheet with no wayOut. It shows \(screens)")
            }
        }
    }

    @Test func theWayOutIsMadeInOnePlace() {
        for file in Self.views where !Self.ownWayOutFiles.contains(file.name) {
            for own in ["interactiveDismissDisabled", "navigationBarBackButtonHidden", ".cancellationAction"] {
                #expect(!file.code.contains(own), "\(file.name) has \(own): use wayOut")
            }
        }
    }

    /// A Mac's sheet can't be swiped away, but an iPhone's needs a button as much: Today over Home had one on the Mac only.
    @Test func noWayOutIsForTheMacAlone() {
        // The Mac's own share sheet stands in for iOS's, so it is on the Mac alone.
        for file in Self.views where file.name != "OutboundSheet.swift" {
            var conditions: [String] = []
            for line in file.code.split(separator: "\n", omittingEmptySubsequences: false).map({ $0.trimmingCharacters(in: .whitespaces) }) {
                if line.hasPrefix("#if ") {
                    conditions.append(String(line.dropFirst(4)))
                } else if line.hasPrefix("#else") {
                    // The other side of whatever it was: of iOS, that is the Mac.
                    let was = conditions.popLast() ?? ""
                    conditions.append(was == "os(iOS)" ? "os(macOS)" : "")
                } else if line.hasPrefix("#endif") {
                    _ = conditions.popLast()
                } else if line.contains(".wayOut(") {
                    #expect(!conditions.contains("os(macOS)"), "\(file.name) has a way out on the Mac only")
                }
            }
        }
    }

    /// Save says what is missing. It is never grey without a word.
    @Test func whatAFormIsForIsNeverTurnedOff() {
        for file in Self.views where !Self.ownWayOutFiles.contains(file.name) {
            for found in Self.matches(#"ToolbarItem\(placement: \.confirmationAction\) \{"#, in: file.code) {
                let button = Self.block(file.code, from: found.end - 1)
                #expect(!button.contains(".disabled("), "\(file.name) has a main button that can be turned off: use saveButton")
            }
        }
    }

    /// Somewhere to write more than a line asks before it closes on what was written. A plain Close would drop it.
    @Test func whatWasWrittenIsAskedAbout() {
        var asks = 0
        for file in Self.views {
            for found in Self.matches(#"struct (\w+)[^{]*: [^{]*\bView\b[^{]*\{"#, in: file.code) {
                let screen = Self.withoutSheets(Self.block(file.code, from: found.end - 1))
                guard screen.contains("TextField("), screen.contains("axis: .vertical") else { continue }
                if screen.contains(".wayOut(askingAbout:") { asks += 1 }
                // Closed and opened again while it is going, so it has a plain Close.
                guard found.words[0] != "SitWithMeView" else { continue }
                #expect(!screen.contains(".wayOut(.close)"), "\(found.words[0]) closes on what was written without asking")
            }
        }
        #expect(asks >= 2)
    }

    /// Screens that come back after a lock with nothing unsaved, each with why. A new one needs Michael's yes.
    /// - `GroceryViews.swift`, the shopping list: in a shop the phone sleeps and wakes all the time, so it is there for two
    ///   hours (30 Dec 2026). It keeps when it was in front, and nothing else.
    private static let comesBackAnyway = ["GroceryViews.swift": "{ place in place.shoppingAt = model.shoppingSince ?? Date() }"]

    /// After a lock only unsaved work comes back.
    @Test func aScreenKeepsAPlaceOnlyForSomethingUnsaved() {
        var count = 0
        for file in Self.views where file.name != "ReopenKeptPlace.swift" {
            for found in Self.matches(#"\.keepsPlaceOnLock(?:\([^)]*\))? \{"#, in: file.code) {
                count += 1
                let write = Self.block(file.code, from: found.end - 1)
                if let allowed = Self.comesBackAnyway[file.name] {
                    #expect(write == allowed, "\(file.name) keeps more than when it was in front")
                    continue
                }
                // Capture's own function gives nothing back once every draft is dealt with.
                #expect(write.contains("if ") || write.contains("KeptCapture.keeping("), "\(file.name) keeps a place with nothing unsaved")
            }
        }
        #expect(count > 5)
    }

    /// A page with no Save writes what was typed as Inglenook leaves the front and as it locks, and not only as the page goes:
    /// by then the vault has closed.
    @Test func whatIsTypedOnAPageWithNoSaveIsWrittenBeforeALock() throws {
        for name in ["ProfilesView.swift", "VisitorViews.swift", "PeopleView.swift", "WishViews.swift", "CollectionItemViews.swift",
                     "ShopViews.swift", "DayOutViews.swift", "WeekNamesView.swift", "FoodLabelViews.swift"] {
            let file = try #require(Self.views.first { $0.name == name })
            #expect(file.code.contains(".savesAsItGoes"), "\(name)")
            for old in [".onDisappear(perform: save", ".onDisappear { save", ".onDisappear { commit"] {
                #expect(!file.code.contains(old), "\(name) saves only as it goes")
            }
        }
        let keeps = try #require(Self.views.first { $0.name == "KeepsTyped.swift" })
        #expect(keeps.code.contains("if before == .active"))
        let model = try String(contentsOf: Self.appModel, encoding: .utf8)
        let lock = try #require(model.range(of: "    func lock() {"))
        let rest = model[lock.upperBound...]
        let saved = try #require(rest.range(of: "placeKeeper.saveAll()")), closed = try #require(rest.range(of: "vault = .fresh"))
        #expect(saved.lowerBound < closed.lowerBound)
    }

    private static let appModel = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Shared/Model/AppModel.swift")

    /// A PIN, a password, a key or a recovery code is never on a form that is kept.
    @Test func nothingSecretIsKeptAcrossALock() {
        var secret = 0
        for file in Self.views {
            for found in Self.matches(#"struct (\w+)[^{]*: [^{]*\bView\b[^{]*\{"#, in: file.code) {
                let screen = Self.block(file.code, from: found.end - 1)
                guard ["SecureField(", "MoneySecretField(", "RecoveryCode", "CopySecretButton("].contains(where: { screen.contains($0) }) else { continue }
                secret += 1
                #expect(!screen.contains("wayOut(keeping:") && !screen.contains("keepsPlaceOnLock"), "\(found.words[0]) keeps something secret")
            }
        }
        #expect(secret > 3)
    }

    // MARK: Reading the source

    private struct Found {
        let start: Int, end: Int
        let words: [String]
    }

    /// The code is only ASCII once it is bare, so a place in it is the same in every view of the text.
    private static func matches(_ pattern: String, in code: String) -> [Found] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        let text = code as NSString
        return expression.matches(in: code, range: NSRange(location: 0, length: text.length)).map { match in
            let words = (1..<max(match.numberOfRanges, 1)).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : text.substring(with: range)
            }
            return Found(start: match.range.location, end: match.range.location + match.range.length, words: words)
        }
    }

    private static func names(in code: String) -> [String] {
        matches(#"\b([A-Z]\w+)"#, in: code).map { $0.words[0] }
    }

    /// The function or property of this name in the file, whole.
    private static func helper(_ name: String, in code: String) -> String? {
        matches("(?:func|var) \(name)\\b[^{]*\\{", in: code).first.map { block(code, from: $0.end - 1) }
    }

    /// From an opening bracket to the one that closes it.
    private static func block(_ code: String, from start: Int) -> String {
        let bytes = Array(code.utf8.dropFirst(start))
        guard let end = close(bytes, from: 0) else { return "" }
        return String(decoding: bytes[0...end], as: UTF8.self)
    }

    private static func close(_ bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count else { return nil }
        let open = bytes[start], shut: UInt8 = open == UInt8(ascii: "(") ? UInt8(ascii: ")") : UInt8(ascii: "}")
        var depth = 0
        for index in start..<bytes.count {
            if bytes[index] == open { depth += 1 }
            if bytes[index] == shut {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }

    /// What a sheet shows: its closure, the one called `content` where there are two, or the call itself.
    private static func sheet(_ code: String, at start: Int) -> String {
        let bytes = Array(code.utf8.dropFirst(start))
        guard let bracket = bytes.firstIndex(of: UInt8(ascii: "(")), let end = close(bytes, from: bracket) else { return "" }
        guard end + 2 < bytes.count, bytes[end + 1] == UInt8(ascii: " "), bytes[end + 2] == UInt8(ascii: "{"),
              let last = close(bytes, from: end + 2) else { return String(decoding: bytes[0...end], as: UTF8.self) }
        let after = String(decoding: bytes[(last + 1)...].prefix(40), as: UTF8.self)
        let content = " content: {"
        if after.hasPrefix(content), let whole = close(bytes, from: last + content.utf8.count) {
            return String(decoding: bytes[last...whole], as: UTF8.self)
        }
        return String(decoding: bytes[(end + 2)...last], as: UTF8.self)
    }

    /// A screen's code without the sheets it opens, whose way out is not its own.
    private static func withoutSheets(_ code: String) -> String {
        var left = code
        while let found = matches(#"\.(?:sheet|fullScreenCover)\((?:item|isPresented):"#, in: left).first {
            let shown = sheet(left, at: found.start)
            let from = left.utf8.index(left.startIndex, offsetBy: found.start)
            // The closure starts a little way after the call: all of it goes.
            guard let range = left.range(of: shown, range: from..<left.endIndex) else { return left }
            left.removeSubrange(from..<range.upperBound)
        }
        return left
    }

    /// The source with comments and the words in strings as spaces.
    private static func bare(_ source: String) -> String {
        let bytes = Array(source.utf8)
        var out = bytes
        let quote = UInt8(ascii: "\""), slash = UInt8(ascii: "/"), back = UInt8(ascii: "\\"), line = UInt8(ascii: "\n"), space = UInt8(ascii: " ")

        /// Where the string that starts here ends, with any string inside what it fills in.
        func endOfString(_ start: Int) -> Int {
            var index = start + 1
            if start + 2 < bytes.count, bytes[start + 1] == quote, bytes[start + 2] == quote {
                index = start + 3
                while index + 2 < bytes.count, !(bytes[index] == quote && bytes[index + 1] == quote && bytes[index + 2] == quote) { index += 1 }
                return min(index + 3, bytes.count)
            }
            while index < bytes.count, bytes[index] != quote {
                if bytes[index] == back, index + 1 < bytes.count {
                    guard bytes[index + 1] == UInt8(ascii: "(") else {
                        index += 2
                        continue
                    }
                    var depth = 1
                    index += 2
                    while index < bytes.count, depth > 0 {
                        if bytes[index] == quote {
                            index = endOfString(index)
                            continue
                        }
                        if bytes[index] == UInt8(ascii: "(") { depth += 1 }
                        if bytes[index] == UInt8(ascii: ")") { depth -= 1 }
                        index += 1
                    }
                } else {
                    index += 1
                }
            }
            return min(index + 1, bytes.count)
        }

        var index = 0
        while index < bytes.count {
            if bytes[index] == slash, index + 1 < bytes.count, bytes[index + 1] == slash {
                while index < bytes.count, bytes[index] != line {
                    out[index] = space
                    index += 1
                }
            } else if bytes[index] == quote {
                let end = endOfString(index)
                for place in index..<end where bytes[place] != line { out[place] = space }
                index = end
            } else {
                if bytes[index] > 127 { out[index] = space }
                index += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
