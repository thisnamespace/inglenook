import Foundation
import Testing
@testable import InglenookCore

/// Two of one person's devices changed while apart, and what each ends up with. Invented names only (rule 7).
@Suite struct OwnDeviceCombineTests {
    typealias Device = OwnDevicesTests.Device

    /// Both change while neither can reach iCloud, then the iPad syncs first.
    static func apart(_ zone: FakePrivateZone, _ phone: inout Device, _ pad: inout Device,
                      _ change: (inout Vault, inout Vault) throws -> Void) async throws {
        await zone.setOffline("Sam's iPhone", true)
        await zone.setOffline("Sam's iPad", true)
        try change(&phone.vault, &pad.vault)
        try await phone.sync()
        try await pad.sync()
        await zone.setOffline("Sam's iPhone", false)
        await zone.setOffline("Sam's iPad", false)
        try await settle(&phone, &pad)
    }

    static func settle(_ phone: inout Device, _ pad: inout Device) async throws {
        try await pad.sync()
        try await phone.sync()
        try await pad.sync()
        // Settled: neither has anything more to send.
        #expect(try await phone.sync().sends.isEmpty)
        #expect(try await pad.sync().sends.isEmpty)
    }

    static func sets(_ vault: Vault) -> [String] { vault.collections.collections.map(\.name).sorted() }

    @Test func addingToOneCollectionOnBothKeepsBoth() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = OwnDevicesTests.samsVault()
        let set = ItemCollection(name: "Garden builds", owner: "Ottilie", items: [
            CollectionItem(name: "Rose"), CollectionItem(name: "Tulip"), CollectionItem(name: "Fern")
        ])
        vault.collections.add(set)
        var (phone, pad) = try await OwnDevicesTests.inStep(zone, phone: vault)
        #expect(pad.vault.collections.collections.first?.items.map(\.name) == ["Rose", "Tulip", "Fern"])

        try await Self.apart(zone, &phone, &pad) { phone, pad in
            phone.collections.collections[0].items.append(CollectionItem(name: "Orchid", state: .want))
            phone.collections.change(set.items[0].id, in: set.id) { $0.state = .have }
            pad.collections.collections[0].items.append(CollectionItem(name: "Daisy"))
            pad.collections.change(set.items[0].id, in: set.id) { $0.note = "On the shelf" }
            pad.collections.deleteItem(set.items[2].id, from: set.id)
        }
        #expect(phone.vault.collections == pad.vault.collections)
        let items = try #require(phone.vault.collections.collections.first).items
        #expect(Set(items.map(\.name)) == ["Rose", "Tulip", "Orchid", "Daisy"])
        // Two details of one item, each changed on a different device.
        let rose = try #require(items.first { $0.name == "Rose" })
        #expect(rose.state == .have)
        #expect(rose.note == "On the shelf")
    }

    @Test func theLaterOfTwoChangesToOneDetailStays() async throws {
        for phoneIsLater in [true, false] {
            let zone = FakePrivateZone(account: "sam")
            var (phone, pad) = try await OwnDevicesTests.inStep(zone)
            await zone.setOffline("Sam's iPhone", true)
            await zone.setOffline("Sam's iPad", true)
            phone.vault.memory[0].text = "Ottilie swims on Wednesdays"
            pad.vault.memory[0].text = "Ottilie swims on Fridays"
            let early = Date(timeIntervalSinceReferenceDate: 800_000_000)
            try await phone.sync(now: phoneIsLater ? early + 3600 : early)
            try await pad.sync(now: phoneIsLater ? early : early + 3600)
            await zone.setOffline("Sam's iPhone", false)
            await zone.setOffline("Sam's iPad", false)
            try await Self.settle(&phone, &pad)
            #expect(phone.memory == [phoneIsLater ? "Ottilie swims on Wednesdays" : "Ottilie swims on Fridays"])
            #expect(pad.memory == phone.memory)
        }
    }

    @Test func aDeleteReachesTheOtherDeviceAndAChangeOutlivesOne() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = OwnDevicesTests.samsVault()
        vault.memory.append(MemoryItem(text: "Ottilie likes plums", origin: .user))
        var (phone, pad) = try await OwnDevicesTests.inStep(zone, phone: vault)
        try await Self.apart(zone, &phone, &pad) { phone, pad in
            phone.memory.removeAll()
            pad.memory[1].text = "Ottilie likes ripe plums"
        }
        #expect(phone.memory == ["Ottilie likes ripe plums"])
        #expect(pad.memory == phone.memory)
    }

    @Test func threeSyncsApartStillSettle() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        await zone.setOffline("Sam's iPhone", true)
        for text in ["One", "Two", "Three"] {
            phone.remember(text)
            try await phone.sync()
            pad.remember("iPad " + text)
            try await pad.sync()
        }
        await zone.setOffline("Sam's iPhone", false)
        try await Self.settle(&phone, &pad)
        #expect(phone.memory == ["One", "Ottilie swims on Tuesdays", "Three", "Two", "iPad One", "iPad Three", "iPad Two"])
        #expect(pad.memory == phone.memory)
    }

    @Test func aChangeMadeWhileTheSyncWasOutIsKept() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        pad.remember("Ottilie's goggles are in the car")
        try await pad.sync()
        var state = phone.state
        _ = await OwnDeviceSync.run(&state, local: try phone.vault.ownDeviceRecords(), over: phone.client)
        phone.remember("Ottilie has a cold")
        phone.vault.ownDevices = state
        OwnDeviceSync.applyArrivals(to: &phone.vault)
        #expect(phone.memory.count == 3)
        #expect(phone.state.hasCombined)
        try await Self.settle(&phone, &pad)
        #expect(pad.memory == phone.memory)
        #expect(pad.memory.count == 3)
    }

    // MARK: A new device that has things of its own

    /// Joins without the iPad starting empty.
    static func join(_ zone: FakePrivateZone, phone: Vault, pad: Vault) async throws -> (Device, Device) {
        var phone = Device("Sam's iPhone", zone: zone, vault: phone)
        var pad = Device("Sam's iPad", zone: zone, vault: pad)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        let code = try #require(pad.state.safetyCode)
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(code)
        #expect(confirmed)
        try phone.vault.ownDevices!.approve(join, code: code)
        try await phone.sync()
        try await settle(&phone, &pad)
        return (phone, pad)
    }

    @Test func whatANewDeviceAlreadyHeldIsKeptAndShared() async throws {
        var pad = Vault()
        pad.memory.append(MemoryItem(text: "Gran is allergic to nuts", origin: .user))
        _ = pad.collections.add(ItemCollection(name: "Shells", owner: "Robin", items: [CollectionItem(name: "Cowrie")]))
        let (phone, after) = try await Self.join(FakePrivateZone(account: "sam"), phone: OwnDevicesTests.samsVault(), pad: pad)
        #expect(phone.memory == ["Gran is allergic to nuts", "Ottilie swims on Tuesdays"])
        #expect(after.memory == phone.memory)
        #expect(Self.sets(phone.vault) == ["Shells"])
        #expect(after.vault.collections == phone.vault.collections)
    }

    @Test func aPersonEnteredOnBothIsOnePerson() async throws {
        var phone = Vault(), pad = Vault()
        phone.profiles.ensureOwner()
        phone.profiles.people[0].name = "Sam"
        let phoneOttilie = try phone.profiles.addProfile(named: "Ottilie", stage: .child)
        _ = phone.collections.add(ItemCollection(name: "Shells", owner: "Ottilie", items: [CollectionItem(name: "Cowrie", state: .have)]),
                                  profiles: phone.profiles)
        // The iPad made its own "Me", and someone added Ottilie and her shells there too.
        pad.profiles.ensureOwner()
        _ = try pad.profiles.addProfile(named: "ottilie", stage: .child)
        _ = pad.collections.add(ItemCollection(name: "Shells", owner: "Ottilie", items: [
            CollectionItem(name: "Cowrie"), CollectionItem(name: "Limpet")
        ]), profiles: pad.profiles)

        let (one, two) = try await Self.join(FakePrivateZone(account: "sam"), phone: phone, pad: pad)
        for vault in [one.vault, two.vault] {
            #expect(vault.profiles.people.map(\.name).sorted() == ["Ottilie", "Sam"])
            #expect(vault.profiles.ownerProfile?.name == "Sam")
            let shells = vault.collections.collections
            #expect(shells.count == 1)
            #expect(shells.first?.profileID == phoneOttilie.id)
            #expect(shells.first?.items.map(\.name).sorted() == ["Cowrie", "Limpet"])
            #expect(shells.first?.items.first { $0.name == "Cowrie" }?.state == .have)
        }
    }

    @Test func aDeviceRestoredFromACopyAddsNothingTwice() async throws {
        var phone = OwnDevicesTests.samsVault()
        _ = phone.collections.add(ItemCollection(name: "Shells", owner: "Robin", items: [CollectionItem(name: "Cowrie")]))
        phone.profiles.ensureOwner()
        phone.profiles.people[0].name = "Sam"
        let pad = Vault().restoring(phone.forAnotherDevice())
        let (one, two) = try await Self.join(FakePrivateZone(account: "sam"), phone: phone, pad: pad)
        #expect(one.memory == ["Ottilie swims on Tuesdays"])
        #expect(two.memory == one.memory)
        #expect(one.vault.collections == phone.collections)
        #expect(two.vault.collections == phone.collections)
        #expect(one.vault.profiles.people == phone.profiles.people)
        #expect(two.vault.profiles.people == phone.profiles.people)
    }

    @Test func aSkillWaitingHereIsNotUndoneThere() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        let kit = Skill(draft: SkillDraft(name: "Swimming kit", instruction: "Remind me to pack Ottilie's swimming kit"),
                        status: .approved, origin: .user)
        phone.vault.skills.append(kit)
        try await Self.settle(&phone, &pad)
        #expect(pad.vault.skills.map(\.status) == [.proposed])
        // Another skill made on the iPad sends that one, and not that this one waits here.
        pad.vault.skills.append(Skill(draft: SkillDraft(name: "Library books", instruction: "Ask about library books on Fridays"),
                                      status: .approved, origin: .user))
        try await Self.settle(&phone, &pad)
        #expect(phone.vault.skills.first { $0.id == kit.id }?.status == .approved)
        #expect(phone.vault.skills.count == 2)
        #expect(phone.vault.skills.first { $0.id != kit.id }?.status == .proposed)
        #expect(pad.vault.skills.first { $0.id == kit.id }?.status == .proposed)
    }

    @Test func pricesStayWithEachDeviceWhileTheMoneyLockIsOn() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = OwnDevicesTests.samsVault()
        vault.due["council"] = DueExtras(kind: .renewal, price: Price(pence: 12000, period: .monthly))
        var (phone, pad) = try await OwnDevicesTests.inStep(zone, phone: vault)
        #expect(pad.vault.due["council"]?.price?.pence == 12000)

        // Locked on the iPhone: its prices leave the vault, and the iPad keeps its own.
        let key = StoreLock.newKey()
        phone.vault.moneyLock = MoneyLock(lock: try StoreLock(key, store: .money, kind: .pin, secret: "482915", deviceSecret: StoreLock.newKey(), rounds: 10),
                                          recovery: try StoreRecovery(key, store: .money, code: RecoveryCode()), biometrics: false)
        phone.vault.due["council"]?.price = nil
        phone.vault.due["council"]?.leadDays = 5
        try await Self.settle(&phone, &pad)
        #expect(pad.vault.due["council"]?.price?.pence == 12000)
        #expect(pad.vault.due["council"]?.leadDays == 5)

        // A price waiting to go behind the lock isn't sent, and one that arrives isn't shown there.
        phone.vault.due["gym"] = DueExtras(kind: .renewal, price: Price(pence: 900, period: .monthly))
        pad.vault.due["council"]?.price = Price(pence: 13000, period: .monthly)
        try await Self.settle(&phone, &pad)
        #expect(pad.vault.due["gym"] != nil)
        #expect(pad.vault.due["gym"]?.price == nil)
        #expect(phone.vault.due["gym"]?.price?.pence == 900)
        #expect(phone.vault.due["council"]?.price == nil)
        #expect(pad.vault.due["council"]?.price?.pence == 13000)
    }

    @Test func anOlderCopyPutBackInTheZoneIsNotTaken() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        let old = try #require(await zone.records["section.memory"]?.record)
        phone.remember("Ottilie has a cold")
        try await Self.settle(&phone, &pad)
        let now = try #require(await zone.records["section.memory"]?.record)
        await zone.plant(FamilyCloudRecord(name: old.name, type: old.type, payload: old.payload, tag: now.tag))
        try await phone.sync()
        try await pad.sync()
        #expect(phone.memory.count == 2)
        #expect(pad.memory == phone.memory)
        let box = try #require(await zone.records["section.memory"]?.record.payload)
        #expect(box != old.payload)
    }

    @Test func aPartBroughtBackStaysBackThroughLaterEdits() async throws {
        let zone = FakePrivateZone(account: "sam")
        let (phone, _) = try await OwnDevicesTests.inStep(zone)
        var state = phone.state
        var local = try phone.vault.ownDeviceRecords()
        local[.memory] = nil
        _ = await OwnDeviceSync.run(&state, local: local, over: phone.client)
        let gone = try #require(state.sections["section.memory"])
        #expect(gone.deleted)
        for body in ["[]", "[ ]", "[  ]"] {
            local[.memory] = Data(body.utf8)
            _ = await OwnDeviceSync.run(&state, local: local, over: phone.client)
            #expect(state.sections["section.memory"]?.deleted == false)
            #expect(state.sections["section.memory"]?.revivedFrom == gone.counter)
        }
    }

    // MARK: The pieces

    static func value(_ json: String) throws -> JSONValue { try #require(JSONValue(data: Data(json.utf8))) }

    @Test func totalsAddUpAndWholeEntriesStayWhole() throws {
        var combine = OwnDeviceCombine(mineWins: true)
        let spent = combine.combine(base: try Self.value("{\"spent\":{\"Ella\":10}}"), mine: try Self.value("{\"spent\":{\"Ella\":15}}"),
                                    theirs: try Self.value("{\"spent\":{\"Ella\":12,\"Percy\":3}}"))
        #expect(try spent == Self.value("{\"spent\":{\"Ella\":17,\"Percy\":3}}"))
        // Two different choices, each with its details, can't be both.
        var whole = OwnDeviceCombine(mineWins: false, whole: true)
        let start = whole.combine(base: try Self.value("{\"start\":{\"home\":{}}}"), mine: try Self.value("{\"start\":{\"ask\":{}}}"),
                                  theirs: try Self.value("{\"start\":{\"place\":{\"name\":\"Gran's\"}}}"))
        #expect(try start == Self.value("{\"start\":{\"place\":{\"name\":\"Gran's\"}}}"))
    }

    @Test func anOrderChangedOnOneDeviceIsKeptWithTheOthersAdditions() throws {
        func list(_ words: [String]) throws -> JSONValue { try Self.value(String(decoding: JSONEncoder().encode(words), as: UTF8.self)) }
        var combine = OwnDeviceCombine(mineWins: true)
        let moved = combine.combine(base: try list(["a", "b", "c"]), mine: try list(["c", "a", "b"]), theirs: try list(["a", "b", "x", "c"]))
        #expect(try moved == list(["c", "a", "b", "x"]))
        var other = OwnDeviceCombine(mineWins: true)
        let movedThere = other.combine(base: try list(["a", "b"]), mine: try list(["a", "b", "y"]), theirs: try list(["b", "a"]))
        #expect(try movedThere == list(["b", "y", "a"]))
    }

    @Test func aVaultSaysTheSameWhateverOrderItsSetsComeOut() throws {
        var one = Vault(), two = Vault()
        let ids = (1...40).map { "list-\($0)" }
        ids.forEach { one.sharedWithOthers.insert($0) }
        ids.reversed().forEach { two.sharedWithOthers.insert($0) }
        #expect(try one.ownDeviceRecords()[.sharedWithOthers] == two.ownDeviceRecords()[.sharedWithOthers])
    }
}
