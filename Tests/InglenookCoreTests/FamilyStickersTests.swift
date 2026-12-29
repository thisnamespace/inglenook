import Foundation
import Testing
@testable import InglenookCore

/// Children's stickers between two adults' phones, with a fake iCloud. Invented family: Sam and Alex,
/// with Ella and Noah (rule 7).
@Suite("Family stickers")
struct FamilyStickersTests {
    static let now = FamilyJoiningTests.now
    static let bed = "BED-EXTERNAL", bins = "BINS-EXTERNAL"

    struct Phone {
        var vault: Vault
        let client: FakeICloud.Client
        /// This phone's id for each chore, by its external identifier.
        let chores: [String: String]

        /// What `AppModel.syncFamily` does with the stickers: share, sync, take in.
        mutating func sync(marks: FamilyOnlyMe = .none, at date: Date = FamilyStickersTests.now) async {
            let people = FamilyStickerPeople(vault.profiles), snapshot = vault.stickers
            var family = vault.family!
            family.shareStickers(snapshot, stars: vault.stars, people: people, marks: marks, now: date)
            await family.sync(over: client, marks: marks, now: date)
            family.receiveStickers(into: &vault.stickers, stars: &vault.stars, sharedFrom: snapshot, people: people, chores: chores)
            vault.family = family
        }

        /// The chore ticked and its sticker chosen on this phone.
        mutating func tick(_ external: String, _ sticker: String?, at date: Date) {
            let id = chores[external]!, day = StarBook.stamp(date, calendar: StickersTests.london)
            var book = vault.stars
            book.award(for: id, person: "Ella", on: date, calendar: StickersTests.london)
            vault.setStars(book, at: date)
            if let sticker { vault.stickers.place(sticker, person: "Ella", choreID: id, externalID: external, day: day, at: date) }
        }

        var stickers: [String] { vault.stickers.placements.map(\.sticker) }
        var path: StickerPath? { vault.stickers.path(for: "Ella", stars: vault.stars) }
    }

    static func later(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    static func phones(sharing: Bool = true) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client, _ prefix: String) throws -> Phone {
            var vault = Vault.fresh
            vault.family = FamilyState(replica: replica)
            for member in replica.members { try FamilyMatch.add(member, to: &vault.profiles, now: now) }
            vault.stars = StarBook(on: true, people: ["Ella"])
            vault.stickers.setAsks(true, for: "Ella")
            vault.family?.setSharingStickers(sharing)
            return Phone(vault: vault, client: client, chores: [bed: prefix + "-bed", bins: prefix + "-bins"])
        }
        return (try phone(joined.sam.replica, joined.sam.client, "sam"), try phone(joined.alex.replica, joined.alex.client, "alex"), joined.cloud)
    }

    /// Enough rounds for both to be the same.
    static func settle(_ sam: inout Phone, _ alex: inout Phone, at date: Date = now) async {
        for _ in 0..<3 {
            await sam.sync(at: date)
            await alex.sync(at: date)
        }
    }

    // MARK: One star and one sticker

    @Test func aChoreTickedOnTwoPhonesIsOneStarAndOneSticker() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        alex.tick(Self.bed, "unicorn", at: Self.later(2))
        await Self.settle(&sam, &alex)
        for phone in [sam, alex] {
            #expect(phone.stickers == ["unicorn"])
            #expect(phone.vault.stars.total(for: "Ella") == 1)
        }
        // Another phone's star for the same chore and day, by the same rule, earns nothing more.
        let extra = sam.vault.stars.receive(person: "Ella", choreID: "sam-bed", day: StarBook.stamp(Self.later(2), calendar: StickersTests.london), stars: 1)
        #expect(extra == nil)
    }

    /// Whoever syncs first, and whichever phone's id is higher.
    @Test(arguments: [true, false])
    func theLaterStickerWins(samIsLater: Bool) async throws {
        for samFirst in [true, false] {
            var (sam, alex, _) = try await Self.phones()
            sam.tick(Self.bed, "unicorn", at: Self.later(samIsLater ? 9 : 1))
            alex.tick(Self.bed, "fox", at: Self.later(samIsLater ? 1 : 9))
            if !samFirst { await alex.sync() }
            await Self.settle(&sam, &alex)
            let winner = samIsLater ? "unicorn" : "fox"
            #expect(sam.stickers == [winner] && alex.stickers == [winner], "Sam first: \(samFirst)")
            #expect(sam.vault.stickers.placements.map(\.first) == alex.vault.stickers.placements.map(\.first))
        }
    }

    @Test func aStickerChosenOnOnePhoneShowsOnTheOtherAndCanBeChangedThere() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.stickers == ["unicorn"])
        // Known by Alex's own id for the chore, so it doesn't ask for a sticker again when it is ticked there.
        #expect(alex.vault.stickers.placements.first?.choreID == "alex-bed")
        alex.tick(Self.bed, nil, at: Self.later(2))
        #expect(alex.vault.stickers.waiting(for: "Ella", stars: alex.vault.stars, now: Self.later(2), calendar: StickersTests.london).isEmpty)
        alex.tick(Self.bed, "owl", at: Self.later(3))
        await Self.settle(&sam, &alex)
        #expect(sam.stickers == ["owl"] && alex.stickers == ["owl"])
    }

    @Test func takenBackOnOnePhoneItGoesFromTheOther() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        sam.tick(Self.bins, "fox", at: Self.later(2))
        await Self.settle(&sam, &alex)
        var book = sam.vault.stars
        book.undoAward(choreID: "sam-bed", day: StarBook.stamp(Self.later(1), calendar: StickersTests.london))
        sam.vault.setStars(book, at: Self.later(3))
        await Self.settle(&sam, &alex)
        #expect(sam.stickers == ["fox"] && alex.stickers == ["fox"])
        // Ticked again, it comes back on both.
        sam.tick(Self.bed, "owl", at: Self.later(4))
        await Self.settle(&sam, &alex)
        #expect(alex.stickers == ["fox", "owl"] && sam.stickers == ["fox", "owl"])
    }

    // MARK: Theme, reward and path

    @Test func theThemeTheRewardAndThePathAreTheSameOnBoth() async throws {
        var (sam, alex, _) = try await Self.phones()
        let trip = StarReward(name: "Swimming", stars: 3)
        var book = sam.vault.stars
        book.setReward(trip)
        book.save("Ella", for: trip)
        sam.vault.setStars(book, at: Self.now)
        sam.vault.stickers.setTheme(.sea, for: "Ella", at: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.vault.stickers.child("Ella").theme == .sea)
        #expect(alex.path?.reward == "Swimming" && alex.path?.needed == 3)

        sam.tick(Self.bed, "unicorn", at: Self.later(2))
        alex.tick(Self.bins, "fox", at: Self.later(3))
        sam.tick(Self.bed, "owl", at: Self.later(24 * 60))
        sam.tick(Self.bins, "crab", at: Self.later(24 * 60 + 1))
        await Self.settle(&sam, &alex)
        #expect(alex.path?.steps.map(\.sticker) == ["unicorn", "fox", "owl"])
        #expect(sam.path?.steps.map(\.sticker) == ["unicorn", "fox", "owl"])
        #expect(alex.path?.isEarned == true && alex.path?.extra == 1)

        // Started again on both phones before either heard from the other: once is enough.
        let first = sam.vault.startStickersAgain(for: "Ella", at: Self.later(24 * 60 + 5), calendar: StickersTests.london)
        let second = alex.vault.startStickersAgain(for: "Ella", at: Self.later(24 * 60 + 6), calendar: StickersTests.london)
        #expect(first != nil && second != nil)
        // And a theme changed on one meanwhile doesn't undo it.
        sam.vault.stickers.setTheme(.meadow, for: "Ella", at: Self.later(24 * 60 + 7))
        await Self.settle(&sam, &alex)
        for phone in [sam, alex] {
            #expect(phone.path?.steps.map(\.sticker) == ["crab"])
            #expect(phone.vault.stickers.child("Ella").theme == .meadow)
        }
    }

    @Test func aDrawnStickerReachesTheOtherPhone() async throws {
        var (sam, alex, _) = try await Self.phones()
        let drawn = DrawnSticker(words: "a purple dragon", drawing: try StickerDrawing(json: Data(StickerDrawingTests.dragon.utf8)), at: Self.now)
        sam.vault.stickers.keep(drawn)
        sam.tick(Self.bed, drawn.name, at: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.vault.stickers.drawing(drawn.name) == drawn)
        alex.vault.stickers.deleteDrawing(drawn.id)
        await Self.settle(&sam, &alex)
        #expect(sam.vault.stickers.drawn.isEmpty && alex.vault.stickers.drawn.isEmpty)
    }

    // MARK: Off, and what never goes

    @Test func whileSharingIsOffNothingGoes() async throws {
        #expect(!FamilySharingChoices().stickers)
        var (sam, alex, cloud) = try await Self.phones(sharing: false)
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        sam.vault.stickers.setTheme(.sea, for: "Ella", at: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.vault.stickers.placements.isEmpty && alex.vault.stickers.child("Ella").theme == .space)
        #expect(try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).keys.allSatisfy { !$0.hasPrefix("sticker") })
        // Nor can one be put through the gate by hand.
        var replica = try #require(sam.vault.family?.replica)
        let ella = try #require(replica.children.first { $0.name == "Ella" })
        let shared = SharedSticker(childID: ella.id, choreExternalID: Self.bed, day: "2027-01-15", sticker: "fox", first: Self.now, at: Self.now)
        #expect(throws: FamilyReplicaError.refused("Sharing is off for stickers. Switch it on in Family first.")) {
            try replica.share(.stickers(.placed(shared)))
        }
        // Switched on by Sam alone, it still doesn't change Alex's phone until Alex switches it on.
        sam.vault.family?.setSharingStickers(true)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.stickers.placements.isEmpty)
        alex.vault.family?.setSharingStickers(true)
        await Self.settle(&sam, &alex)
        #expect(alex.stickers == ["unicorn"])
    }

    @Test func whatGoesHasNoTitleNameOrTotal() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        sam.vault.stickers.setTheme(.sea, for: "Ella", at: Self.later(1))
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        await Self.settle(&sam, &alex)
        let records = try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).filter { $0.key.hasPrefix("sticker") }
        #expect(records.count == 2)
        for (name, record) in records {
            #expect(!name.contains(Self.bed))
            let json = String(decoding: try record.encoded(), as: UTF8.self)
            for word in ["Ella", "sam-bed", "title", "total", "awards"] { #expect(!json.contains(word), "\(word)") }
        }
    }

    @Test func aChoreMarkedOnlyMeStaysAndIsTakenBack() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.tick(Self.bed, "unicorn", at: Self.later(1))
        await Self.settle(&sam, &alex)
        let marks = FamilyOnlyMe(.none, privateReminders: [Self.bed, Self.bins])
        sam.tick(Self.bins, "fox", at: Self.later(2))
        for _ in 0..<2 {
            await sam.sync(marks: marks)
            await alex.sync()
        }
        #expect(alex.stickers.isEmpty)
        #expect(sam.stickers == ["unicorn", "fox"])
    }

    @Test func onlyAChildsStickersAreShared() async throws {
        let (sam, _, _) = try await Self.phones()
        var replica = try #require(sam.vault.family?.replica)
        let adult = try #require(replica.adults.first)
        let shared = SharedSticker(childID: adult.id, choreExternalID: Self.bed, day: "2027-01-15", sticker: "fox", first: Self.now, at: Self.now)
        #expect(throws: FamilyReplicaError.refused("Stickers are shared for children only.")) {
            try replica.share(.stickers(.placed(shared)), choices: FamilySharingChoices(stickers: true))
        }
        #expect(FamilyRules.mayShare(.childStickers, by: .assistant) != .allowed)
    }

    @Test func aFamilySavedBeforeStickersStillOpens() throws {
        let state = FamilyState(sharing: FamilySharingChoices(meals: true))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        object["sharing"] = ["meals": true, "collections": []]
        let back = try JSONDecoder().decode(FamilyState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(back.sharing.meals && !back.sharing.stickers && back.stickersKnown == nil)
    }
}
