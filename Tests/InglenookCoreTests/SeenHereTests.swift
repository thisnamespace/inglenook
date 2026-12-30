import Foundation
import Testing
@testable import InglenookCore

/// A device forgets what the vault keeps about a reminder or an event only once it has seen that for
/// itself and it has then gone. Invented names only (rule 7).
@Suite("What this device has seen for itself") struct SeenHereTests {
    static let start = Date(timeIntervalSinceReferenceDate: 820_000_000)
    static func days(_ count: Double) -> Date { start.addingTimeInterval(count * 86_400) }

    // MARK: The record

    @Test func onlyWhatWasSeenAndThenWentIsGone() {
        var seen = SeenHere.nothing
        let first = seen.gone(.bill, named: ["a", "b", "c"]) { $0 == "a" ? .here : $0 == "b" ? .gone : .cantTell }
        #expect(first.isEmpty)
        let second = seen.gone(.bill, named: ["a", "b", "c"]) { _ in .gone }
        #expect(second == ["a"])
        // Not being able to look is neither seeing it nor missing it.
        let third = seen.gone(.bill, named: ["a", "b", "c"]) { _ in .cantTell }
        #expect(third.isEmpty)
        #expect(seen.has(.bill, "a"))
        #expect(!seen.has(.bill, "c"))
        #expect(!seen.has(.event, "a"))
    }

    @Test func anIdentifierGoesWithItsEntry() {
        var seen = SeenHere.nothing
        seen.saw(.bill, "a")
        seen.saw(.event, "a")
        _ = seen.gone(.bill, named: []) { _ in .here }
        #expect(!seen.hasAny(.bill))
        #expect(seen.has(.event, "a"))
        seen.forget(.event, ["a"])
        #expect(seen == .nothing)
    }

    @Test func itHoldsSoManyAndNoMore() {
        var seen = SeenHere.nothing
        let many = Set((0..<(SeenHere.most + 50)).map { "event-\($0)" })
        _ = seen.gone(.event, named: many) { _ in .here }
        #expect(many.filter { seen.has(.event, $0) }.count == SeenHere.most)
        // One left out counts as never seen, so what it names is kept.
        let gone = seen.gone(.event, named: many) { _ in .gone }
        #expect(gone.count == SeenHere.most)
    }

    @Test func itReadsWhatItCanAndAnOlderVaultOpens() throws {
        var seen = SeenHere.nothing
        seen.saw(.bill, "a")
        #expect(try JSONDecoder().decode(SeenHere.self, from: JSONEncoder().encode(seen)) == seen)
        let odd = Data(#"{"ids":{"bill":["a"],"event":7}}"#.utf8)
        #expect(try JSONDecoder().decode(SeenHere.self, from: odd) == seen)
        #expect(try JSONDecoder().decode(SeenHere.self, from: Data(#"{"ids":[1]}"#.utf8)) == .nothing)

        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault())) as? [String: Any])
        old["seenHere"] = nil
        old["eventOwnersMissing"] = nil
        let vault = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(vault.seenHere == .nothing)
        #expect(vault.eventOwnersMissing.isEmpty)
    }

    @Test func itStaysOnThisDevice() {
        var vault = Vault()
        vault.seenHere.saw(.bill, "a")
        vault.eventOwnersMissing = ["swim": Self.start]
        let copy = vault.forAnotherDevice()
        #expect(copy.seenHere == .nothing)
        #expect(copy.eventOwnersMissing.isEmpty)
        #expect(vault.restoring(copy).seenHere == vault.seenHere)
    }

    // MARK: Bills

    @Test func aNoteFromAnotherDeviceWaitsForItsReminder() {
        var vault = Vault()
        vault.due = ["mot": DueExtras(kind: .mot)]
        // Reminders hasn't finished syncing here, for well over a week.
        for day in 0..<30 { _ = vault.forgetGoneBills(now: Self.days(Double(day))) { _ in .gone } }
        #expect(vault.due["mot"] != nil)
        #expect(vault.dueMissing.isEmpty)
        // It arrives, and is then deleted in Reminders: the note goes a week later.
        _ = vault.forgetGoneBills(now: Self.days(30)) { _ in .here }
        _ = vault.forgetGoneBills(now: Self.days(31)) { _ in .gone }
        _ = vault.forgetGoneBills(now: Self.days(37)) { _ in .gone }
        #expect(vault.due["mot"] != nil)
        let changed = vault.forgetGoneBills(now: Self.days(38)) { _ in .gone }
        #expect(changed)
        #expect(vault.due.isEmpty)
        #expect(vault.dueMissing.isEmpty)
        #expect(vault.seenHere == .nothing)
    }

    @Test func aBillMadeHereGoesThoughItWasNeverRead() {
        var vault = Vault()
        vault.due = ["film": DueExtras(kind: .subscription)]
        vault.seenHere.saw(.bill, "film")
        _ = vault.forgetGoneBills(now: Self.start) { _ in .gone }
        #expect(vault.due["film"] != nil)
        _ = vault.forgetGoneBills(now: Self.days(7)) { _ in .gone }
        #expect(vault.due.isEmpty)
    }

    @Test func aBillThatComesBackStartsTheWeekAgain() {
        var vault = Vault()
        vault.due = ["film": DueExtras(kind: .subscription)]
        _ = vault.forgetGoneBills(now: Self.start) { _ in .here }
        _ = vault.forgetGoneBills(now: Self.days(1)) { _ in .gone }
        _ = vault.forgetGoneBills(now: Self.days(5)) { _ in .here }
        _ = vault.forgetGoneBills(now: Self.days(9)) { _ in .gone }
        #expect(vault.due["film"] != nil)
        let unchanged = vault.forgetGoneBills(now: Self.days(10)) { _ in .gone }
        #expect(!unchanged)
    }

    // MARK: Who an event is for

    @Test func aChoiceFromAnotherDeviceWaitsForItsEventAndItsPerson() throws {
        var vault = Vault()
        let percy = FamilyProfile(name: "Percy", stage: .child)
        vault.eventOwners.set(percy.id, for: "swim", wholeSeries: true)
        // Neither the event nor Percy's profile has come here yet.
        for day in 0..<30 { _ = vault.forgetGoneEventOwners(now: Self.days(Double(day))) { _ in .gone } }
        #expect(vault.eventOwners.entries.count == 1)
        vault.profiles.people.append(percy)
        _ = vault.forgetGoneEventOwners(now: Self.days(30)) { _ in .here }
        #expect(vault.eventOwners.entries.count == 1)
        // With People unread by this version, no one is taken to be deleted.
        var unread = vault
        unread.profiles.people = []
        unread.unreadSections = ["profiles"]
        _ = unread.forgetGoneEventOwners(now: Self.days(31)) { _ in .here }
        #expect(unread.eventOwners.entries.count == 1)
        vault.profiles.people = []
        let changed = vault.forgetGoneEventOwners(now: Self.days(31)) { _ in .here }
        #expect(changed)
        #expect(vault.eventOwners.entries.isEmpty)
    }

    @Test func aChoiceMadeHereIsForAnEventSeenHere() {
        var vault = Vault()
        let sam = FamilyProfile(name: "Sam", stage: .child)
        vault.profiles.people = [sam]
        vault.chooseEventOwner(sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: false)
        vault.chooseEventOwner(sam.id, for: "fete#2027-02-06", wholeSeries: true)
        #expect(vault.seenHere.has(.event, "swim#2027-01-14T16:00:00Z"))
        #expect(vault.seenHere.has(.event, "fete"))
        _ = vault.forgetGoneEventOwners(now: Self.start) { _ in .gone }
        #expect(vault.eventOwners.entries.count == 2)
        // Signed out of the account for a day, then back.
        _ = vault.forgetGoneEventOwners(now: Self.days(1)) { _ in .here }
        #expect(vault.eventOwnersMissing.isEmpty)
        _ = vault.forgetGoneEventOwners(now: Self.days(2)) { _ in .gone }
        _ = vault.forgetGoneEventOwners(now: Self.days(9)) { _ in .gone }
        #expect(vault.eventOwners.entries.isEmpty)
    }

    // MARK: Outside shopping lists

    @Test func aCopyNamesNoneOfThisDevicesReminders() throws {
        var vault = Vault()
        let added = vault.meals.list.add("Milk", reason: .added(by: nil))
        let milk = try #require(added)
        vault.meals.outsideLists = [
            OutsideList(kind: .reminders, listID: "list-1", name: "Groceries", links: ["r-1": milk.id]),
            OutsideList(kind: .homeAssistant, listID: "todo.shopping", name: "Shopping", links: ["h-1": milk.id]),
        ]
        let copy = vault.forAnotherDevice()
        #expect(copy.meals.outsideList(.reminders)?.listID == "list-1")
        #expect(copy.meals.outsideList(.homeAssistant)?.links.count == 1)
        // With the links, a list still empty on the new device would have ticked Milk off.
        let before = ListBridge.plan(for: vault.meals.outsideLists[0], open: [], list: vault.meals.list)
        #expect(before.tick == [milk.id])
        let there = try #require(copy.meals.outsideList(.reminders))
        #expect(ListBridge.plan(for: there, open: [], list: copy.meals.list).tick.isEmpty)
    }
}
