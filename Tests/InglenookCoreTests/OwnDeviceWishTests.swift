import Foundation
import Testing
@testable import InglenookCore

/// Wish lists between one person's own devices (Michael, 30 Dec 2026). Invented names and shops (rule 7).
@Suite("Wish lists on your own devices")
struct OwnDeviceWishTests {
    typealias Device = OwnDevicesTests.Device
    static let name = OwnDeviceSection.wishes.recordName

    static func price(_ pence: Int, _ shop: String, day: Double) -> WishPrice {
        WishPrice(pence: pence, shop: shop, seenAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + day * 86_400))
    }

    /// Percy, with a telescope and a kite on the list, on both devices.
    static func inStep(_ zone: FakePrivateZone) async throws -> (Device, Device, percy: UUID, telescope: UUID, kite: UUID) {
        var vault = OwnDevicesTests.samsVault()
        let percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        // Added first: the checks can't change what they are given.
        let added = (vault.wishes.add("Telescope", for: percy.id, targetPence: 2_000), vault.wishes.add("Kite", for: percy.id))
        let telescope = try #require(added.0), kite = try #require(added.1)
        vault.wishes.change(telescope.id) { $0.see(price(2_499, "Meadow Toys", day: 0)) }
        let (phone, pad) = try await OwnDevicesTests.inStep(zone, phone: vault)
        #expect(pad.vault.wishes == vault.wishes)
        return (phone, pad, percy.id, telescope.id, kite.id)
    }

    @Test func changesOnBothAreKeptAndADeletionCarries() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad, percy, telescope, kite) = try await Self.inStep(zone)
        try await OwnDeviceCombineTests.apart(zone, &phone, &pad) { phone, pad in
            phone.wishes.change(telescope) { $0.targetPence = 2_200 }
            phone.wishes.change(telescope) { $0.see(Self.price(2_199, "Harbour Books", day: 1)) }
            phone.wishes.add("Skates", for: percy)
            phone.wishes.delete(kite)
            pad.wishes.change(telescope) { $0.what = "Beginner's telescope" }
            pad.wishes.change(telescope) { $0.see(Self.price(1_899, "Hilltop Hobbies", day: 2)) }
            pad.wishes.add("Whale book", for: percy)
        }
        #expect(phone.vault.wishes == pad.vault.wishes)
        #expect(Set(phone.vault.wishes.wishes.map(\.what)) == ["Beginner's telescope", "Skates", "Whale book"])
        let wish = try #require(phone.vault.wishes.wish(telescope))
        #expect(wish.targetPence == 2_200)
        #expect(Set(wish.seen.map(\.shop)) == ["Meadow Toys", "Harbour Books", "Hilltop Hobbies"])
        #expect(wish.lowest?.pence == 1_899)
    }

    /// The newer price from a shop stays whole, whichever device saw it and whichever synced last.
    @Test func aShopsNewerPriceIsNeverMixedWithTheOlder() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad, _, telescope, _) = try await Self.inStep(zone)
        try await OwnDeviceCombineTests.apart(zone, &phone, &pad) { phone, pad in
            // The same amount as before, seen later: only its day changed.
            phone.wishes.change(telescope) { $0.see(Self.price(2_499, "Meadow Toys", day: 3)) }
            pad.wishes.change(telescope) { $0.see(Self.price(1_799, "meadow toys", day: 1)) }
        }
        for vault in [phone.vault, pad.vault] {
            #expect(vault.wishes.wish(telescope)?.seen == [Self.price(2_499, "Meadow Toys", day: 3)])
        }
    }

    @Test func theSameWishAddedOnBothIsOne() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad, percy, _, _) = try await Self.inStep(zone)
        try await OwnDeviceCombineTests.apart(zone, &phone, &pad) { phone, pad in
            phone.wishes.add("Skates", for: percy, targetPence: 3_500)
            pad.wishes.add("skates", for: percy)
        }
        let skates = phone.vault.wishes.open(for: percy).filter { $0.what.lowercased() == "skates" }
        #expect(skates.count == 1 && skates.first?.targetPence == 3_500)
        #expect(pad.vault.wishes == phone.vault.wishes)
    }

    @Test func giftIdeasAndWishesStayApart() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad, percy, _, _) = try await Self.inStep(zone)
        try await OwnDeviceCombineTests.apart(zone, &phone, &pad) { phone, pad in
            // The same thing as a secret idea on one device and a wish on the other.
            let added = phone.gifts.addPerson(named: "Percy", profiles: phone.profiles)
            let person = try #require(added)
            phone.gifts.ideas.append(GiftIdea(personID: person.id, what: "Skates"))
            phone.gifts.ideas.append(GiftIdea(personID: person.id, what: "CANARY drum"))
            pad.wishes.add("Skates", for: percy)
        }
        for vault in [phone.vault, pad.vault] {
            #expect(vault.gifts.ideas.map(\.what).sorted() == ["CANARY drum", "Skates"])
            #expect(vault.wishes.wishes.filter { $0.what == "Skates" }.count == 1)
            let records = try vault.ownDeviceRecords()
            let sent = try #require(records[.wishes])
            #expect(!String(decoding: sent, as: UTF8.self).contains("CANARY"))
        }
    }

    /// A version with no wish lists holds the part unread (`aNewerVersionsRecordIsHeld`). Once updated, it
    /// opens what it held, and what was added on each device is kept.
    @Test func aDeviceThatUpdatesOpensWhatItHeld() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad, percy, _, _) = try await Self.inStep(zone)
        let record = try #require(await zone.records[Self.name]?.record)
        // As the older version left it: the record held, and nothing in the vault.
        pad.vault.wishes = .empty
        pad.vault.ownDevices?.sections[Self.name] = nil
        pad.vault.ownDevices?.held[Self.name] = record
        pad.vault.ownDevices?.newerVersion.insert(Self.name)
        #expect(pad.state.updateNote != nil)
        pad.vault.wishes.add("Whale book", for: percy)
        try await OwnDeviceCombineTests.settle(&phone, &pad)
        #expect(pad.state.updateNote == nil)
        #expect(Set(pad.vault.wishes.wishes.map(\.what)) == ["Telescope", "Kite", "Whale book"])
        #expect(phone.vault.wishes == pad.vault.wishes)
    }

    @Test func aWishForSomeoneDeletedCanStillBeSeen() {
        let percy = FamilyProfile(name: "Percy"), sam = FamilyProfile(name: "Sam")
        var book = WishBook.empty
        book.add("Telescope", for: percy.id)
        book.add("Kite", for: sam.id)
        #expect(book.leftBehind(by: [sam]).map(\.what) == ["Telescope"])
        #expect(book.leftBehind(by: [sam, percy]).isEmpty)
    }
}
