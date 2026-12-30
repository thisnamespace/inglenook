import Foundation
import Testing
@testable import InglenookCore

/// The profile that is you on this device: made on the first unlock, one only, and never carried
/// to another device. Names are invented (rule 7).
@Suite("Owner profile")
struct OwnerProfileTests {
    static let now = Date(timeIntervalSince1970: 1_797_000_000)

    @Test func theFirstUnlockMakesAnEmptyAdultCalledMe() throws {
        var book = ProfileBook.empty
        let changed1 = book.ensureOwner(now: Self.now)
        #expect(changed1)
        let me = try #require(book.ownerProfile)
        #expect(me.name == "Me")
        #expect(me.stage == .adult)
        #expect(me.createdAt == Self.now)
        #expect(book.people.count == 1)
        #expect(ProfileBook.isUntouchedPlaceholder(me))
        // Asked again, nothing changes: there is only ever one.
        let changed2 = book.ensureOwner(now: Self.now)
        #expect(!changed2)
        #expect(book.people.count == 1)
        #expect(book.owner == me.id)
    }

    @Test func anExistingFamilyKeepsItsProfilesAndGetsAMeBesideThem() throws {
        var book = ProfileBook()
        let robin = try book.addProfile(named: "Robin")
        let percy = try book.addProfile(named: "Percy", stage: .child)
        book.ensureOwner(now: Self.now)
        #expect(book.people.map(\.name) == ["Robin", "Percy", "Me"])
        #expect(book.owner != robin.id && book.owner != percy.id)
    }

    @Test func aProfileAlreadyCalledMeIsNeverTakenOver() throws {
        // It may be someone else's, from a copy made on their phone.
        var book = ProfileBook()
        let theirs = try book.addProfile(named: "me")
        book.ensureOwner(now: Self.now)
        let mine = try #require(book.ownerProfile)
        #expect(mine.id != theirs.id)
        #expect(mine.name == "Me 2")
        #expect(ProfileBook.isUntouchedPlaceholder(mine))
    }

    @Test func aDeletedOwnerIsReplacedOnTheNextUnlock() throws {
        var book = ProfileBook()
        book.ensureOwner(now: Self.now)
        let first = try #require(book.owner)
        book.people.removeAll { $0.id == first }
        #expect(book.ownerProfile == nil)
        let changed3 = book.ensureOwner(now: Self.now)
        #expect(changed3)
        #expect(book.owner != first)
        #expect(book.ownerProfile?.name == "Me")
    }

    @Test func aFullBookGetsNoOwnerRatherThanAProfileTooMany() throws {
        var book = ProfileBook()
        for index in 0..<ProfileBook.maxProfiles { try book.addProfile(named: "Person \(index)") }
        book.owner = UUID()
        let changed4 = book.ensureOwner(now: Self.now)
        #expect(changed4)
        #expect(book.owner == nil)
        #expect(book.people.count == ProfileBook.maxProfiles)
        let changed5 = book.ensureOwner(now: Self.now)
        #expect(!changed5)
    }

    @Test func onlyAnUntouchedMeCountsAsThePlaceholder() {
        #expect(ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me")))
        #expect(ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me 3")))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Mel")))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me too")))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me", stage: .child)))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me", birthYear: 1990)))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me", likes: [ProfileTag(text: "walking")])))
        #expect(!ProfileBook.isUntouchedPlaceholder(FamilyProfile(name: "Me", notes: "Early riser")))
    }

    // MARK: Choosing who you are

    @Test func pickingYourselfRemovesTheUntouchedMe() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.profiles.ensureOwner(now: Self.now)
        vault.chooseOwner(robin.id)
        #expect(vault.profiles.owner == robin.id)
        #expect(vault.profiles.people.map(\.name) == ["Robin"])
    }

    @Test func pickingYourselfKeepsAMeThatHoldsAnything() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.profiles.ensureOwner(now: Self.now)
        let me = try #require(vault.profiles.owner)
        try vault.profiles.addTag("swimming", to: .likes, for: me)
        vault.chooseOwner(robin.id)
        #expect(vault.profiles.owner == robin.id)
        #expect(vault.profiles.profile(me) != nil)
    }

    @Test func pickingYourselfKeepsAMeTheMealPlanNames() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.profiles.ensureOwner(now: Self.now)
        let me = try #require(vault.profiles.owner)
        vault.meals.plan.add(Dish(title: "Fish pie", eaters: [me]), on: "2027-01-04", at: .dinner)
        vault.chooseOwner(robin.id)
        #expect(vault.profiles.profile(me) != nil)
    }

    @Test func todaysMealsFollowYouWhenTheyShowedTheOldOwner() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        let percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.profiles.ensureOwner(now: Self.now)
        vault.meals.thisPerson = vault.profiles.owner
        vault.chooseOwner(robin.id)
        #expect(vault.meals.thisPerson == robin.id)
        // Showing someone else's is left alone.
        vault.meals.thisPerson = percy.id
        let alex = try vault.profiles.addProfile(named: "Alex")
        vault.chooseOwner(alex.id)
        #expect(vault.meals.thisPerson == percy.id)
    }

    @Test func noOneUnknownCanBeChosen() throws {
        var vault = Vault()
        vault.profiles.ensureOwner(now: Self.now)
        let me = vault.profiles.owner
        vault.chooseOwner(UUID())
        #expect(vault.profiles.owner == me)
        #expect(vault.profiles.people.count == 1)
    }

    // MARK: The vault

    /// The vault's JSON with the owner taken out of the profiles, as a build before this one wrote it.
    private func withoutOwnerKey(_ vault: Vault) throws -> Data {
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        var profiles = try #require(json["profiles"] as? [String: Any])
        profiles["owner"] = nil
        json["profiles"] = profiles
        return try JSONSerialization.data(withJSONObject: json)
    }

    @Test func theOwnerIsKeptInTheVault() throws {
        var vault = Vault()
        vault.profiles.ensureOwner(now: Self.now)
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(opened.profiles.owner == vault.profiles.owner)
        #expect(opened == vault)
    }

    @Test func anOldVaultOpensWithNoOwner() throws {
        var vault = Vault()
        try vault.profiles.addProfile(named: "Robin")
        let opened = try JSONDecoder().decode(Vault.self, from: withoutOwnerKey(vault))
        #expect(opened.profiles.owner == nil)
        #expect(opened.profiles.people.map(\.name) == ["Robin"])
    }

    @Test func anOldVaultMakesWhoeverThisDeviceWasTheOwner() throws {
        // Meals, Recipes and choices used to say whose device this was, for Apple Health.
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.meals.thisPerson = robin.id
        let opened = try JSONDecoder().decode(Vault.self, from: withoutOwnerKey(vault))
        #expect(opened.profiles.owner == robin.id)
        #expect(opened.meals.thisPerson == robin.id)
    }

    @Test func aVaultSavedWithNoOwnerIsNotGivenOneFromTheMealsChoice() throws {
        // Once this build has saved it, Today's choice in Meals, Recipes and choices is only that.
        var vault = Vault()
        let percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.meals.thisPerson = percy.id
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(opened.profiles.owner == nil)
    }

    @Test func aCopyForAnotherDeviceNeverSaysWhoIsYou() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.meals.thisPerson = robin.id
        vault.chooseOwner(robin.id)
        let copy = vault.forAnotherDevice()
        #expect(copy.profiles.owner == nil)
        #expect(copy.profiles.people == vault.profiles.people)
        // Even through the file, where an old copy's meals choice could otherwise make them you.
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(copy))
        #expect(opened.profiles.owner == nil)
        let oldCopy = try JSONDecoder().decode(Vault.self, from: withoutOwnerKey(vault)).forAnotherDevice()
        #expect(oldCopy.profiles.owner == nil)
    }

    @Test func aSealedCopyNeverSaysWhoIsYou() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.chooseOwner(robin.id)
        let sealed = try VaultBackup.seal(vault, passphrase: "correct horse battery", rounds: 1_000)
        let opened = try VaultBackup.open(sealed, passphrase: "correct horse battery")
        #expect(opened.profiles.owner == nil)
        #expect(opened.profiles.people.map(\.name) == ["Robin"])
    }

    @Test func restoringSomeoneElsesCopyMarksANewMe() throws {
        // Robin's phone made the copy; Sam restores it on theirs.
        var robinsPhone = Vault()
        let robin = try robinsPhone.profiles.addProfile(named: "Robin")
        try robinsPhone.profiles.addProfile(named: "Sam")
        robinsPhone.chooseOwner(robin.id)
        var samsPhone = Vault()
        samsPhone.profiles.ensureOwner(now: Self.now)
        let restored = samsPhone.restoring(robinsPhone.forAnotherDevice())
        let mine = try #require(restored.profiles.ownerProfile)
        #expect(mine.id != robin.id)
        #expect(mine.name == "Me")
        #expect(restored.profiles.people.map(\.name) == ["Robin", "Sam", "Me"])
    }

    @Test func restoringYourOwnCopyKeepsYou() throws {
        var vault = Vault()
        let robin = try vault.profiles.addProfile(named: "Robin")
        vault.chooseOwner(robin.id)
        let copy = vault.forAnotherDevice()
        let restored = vault.restoring(copy)
        #expect(restored.profiles.owner == robin.id)
        #expect(restored.profiles.people.count == 1)
    }

    // MARK: What a brain sees

    @Test func aBrainIsToldWhichLabelOwnsThisDeviceAndNeverTheName() throws {
        var book = ProfileBook()
        let robin = try book.addProfile(named: "Robin")
        try book.addProfile(named: "Percy", stage: .child)
        book.owner = robin.id
        let items = ProfileBrief.items(book, level: .summary, now: Self.now, calendar: Calendar(identifier: .gregorian))
        #expect(items[0].title.hasPrefix("Adult A. \(ProfileBrief.ownerNote)"))
        #expect(!items[1].title.contains(ProfileBrief.ownerNote))
        #expect(!items.contains { $0.title.contains("Robin") })
    }
}
