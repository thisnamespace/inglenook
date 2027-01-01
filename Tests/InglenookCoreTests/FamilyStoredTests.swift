import Foundation
import Testing
@testable import InglenookCore

/// Stage 3: a family saved by an older build still opens, and what is sealed once an item is taken
/// back. Invented family: Sam (organiser) and Alex, with Ella and Noah.
@Suite("Family stored and taken back")
struct FamilyStoredTests {
    static let now = FamilyJoiningTests.now
    /// What makes a phone who it is in the family. Everything else may be missing.
    static let essential: Set<String> = ["deviceID", "deviceKeyRaw", "isOrganiser"]
    /// Added after the first version.
    static let added = ["highestEpoch", "claimWaits", "accounts", "joinCreators", "leavingShare", "vouched", "vouchedEpoch",
                        "spaceGoneSince", "needsVerification", "keptHere"]

    static func json(_ replica: FamilyReplica) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(replica)) as? [String: Any])
    }

    static func replica(_ json: [String: Any]) throws -> FamilyReplica {
        try JSONDecoder().decode(FamilyReplica.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: Older shapes

    @Test func aFamilySavedByTheFirstVersionOpensAndSyncs() async throws {
        var family = try await FamilyJoiningTests.family()
        var old = try Self.json(family.sam.replica)
        for key in Self.added { old[key] = nil }
        old["participantsToRemove"] = [String]()
        var entries = try #require(old["entries"] as? [String: [String: Any]])
        for name in entries.keys { entries[name]?["sealedEpoch"] = nil }
        old["entries"] = entries

        // Inside the vault's own shape, where a family that doesn't decode would be dropped.
        let state = try JSONSerialization.data(withJSONObject: ["replica": old, "sharing": ["meals": true, "collections": [String]()]] as [String: Any])
        let opened = try #require(try JSONDecoder().decode(FamilyState.self, from: state).replica)
        #expect(opened.members == family.sam.replica.members)
        #expect(opened.epoch == 1 && opened.highestEpoch == 1 && opened.isOrganiser && opened.phase == .member)
        #expect(opened.spaceGoneSince == nil && !opened.needsVerification)

        family.sam.replica = opened
        try family.sam.replica.share(.fact(SharedFact(text: "Piano is at 5", sharedBy: try #require(opened.memberID))))
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.waitingToSend == 0)
        #expect(family.alex.replica.facts.map(\.text) == ["Piano is at 5"])
        #expect(family.alex.replica.members.count == 4)
    }

    @Test func anyOnePartMissingOrUnreadableKeepsTheRest() async throws {
        let whole = try Self.json(try await FamilyJoiningTests.family().alex.replica)
        for key in whole.keys where !Self.essential.contains(key) {
            var missing = whole, damaged = whole
            missing[key] = nil
            damaged[key] = "not what it should be"
            for json in [missing, damaged] {
                let opened = try Self.replica(json)
                #expect(opened.publicKey.count == 32, "\(key)")
                if key != "entries" { #expect(opened.members.count == 4, "\(key)") }
            }
        }
    }

    @Test func anItemThatCannotBeReadIsFetchedAgain() async throws {
        var family = try await FamilyJoiningTests.family()
        var stored = try Self.json(family.alex.replica)
        var entries = try #require(stored["entries"] as? [String: Any])
        for name in entries.keys where name.hasPrefix("member.") && name != "member.\(family.ella.id.uuidString)" { entries[name] = ["record": 7] }
        stored["entries"] = entries
        family.alex.replica = try Self.replica(stored)
        #expect(family.alex.replica.members.map(\.name) == ["Ella"])
        #expect(family.alex.replica.changeToken == nil)
        await family.alex.sync()
        #expect(family.alex.replica.phase == .member)
        #expect(family.alex.replica.members.map(\.name) == ["Alex", "Sam", "Ella", "Noah"])
    }

    @Test func everyPartIsSavedAndRead() async throws {
        var replica = try await FamilyJoiningTests.family().sam.replica
        replica.highestEpoch = 4
        replica.claimWaits = 1
        replica.leavingShare = [UUID()]
        replica.rotationExcluding = [UUID()]
        replica.spaceWent(at: Self.now)
        replica.verificationNeeded(true)
        let back = try JSONDecoder().decode(FamilyReplica.self, from: JSONEncoder().encode(replica))
        #expect(back.highestEpoch == 4 && back.claimWaits == 1)
        #expect(back.leavingShare == replica.leavingShare && back.rotationExcluding == replica.rotationExcluding)
        #expect(back.accounts == replica.accounts && !back.accounts.isEmpty)
        #expect(back.joinCreators == replica.joinCreators)
        #expect(back.vouched == replica.vouched && back.vouchedEpoch == replica.vouchedEpoch)
        #expect(back.spaceGoneSince == Self.now && back.needsVerification)
        #expect(back.entries.mapValues(\.sealedEpoch) == replica.entries.mapValues(\.sealedEpoch))
        #expect(back.changeToken == replica.changeToken)
    }

    // MARK: Taken back

    @Test func aTakenBackItemIsSealedAsItsNameAndStampOnly() async throws {
        var family = try await FamilyJoiningTests.family()
        let fact = FamilyItem.fact(SharedFact(text: "Swimming kit goes in on Tuesdays", sharedBy: try #require(family.sam.replica.memberID)))
        try family.sam.replica.share(fact)
        await family.sam.sync()
        await family.alex.sync()
        try family.sam.replica.unshare(fact)
        await family.sam.sync()

        let key = try #require(family.sam.replica.currentKey)
        let box = try #require(await family.cloud.records[fact.recordName]?.record.payload)
        let plain = try key.open(box, recordName: fact.recordName, recordType: FamilyReplica.itemType)
        let sealed = try #require(try JSONSerialization.jsonObject(with: FamilySignedRecord(reading: plain).record) as? [String: Any])
        #expect(Set(sealed.keys) == ["v", "kind", "name", "counter", "device"])
        #expect(sealed["name"] as? String == fact.recordName)

        // The words go from both phones' copies too.
        await family.alex.sync()
        for replica in [family.sam.replica, family.alex.replica] {
            #expect(replica.facts.isEmpty)
            #expect(replica.entries[fact.recordName]?.record.item == nil)
            #expect(replica.entries[fact.recordName]?.record.deleted == true)
        }
    }

    @Test func aTakenBackRecordRoundTripsForEveryKind() throws {
        for item in FamilyModelTests.items {
            let record = FamilyRecord(item: item, counter: 9, deviceID: FamilyModelTests.phone, deleted: true, author: FamilyModelTests.sam, at: Self.now)
            let back = try FamilyRecord.decode(record.encoded())
            #expect(back == record)
            #expect(back.deleted && back.item == nil && back.author == nil && back.at == nil)
            #expect(back.name == item.recordName && back.stamp == FamilyMerge.Stamp(counter: 9, deviceID: FamilyModelTests.phone, deleted: true))
        }
    }

    @Test func mealsAndRecipesTakenBackGoFromTheOtherPhone() async throws {
        var (sam, alex, _) = try await FamilyMealsWiringTests.phones()
        let day = "2027-01-14"
        let soup = Recipe(title: "Soup", serves: 4, ingredients: [Ingredient(name: "carrot", amount: 4)])
        try sam.book.save(soup)
        sam.book.plan.add(Dish(recipeID: soup.id, title: "Soup", eaters: [sam.profile("Sam")]), on: day, at: .dinner)
        sam.book.plan.add(Dish(title: "Toast", eaters: [sam.profile("Ella")]), on: day, at: .breakfast)
        await sam.sync()
        await alex.sync()
        #expect(alex.book.recipes.map(\.title) == ["Soup"])
        #expect(alex.book.plan.meals.count == 2)

        sam.book.plan.set([], on: day, at: .dinner)
        sam.book.deleteRecipe(soup.id)
        await sam.sync()
        await alex.sync()
        #expect(alex.book.recipes.isEmpty)
        #expect(alex.book.plan.meals.map(\.slot) == [.breakfast])
    }
}
