import Foundation
import Testing
@testable import InglenookCore

/// Stickers on chore stars: the pack, the path to the reward a child is saving for, and what is kept.
/// Invented family: Sam, Ella and Percy (rule 7).
@Suite("Stickers")
struct StickersTests {
    static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    static let start = Date(timeIntervalSince1970: 1_798_800_000)

    static func pack() throws -> StickerPack {
        try StickerPack(json: Data(contentsOf: RepositoryRulesTests.repo.appendingPathComponent("Assets/Stickers/stickers.json")))
    }

    static func later(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    static func day(_ date: Date) -> String { StarBook.stamp(date, calendar: london) }

    /// Percy collects stars, chooses stickers and is saving for a cinema trip that takes this many stars.
    static func vault(target: Int = 4) -> Vault {
        var vault = Vault.fresh
        vault.stars = StarBook(on: true, people: ["Percy", "Ella"])
        let trip = StarReward(name: "Cinema trip", stars: target)
        vault.stars.setReward(trip)
        vault.stars.save("Percy", for: trip)
        vault.stickers.setAsks(true, for: "Percy")
        return vault
    }

    /// A chore done and its sticker chosen, as the app does it.
    static func earn(_ chore: String, _ sticker: String, in vault: inout Vault, at date: Date) {
        var book = vault.stars
        book.award(for: chore, person: "Percy", on: date, calendar: london)
        vault.setStars(book, at: date)
        vault.stickers.place(sticker, person: "Percy", choreID: chore, day: day(date), at: date)
    }

    // MARK: The pack

    @Test func thePacksNumbersFollowItsGroupsInOrder() throws {
        let pack = try Self.pack()
        func spot(_ sticker: String) -> [Int]? { pack.place(of: sticker).map { [$0.column, $0.row] } }
        #expect(pack.groups.map(\.name) == ["Animals", "Sea", "Garden", "Space", "Food", "Things"])
        #expect(pack.count == 170)
        #expect(spot("unicorn") == [0, 0])
        #expect(spot("mouse-face") == [0, 1])
        // 51 animals come first.
        #expect(spot("octopus") == [51 % 16, 51 / 16])
        #expect(spot("sunglasses") == [169 % 16, 169 / 16])
        #expect(pack.groups.flatMap(\.stickers).allSatisfy { (pack.place(of: $0)?.row ?? 99) < 11 })
    }

    @Test func theLicenceNoticeIsWithThePack() throws {
        let text = try String(contentsOf: RepositoryRulesTests.repo.appendingPathComponent("Assets/Stickers/stickers-LICENSE.txt"), encoding: .utf8)
        #expect(text.contains("Copyright (c) Microsoft Corporation"))
        #expect(text.contains("Permission is hereby granted"))
    }

    @Test func aFileThatIsntAPackIsRefused() {
        #expect(throws: StickerPack.Problem.unreadable) { try StickerPack(json: Data("{}".utf8)) }
        #expect(throws: StickerPack.Problem.unreadable) { try StickerPack(json: Data("{\"across\": 0, \"groups\": {\"A\": [\"b\"]}}".utf8)) }
    }

    @Test func aNameIsSaidAsAWord() {
        #expect(StickerPack.spoken("cat-face") == "cat")
        #expect(StickerPack.spoken("sun-with-face") == "sun")
        #expect(StickerPack.spoken("full-moon-face") == "full moon")
        #expect(StickerPack.spoken("umbrella-with-rain-drops") == "umbrella with rain drops")
        #expect(StickerPack.spoken("t-rex") == "T. rex")
    }

    @Test func anUnknownStickerLeavesItsSpotBlank() throws {
        let pack = try Self.pack()
        var vault = Self.vault()
        Self.earn("bed", "purple-people-eater", in: &vault, at: Self.start)
        #expect(pack.place(of: "purple-people-eater") == nil)
        #expect(vault.stickers.spoken("purple-people-eater", pack: pack) == nil)
        // It still counts as a step, and is never offered as a favourite.
        #expect(vault.stickers.path(for: "Percy", stars: vault.stars)?.steps.count == 1)
        #expect(vault.stickers.favourites(of: "Percy", pack: pack).isEmpty)
    }

    // MARK: Off until switched on

    @Test func noChildIsAskedOnAFreshInstall() {
        #expect(Vault.fresh.stickers == .off)
        var vault = Vault.fresh
        vault.stars = StarBook(on: true, people: ["Percy"])
        #expect(!vault.stickers.asks("Percy", stars: vault.stars))
        vault.stickers.setAsks(true, for: "Percy")
        #expect(vault.stickers.asks("Percy", stars: vault.stars))
        #expect(!vault.stickers.asks("Ella", stars: vault.stars))
        #expect(!vault.stickers.asks(nil, stars: vault.stars))
        // Nor is one whose stars are switched off.
        vault.stars.on = false
        #expect(!vault.stickers.asks("Percy", stars: vault.stars))
    }

    // MARK: One chore, one sticker

    @Test func aChoreHasOneStickerADayAndItCanBeChanged() {
        var vault = Self.vault()
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        Self.earn("bed", "fox", in: &vault, at: Self.later(5))
        #expect(vault.stickers.placements.map(\.sticker) == ["fox"])
        #expect(vault.stars.total(for: "Percy") == 1)
        // Tomorrow it earns another.
        Self.earn("bed", "owl", in: &vault, at: Self.later(24 * 60))
        #expect(vault.stickers.placements.map(\.sticker) == ["fox", "owl"])
    }

    @Test func notNowStillGivesTheStarAndTheStickerCanComeLater() {
        var vault = Self.vault()
        var book = vault.stars
        book.award(for: "bed", person: "Percy", on: Self.start, calendar: Self.london)
        vault.setStars(book, at: Self.start)
        #expect(vault.stars.total(for: "Percy") == 1)
        #expect(vault.stickers.waiting(for: "Percy", stars: vault.stars, now: Self.later(60), calendar: Self.london).map(\.choreID) == ["bed"])
        vault.stickers.place("unicorn", person: "Percy", choreID: "bed", day: Self.day(Self.start), at: Self.later(60))
        #expect(vault.stickers.waiting(for: "Percy", stars: vault.stars, now: Self.later(60), calendar: Self.london).isEmpty)
        // Eight days on, one with no sticker isn't brought up again.
        book.award(for: "bins", person: "Percy", on: Self.start, calendar: Self.london)
        vault.setStars(book, at: Self.start)
        #expect(vault.stickers.waiting(for: "Percy", stars: vault.stars, now: Self.later(8 * 24 * 60), calendar: Self.london).isEmpty)
    }

    @Test func takingTheStarBackTakesItsSticker() {
        var vault = Self.vault()
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        Self.earn("bins", "fox", in: &vault, at: Self.later(1))
        var book = vault.stars
        book.undoAward(choreID: "bed", day: Self.day(Self.start))
        vault.setStars(book, at: Self.later(2))
        #expect(vault.stickers.placements.map(\.sticker) == ["fox"])
        book.reset()
        vault.setStars(book, at: Self.later(3))
        #expect(vault.stickers.placements.isEmpty)
    }

    // MARK: Favourites

    @Test func favouritesAreTheMostPickedThenTheLatest() throws {
        let pack = try Self.pack()
        var vault = Self.vault()
        for (index, sticker) in ["fox", "unicorn", "fox", "owl", "rocket"].enumerated() {
            Self.earn("chore \(index)", sticker, in: &vault, at: Self.later(Double(index)))
        }
        #expect(vault.stickers.favourites(of: "Percy", pack: pack) == ["fox", "rocket", "owl", "unicorn"])
        #expect(vault.stickers.favourites(of: "Ella", pack: pack).isEmpty)
        #expect(vault.stickers.picks(of: "Percy")["fox"] == 2)
    }

    @Test func theOldestDropOffButHowOftenStays() {
        var book = StickerBook()
        for index in 0..<(StickerBook.maxPlacements + 3) {
            book.place("fox", person: "Percy", choreID: "chore \(index)", day: "2026-12-29", at: Self.later(Double(index)))
        }
        #expect(book.placements.count == StickerBook.maxPlacements)
        #expect(book.picks(of: "Percy")["fox"] == StickerBook.maxPlacements + 3)
    }

    // MARK: The path

    @Test func thePathIsForTheRewardAlreadyBeingSavedFor() throws {
        var vault = Self.vault(target: 4)
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        var path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.reward == "Cinema trip")
        #expect(path.needed == 4 && path.left == 3 && !path.isEarned)
        #expect(path.line == "1 of 4 stickers for Cinema trip")
        // The reward's own stars are held to 3 to 10, and a grown-up may choose another number.
        vault = Self.vault(target: 40)
        #expect(vault.stickers.needed(for: "Percy", stars: vault.stars) == 10)
        vault.stickers.setNeeded(2, for: "Percy", at: Self.start)
        #expect(vault.stickers.needed(for: "Percy", stars: vault.stars) == 3)
        vault.stickers.setNeeded(12, for: "Percy", at: Self.start)
        #expect(vault.stickers.needed(for: "Percy", stars: vault.stars) == 10)
        vault.stickers.setNeeded(5, for: "Percy", at: Self.start)
        path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.needed == 5 && path.steps.isEmpty)
        // Ella isn't saving for anything, so she has no path.
        #expect(vault.stickers.path(for: "Ella", stars: vault.stars) == nil)
    }

    @Test func startAgainOnlyOnceEarnedAndTheExtraCarryOver() throws {
        var vault = Self.vault(target: 4)
        for index in 0..<3 { Self.earn("chore \(index)", "fox", in: &vault, at: Self.later(Double(index))) }
        let early = vault.startStickersAgain(for: "Percy", at: Self.later(10), calendar: Self.london)
        #expect(early == nil)
        for index in 3..<6 { Self.earn("chore \(index)", "owl", in: &vault, at: Self.later(Double(index))) }
        var path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.isEarned && path.steps.count == 4 && path.extra == 2)
        #expect(path.line == "Cinema trip is ready")

        let again = vault.startStickersAgain(for: "Percy", at: Self.later(20), calendar: Self.london)
        let trade = try #require(again)
        path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.steps.map(\.sticker) == ["owl", "owl"] && path.extra == 0 && !path.isEarned)
        // The reward is noted where every other one is, and its stars go with it, so it isn't paid for twice.
        #expect(vault.stars.trades.map(\.name) == ["Cinema trip"])
        #expect(trade.stars == 4 && vault.stars.total(for: "Percy") == 2)
        // How often each was picked is untouched.
        #expect(vault.stickers.picks(of: "Percy") == ["fox": 3, "owl": 3])

        // Undo puts the path and the stars back.
        var book = vault.stars
        book.undoTrade(trade.id)
        vault.setStars(book, at: Self.later(21))
        path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.isEarned && path.extra == 2)
        #expect(vault.stars.total(for: "Percy") == 6)
    }

    @Test func tradingStarsForTheRewardStartsThePathToo() throws {
        var vault = Self.vault(target: 4)
        vault.stickers.setNeeded(6, for: "Percy", at: Self.start)
        for index in 0..<4 { Self.earn("chore \(index)", "fox", in: &vault, at: Self.later(Double(index))) }
        var book = vault.stars
        let reward = try #require(book.rewards.first)
        book.trade(reward.id, for: "Percy", on: Self.later(9), calendar: Self.london)
        vault.setStars(book, at: Self.later(9))
        #expect(vault.stickers.path(for: "Percy", stars: vault.stars)?.steps.isEmpty == true)
    }

    @Test func aFirstRewardStartsAnEmptyPathAndAnotherKeepsIt() throws {
        var vault = Self.vault(target: 4)
        var book = vault.stars
        book.save("Percy", for: nil)
        vault.setStars(book, at: Self.start)
        for index in 0..<6 { Self.earn("chore \(index)", "fox", in: &vault, at: Self.later(Double(index + 1))) }
        #expect(vault.stickers.path(for: "Percy", stars: vault.stars) == nil)
        book = vault.stars
        book.save("Percy", for: book.rewards.first)
        vault.setStars(book, at: Self.later(10))
        #expect(vault.stickers.path(for: "Percy", stars: vault.stars)?.steps.isEmpty == true)
        Self.earn("bed", "owl", in: &vault, at: Self.later(11))
        // Saving for something else keeps the stickers on the path.
        let swim = StarReward(name: "Swimming", stars: 5)
        book = vault.stars
        book.setReward(swim)
        book.save("Percy", for: swim)
        vault.setStars(book, at: Self.later(12))
        let path = try #require(vault.stickers.path(for: "Percy", stars: vault.stars))
        #expect(path.reward == "Swimming" && path.steps.map(\.sticker) == ["owl"])
    }

    @Test func theThemeIsKeptAgainstTheChild() {
        var vault = Self.vault()
        #expect(vault.stickers.child("Percy").theme == .space)
        vault.stickers.setTheme(.sea, for: "Percy", at: Self.start)
        #expect(vault.stickers.child("Percy").theme == .sea)
        #expect(vault.stickers.child("Ella").theme == .space)
    }

    // MARK: The frame

    @Test func theFrameShowsTodayAndNeverSaysAChoreWasMissed() {
        var vault = Self.vault()
        vault.stickers.setTheme(.meadow, for: "Percy", at: Self.start)
        func chore(_ id: String, _ title: String, day offset: Double, person: String = "Percy", repeats: ReminderRepeat = .daily) -> FamilyReminder {
            FamilyReminder(id: id, title: title, due: Self.later(offset * 24 * 60), listID: "list", person: person, repeats: repeats)
        }
        Self.earn("teeth", "unicorn", in: &vault, at: Self.start)
        let frame = ChildFrame.build("Percy", reminders: [
            // Ticked, so it has moved to tomorrow.
            chore("teeth", "Brush teeth", day: 1), chore("bed", "Make the bed", day: 0), chore("cat", "Feed the cat", day: -1),
            chore("room", "Tidy the room", day: 2), chore("ella", "Lay the table", day: 0, person: "Ella"),
            chore("letter", "Post a letter", day: 0, repeats: .never),
        ], stars: vault.stars, stickers: vault.stickers, now: Self.start, calendar: Self.london)
        #expect(frame.name == "Percy" && frame.theme == .meadow)
        #expect(frame.chores.map(\.title) == ["Brush teeth", "Make the bed"])
        #expect(frame.chores.map(\.isDone) == [true, false])
        #expect(frame.chores.map(\.sticker) == ["unicorn", nil])
        #expect(frame.path?.steps.count == 1)
        let many = (0..<9).map { chore("c\($0)", "Chore \($0)", day: 0) }
        #expect(ChildFrame.build("Percy", reminders: many, stars: vault.stars, stickers: vault.stickers, now: Self.start, calendar: Self.london)
            .chores.count == 4)
    }

    // MARK: What is kept

    @Test func aStickerHoldsNoTitle() throws {
        var vault = Self.vault()
        Self.earn("x-reminder-id", "unicorn", in: &vault, at: Self.start)
        let text = String(decoding: try JSONEncoder().encode(vault.stickers), as: UTF8.self)
        #expect(!text.contains("title") && !text.contains("Cinema"))
    }

    @Test func anOlderVaultOpensWithNoStickers() throws {
        var vault = Self.vault()
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        let key = VaultCrypto.newKey()
        #expect(try VaultCrypto.open(VaultCrypto.seal(vault, key: key), key: key).stickers == vault.stickers)
        #expect(vault.forAnotherDevice().stickers == vault.stickers)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        object.removeValue(forKey: "stickers")
        let older = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.stickers == .off)
        #expect(older.stars == vault.stars)
    }

    @Test func oneStickerThisVersionCantReadIsDroppedAlone() throws {
        var vault = Self.vault()
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        vault.stickers.setTheme(.sea, for: "Percy", at: Self.start)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault.stickers)) as? [String: Any])
        object["placements"] = (object["placements"] as? [Any] ?? []) + [["person": "Percy"]]
        object["drawn"] = [["id": UUID().uuidString, "words": "a cat", "at": 0, "drawing": ["shapes": []]]]
        var children = try #require(object["children"] as? [String: Any])
        children["Ella"] = ["theme": "castle"]
        object["children"] = children
        let back = try JSONDecoder().decode(StickerBook.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(back.placements == vault.stickers.placements)
        #expect(back.drawn.isEmpty)
        #expect(back.child("Percy").theme == .sea && back.child("Ella").theme == .space)
    }

    @Test func clearingOneChildLeavesTheOther() {
        var vault = Self.vault()
        Self.earn("bed", "unicorn", in: &vault, at: Self.start)
        vault.stickers.place("fox", person: "Ella", choreID: "bins", day: Self.day(Self.start), at: Self.start)
        vault.stickers.clear("Percy")
        #expect(vault.stickers.placements(of: "Percy").isEmpty && vault.stickers.picks(of: "Percy").isEmpty)
        #expect(vault.stickers.placements(of: "Ella").count == 1)
        #expect(vault.stickers.asks("Percy", stars: vault.stars))
    }

    // MARK: No brain

    /// Whatever is switched on, nothing a brain is told names a sticker, a theme, a path or a chore's star.
    @Test func nothingAboutStickersReachesABrain() throws {
        var vault = Self.vault()
        for connector in ConnectorID.allCases { vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: connector) }
        Self.earn("bed-canary", "unicorn", in: &vault, at: Self.start)
        for kind in BrainKind.allCases {
            let system = PromptBuilder.system(policy: vault.policy, people: ["Percy"], now: Self.start, timeZone: Self.london.timeZone)
            for word in ["sticker", "unicorn", "bed-canary", "Cinema trip"] { #expect(!system.lowercased().contains(word.lowercased()), "\(kind)") }
        }
        #expect(!ToolDescriptor.all.contains { $0.id.lowercased().contains("sticker") || $0.summary.lowercased().contains("sticker") })
        // Only the files that keep, share, draw or show them say the word at all, so no brain's code can.
        let brain = try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Brain", "Sources/InglenookCore/Skills",
                                                             "Sources/InglenookCore/Tools", "Sources/InglenookCore/Connector", "Shared/Brain",
                                                             "Widget", "Shared/Briefing", "Shared/Intents"])
        for file in brain { #expect(!file.source.lowercased().contains("sticker"), "\(file.path) mentions stickers") }
    }
}
