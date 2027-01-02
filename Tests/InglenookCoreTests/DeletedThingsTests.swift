import Foundation
@testable import InglenookCore
import Testing

/// What is deleted in Inglenook can be put back for 30 days (2 Jan 2027). Names and dates are invented.
@Suite("Recently deleted") struct DeletedThingsTests {
    static let now = FamilyFirstsSharingTests.now
    static let calendar = StickersTests.london

    /// A vault with one of each, and the deletions that take them out.
    static func full() throws -> (Vault, [Deletion]) {
        var vault = Vault.fresh
        let sam = FamilyProfile(name: "Sam", stage: .adult), ella = FamilyProfile(name: "Ella", stage: .child)
        vault.profiles.people = [sam, ella]
        vault.profiles.owner = sam.id
        vault.personTags = ["swimming": "Ella", "work": "Sam"]
        vault.wishes.add("Roller skates", for: ella.id, at: now)

        let soup = try vault.meals.save(Recipe(title: "Leek soup", ingredients: [Ingredient(name: "Leeks", amount: 3)]))
        vault.meals.plan.set([Dish(recipeID: soup.id, title: soup.title, eaters: [sam.id, ella.id])], on: "2027-01-18", at: .dinner)

        let added = vault.gifts.addPerson(named: "Gran")
        let gran = try #require(added)
        let scarf = GiftIdea(personID: gran.id, what: "Green scarf"), seeds = GiftIdea(personID: gran.id, what: "Seeds")
        vault.gifts.ideas = [scarf, seeds]

        let owl = CollectionItem(name: "Owl", state: .have), fox = CollectionItem(name: "Fox", state: .want)
        let animals = ItemCollection(name: "Wooden animals", owner: "Ella", items: [owl, fox])
        let stamps = ItemCollection(name: "Stamps", owner: "Sam")
        vault.collections.collections = [animals, stamps]

        vault.startBooks()
        vault.books.log(Book(title: "The Long Harbour"), on: nil)
        let steps = try vault.firsts.add("Took her first steps", on: "2027-01-10", for: ella.id, now: now, calendar: calendar)
        let naps = try vault.firsts.ask("Is she having enough naps?", to: .healthVisitor, about: ella.id, now: now)
        let story = try vault.stories.start("Ella's story", of: [ella.id], profiles: vault.profiles, now: now)
        let moment = try vault.stories.add(StoryMoment.Draft(when: "2027-01-02", words: "Found a shell"), to: story.id, source: "outing|1", now: now, calendar: calendar)
        let alex = try vault.visitors.add(named: "Alex", now: now)
        let aim = try vault.aims.add(title: "Walk together", people: [sam.id, ella.id], times: 4, ends: "2027-01-31", now: now, calendar: calendar)
        return (vault, [.recipe(soup.id), .giftIdea(scarf.id), .giftPerson(gran.id), .collectionItem(owl.id, from: animals.id), .collection(stamps.id),
                        .book(vault.books.books[0].id), .first(steps.id), .question(naps.id), .moment(moment.id), .story(story.id), .visitor(alex.id),
                        .aim(aim.id), .person(ella.id)])
    }

    /// Without when each was last changed, which moves on so that another phone takes it back.
    static func plain(_ vault: Vault) -> Vault {
        var vault = vault
        for index in vault.firsts.firsts.indices { vault.firsts.firsts[index].at = now }
        for index in vault.firsts.questions.indices { vault.firsts.questions[index].at = now }
        for index in vault.stories.stories.indices { vault.stories.stories[index].at = now }
        for index in vault.stories.moments.indices { vault.stories.moments[index].at = now }
        for index in vault.aims.aims.indices { vault.aims.aims[index].at = now }
        // Gift ideas are shown in an order of their own.
        vault.gifts.ideas.sort { $0.id.uuidString < $1.id.uuidString }
        return vault
    }

    @Test func eachThingComesBackAsItWas() throws {
        let (before, deletions) = try Self.full()
        for deletion in deletions {
            var vault = before
            let deleted = vault.delete(deletion, now: Self.now)
            let thing = try #require(deleted, "\(deletion)")
            #expect(!thing.title.isEmpty && !thing.kind.isEmpty)
            #expect(vault.deletedThings.items == [thing])
            var emptied = vault
            emptied.deletedThings = .empty
            #expect(emptied != before, "\(deletion) stayed")
            #expect(vault.delete(deletion, now: Self.now) == nil)
            // Through the disk, as it would be days later.
            vault = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
            #expect(vault.deletedThings.items == [thing])
            try vault.putBack(thing.id, now: Self.now)
            #expect(vault.deletedThings == .empty)
            #expect(Self.plain(vault) == Self.plain(before), "\(deletion) came back changed")
            #expect(throws: PutBackProblem.gone) { try vault.putBack(thing.id) }
        }
    }

    @Test func allOfThemComeBackTogether() throws {
        var (vault, deletions) = try Self.full()
        for deletion in deletions { vault.delete(deletion, now: Self.now) }
        #expect(vault.deletedThings.items.count == deletions.count)
        // A gift idea can't come back before its person, nor a moment before its story.
        func id(_ title: String) throws -> UUID { try #require(vault.deletedThings.items.first { $0.title == title }).id }
        let scarf = try id("Green scarf"), shell = try id("Found a shell")
        #expect(throws: PutBackProblem.personGone) { try vault.putBack(scarf) }
        #expect(throws: PutBackProblem.storyGone("Ella's story")) { try vault.putBack(shell) }
        for thing in vault.deletedThings.items.reversed() { try vault.putBack(thing.id, now: Self.now) }
        #expect(vault.deletedThings == .empty && vault.gifts.ideas.count == 2 && vault.stories.moments.count == 1)
    }

    @Test func aRecipeIsNotLinkedToADishChangedSince() throws {
        var (vault, deletions) = try Self.full()
        let deleted = vault.delete(deletions[0], now: Self.now)
        let thing = try #require(deleted)
        var dish = try #require(vault.meals.plan.meals.first?.dishes.first)
        dish.title = "Fish fingers"
        vault.meals.plan.set([dish], on: "2027-01-18", at: .dinner)
        try vault.putBack(thing.id)
        #expect(vault.meals.plan.meals.first?.dishes.first?.recipeID == nil && vault.meals.recipes.count == 1)
    }

    @Test func aPersonPutBackIsNeverMadeYou() throws {
        var (vault, _) = try Self.full()
        let sam = vault.profiles.people[0]
        let deleted = vault.delete(.person(sam.id), now: Self.now)
        let thing = try #require(deleted)
        vault.settleDeletedOwner()
        try vault.putBack(thing.id)
        #expect(vault.profiles.people.first == sam && vault.profiles.owner == nil)
    }

    @Test func whatIsPrivateShowsOnlyToWhoDeletedIt() throws {
        var (vault, deletions) = try Self.full()
        let sam = vault.profiles.owner
        vault.delete(deletions[5], now: Self.now)
        vault.delete(deletions[0], now: Self.now)
        #expect(vault.deletedThings.newestFirst(for: sam).map(\.title) == ["Leek soup", "The Long Harbour"])
        #expect(vault.deletedThings.newestFirst(for: UUID()).map(\.title) == ["Leek soup"])
        vault.deletedThings.clear(for: UUID())
        #expect(vault.deletedThings.items.map(\.title) == ["The Long Harbour"])
    }

    @Test func goesAfterThirtyDaysWithItsPicture() throws {
        var vault = Vault.fresh
        let picture = ItemPicture(from: .yourPhoto, added: Self.now)
        var owl = CollectionItem(name: "Owl", state: .have)
        owl.picture = picture
        let animals = ItemCollection(name: "Wooden animals", owner: "Ella", items: [owl])
        vault.collections.collections = [animals]
        let needed = vault.keptPictureIDs
        #expect(!needed.isEmpty)
        vault.delete(.collectionItem(owl.id, from: animals.id), now: Self.now)
        #expect(vault.keptPictureIDs == needed)
        let goes = DeletedThings.goes(Self.now, calendar: Self.calendar)
        vault.deletedThings.tidy(now: goes.addingTimeInterval(-1), calendar: Self.calendar)
        #expect(vault.deletedThings.items.count == 1)
        vault.deletedThings.tidy(now: goes, calendar: Self.calendar)
        #expect(vault.deletedThings == .empty && vault.keptPictureIDs.isEmpty)
    }

    @Test func saysHowLongIsLeft() {
        let calendar = Self.calendar
        func left(_ days: Int) -> String {
            DeletedThings.left(Self.now, now: calendar.date(byAdding: .day, value: days, to: Self.now)!, calendar: calendar)
        }
        #expect(left(0) == "30 days left" && left(18) == "12 days left" && left(29) == "Goes tomorrow" && left(30) == "Goes today")
    }

    @Test func staysOnThisDevice() throws {
        var (vault, deletions) = try Self.full()
        vault.delete(deletions[0], now: Self.now)
        let kept = vault.deletedThings
        #expect(vault.forAnotherDevice().deletedThings == .empty)
        #expect(vault.restoring(Vault.fresh).deletedThings == kept)
    }

    @Test func aReminderKeepsEverythingButItsAmounts() throws {
        let note = DueExtras(kind: .bill, price: Price(pence: 1200, period: .monthly))
        let copy = DeletedReminderCopy(title: "Broadband", listID: "home", listName: "Home", due: DateComponents(year: 2027, month: 1, day: 20), notes: "Ring them",
                                       alarms: [.before(seconds: 600)],
                                       repeats: [KeptRepeat(frequency: 2, interval: 1, weekdays: [.init(day: 2, week: 1)], until: Self.now)], billNote: note)
        var vault = Vault.fresh
        let thing = DeletedThing(deletedAt: Self.now, what: .reminder(copy))
        vault.deletedThings.keep(thing)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.deletedThings.items == [thing] && thing.lost != nil)
        vault.deletedThings.hideAmounts()
        guard case .reminder(let bare)? = vault.deletedThings.items.first?.what else { return #expect(Bool(false)) }
        #expect(bare.billNote?.price == nil && bare.title == "Broadband" && bare.billNote != nil)
    }

    /// Deleted on one phone it goes from the other, and put back it is on both again.
    @Test func aSharedFirstComesBackOnBothPhones() async throws {
        var (sam, alex, _) = try await FamilyFirstsSharingTests.phones()
        let id = try sam.keep("Took her first steps")
        await FamilyFirstsSharingTests.settle(&sam, &alex)
        let deleted = sam.vault.delete(.first(id), now: Self.now)
        let thing = try #require(deleted)
        await FamilyFirstsSharingTests.settle(&sam, &alex)
        #expect(alex.lines.isEmpty && sam.lines.isEmpty)
        try sam.vault.putBack(thing.id, now: FamilyFirstsSharingTests.later(5))
        await FamilyFirstsSharingTests.settle(&sam, &alex)
        #expect(sam.lines == ["Took her first steps"] && alex.lines == sam.lines)
    }
}
