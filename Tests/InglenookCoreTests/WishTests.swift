import Foundation
import Testing
@testable import InglenookCore

/// Wish lists. Invented people, things and shops (AGENTS.md rule 7).
@Suite("Wish lists")
struct WishTests {
    static let pip = FamilyProfile(name: "Pip", stage: .child), sam = FamilyProfile(name: "Sam")
    /// 15 Mar 2027.
    static let now = DueTests.now
    static let utc = DueTests.utc

    static func price(_ pence: Int, _ shop: String, days: Double = 0) -> WishPrice {
        WishPrice(pence: pence, shop: shop, seenAt: now.addingTimeInterval(days * 24 * 60 * 60))
    }

    @Test func eachPersonHasTheirOwnAndNothingTwice() throws {
        var book = WishBook.empty
        let added = book.add(" Telescope ", for: Self.pip.id, targetPence: 2_000, at: Self.now)
        let telescope = try #require(added)
        let again = book.add("telescope", for: Self.pip.id), nothing = book.add("  ", for: Self.pip.id)
        #expect(again == nil && nothing == nil)
        book.add("Telescope", for: Self.sam.id)
        #expect(book.open(for: Self.pip.id).map(\.what) == ["Telescope"])
        book.change(telescope.id) { $0.gotAt = Self.now }
        #expect(book.open(for: Self.pip.id).isEmpty && book.got(by: Self.pip.id).map(\.id) == [telescope.id])
        // Got once, it can be wished for again.
        let wishedAgain = book.add("Telescope", for: Self.pip.id)
        #expect(wishedAgain != nil)
        book.forget(Self.pip.id)
        #expect(book.wishes.map(\.person) == [Self.sam.id])
    }

    @Test func theLowestPriceSeenIsSetAgainstTheTarget() {
        var wish = Wish(person: Self.pip.id, what: "Telescope", targetPence: 2_000)
        #expect(wish.priceLine(calendar: Self.utc) == "Up to £20.")
        wish.see(Self.price(2_499, "Meadow Toys"))
        #expect(!wish.isAtTarget)
        #expect(wish.priceLine(calendar: Self.utc) == "Up to £20. Seen for £24.99 at Meadow Toys on 15 Mar, £4.99 over.")
        wish.see(Self.price(1_899, "Harbour Books", days: 1))
        #expect(wish.isAtTarget)
        #expect(wish.priceLine(calendar: Self.utc) == "Up to £20. Seen for £18.99 at Harbour Books on 16 Mar, which is within it.")
        // A shop's newer price takes the place of its older one, dearer or not.
        wish.see(Self.price(2_199, "harbour books", days: 2))
        #expect(wish.seen.count == 2 && wish.lowest?.pence == 2_199 && !wish.isAtTarget)
        wish.targetPence = nil
        #expect(wish.priceLine(calendar: Self.utc) == "Seen for £21.99 at harbour books on 17 Mar.")
        for number in 0..<20 { wish.see(Self.price(1_000 + number, "Shop \(number)")) }
        #expect(wish.seen.count == Wish.maxPrices)
    }

    @Test(arguments: [("£24.99", 2_499), ("£30", 3_000), ("85p", 85), ("£1,250", 125_000), ("from £20 to £30", nil), ("free", nil), ("£0", nil)] as [(String, Int?)])
    func aPriceIsReadOnlyWhenItIsPlain(_ text: String, _ pence: Int?) {
        #expect(WishPrice.pence(in: text) == pence)
    }

    /// What is handed to someone else: the wishes, and never a gift idea, what was bought or the most you'd pay.
    @Test func aSharedListHoldsNoGiftIdeas() throws {
        var vault = Vault()
        vault.profiles.people = [Self.pip]
        let added = vault.wishes.add("Telescope", for: Self.pip.id, targetPence: 2_000, at: Self.now)
        let telescope = try #require(added)
        vault.wishes.change(telescope.id) { $0.see(Self.price(2_499, "Meadow Toys")) }
        vault.wishes.add("Roller skates", for: Self.pip.id, at: Self.now)
        let made = vault.gifts.addPerson(named: "Pip", profiles: vault.profiles)
        let person = try #require(made)
        vault.gifts.ideas = [GiftIdea(personID: person.id, what: "CANARY kite", status: .bought(on: Self.now, for: .birthday))]
        vault.collections = CollectionBook(collections: [ItemCollection(name: "Trains", owner: "Pip", items: [
            CollectionItem(name: "CANARY engine", bought: BoughtMark(on: Self.now))])])
        let shared = vault.wishes.shareText(for: Self.pip)
        #expect(shared == "Pip's wish list\n- Telescope, about £24.99\n- Roller skates")
        // The view shares that and nothing else.
        let view = try OutsideClearingSourceTests.source("Shared/Views/WishViews.swift")
        #expect(view.components(separatedBy: "ShareLink(").count == 2)
        #expect(view.contains("item: model.vault.wishes.shareText(for: person))"))
    }

    /// The shopping list is written to a Reminders list others can see, and no gift idea or wish gets there.
    @Test func neitherReachesTheShoppingList() throws {
        for path in ["Shared/Views/WishViews.swift", "Shared/Views/GiftViews.swift", "Shared/Model/AppModel+Gifts.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            #expect(!source.contains("setMeals") && !source.contains(".list.add(") && !source.contains("saveReminder"), "\(path)")
        }
    }

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        var vault = Vault()
        vault.wishes.add("Telescope", for: Self.pip.id, at: Self.now)
        let data = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).wishes == vault.wishes)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["wishes"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object)).wishes == .empty)
        #expect(VaultLoss.sections["wishes"] != nil)
        // Each device keeps its own: it isn't one of the parts kept in step.
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("wishes"))
    }
}
