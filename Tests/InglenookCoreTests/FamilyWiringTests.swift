import Foundation
import Testing
@testable import InglenookCore

/// Stage 3, D1: the family as the app holds it in the vault, Only me at the gate, and requests from
/// the other adult. Invented family: Sam (organiser) and Alex, with Ella and Noah (rule 7).
@Suite("Family wiring")
struct FamilyWiringTests {
    static let now = FamilyJoiningTests.now

    /// Sam's and Alex's phones as the app holds them: a `FamilyState` each, on one fake iCloud.
    struct Phones {
        let cloud: FakeICloud
        var sam: FamilyState
        var alex: FamilyState
        let samClient: FakeICloud.Client
        let alexClient: FakeICloud.Client
        let ella: FamilyMember

        mutating func syncSam(_ marks: FamilyOnlyMe = .none) async { await sam.sync(over: samClient, marks: marks, now: FamilyWiringTests.now) }
        mutating func syncAlex(_ marks: FamilyOnlyMe = .none) async { await alex.sync(over: alexClient, marks: marks, now: FamilyWiringTests.now) }
    }

    static func phones() async throws -> Phones {
        let family = try await FamilyJoiningTests.family()
        return Phones(cloud: family.cloud,
                      sam: FamilyState(replica: family.sam.replica),
                      alex: FamilyState(replica: family.alex.replica, zone: FamilyZone(zoneName: "Family", ownerName: "sam-owner")),
                      samClient: family.sam.client, alexClient: family.alex.client, ella: family.ella)
    }

    static func generousPolicy() -> AccessPolicy {
        var policy = AccessPolicy()
        for connector in ConnectorID.allCases {
            var approvals: [String: Approval] = [:]
            for tool in ToolDescriptor.all where tool.connector == connector { approvals[tool.id] = .allowAndTell }
            policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: connector)
        }
        return policy
    }

    /// Every record in the fake iCloud, opened with the family's current key where it opens.
    static func openedRecords(_ cloud: FakeICloud, with state: FamilyState) async throws -> [String: FamilyRecord] {
        let replica = try #require(state.replica)
        var out: [String: FamilyRecord] = [:]
        for (name, stored) in await cloud.records where stored.record.type == .item {
            guard let epoch = try? FamilyKey.epoch(of: stored.record.payload), let key = replica.key(for: epoch),
                  let plain = try? key.open(stored.record.payload, recordName: name, recordType: FamilyReplica.itemType),
                  let record = try? FamilyRecord.decode(plain) else { continue }
            out[name] = record
        }
        return out
    }

    // MARK: The vault

    @Test func theVaultRoundTripKeepsTheReplica() async throws {
        let phones = try await Self.phones()
        var vault = Vault()
        var state = phones.alex
        state.sharing = FamilySharingChoices(collections: [UUID()], meals: true)
        state.lastOffline = Self.now
        vault.family = state
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        let family = try #require(back.family)
        #expect(family.sharing == state.sharing && family.lastOffline == Self.now)
        #expect(family.replica?.deviceID == state.replica?.deviceID && family.replica?.publicKey == state.replica?.publicKey)
        #expect(family.replica?.memberID == state.replica?.memberID)
        #expect(family.phase == .member)
        #expect(family.replica?.members.map(\.name) == ["Alex", "Sam", "Ella", "Noah"])
        #expect(family.replica?.epoch == phones.alex.replica?.epoch)
        #expect(family.zone == FamilyZone(zoneName: "Family", ownerName: "sam-owner"))
        #expect(family.lastSynced == Self.now)
        #expect(!family.isOrganiser && phones.sam.isOrganiser)
        // Still in the family after the round trip: it syncs on as before.
        var again = phones
        again.alex = family
        await again.syncAlex()
        #expect(again.alex.phase == .member)
    }

    @Test func anOlderOrDamagedStateKeepsWhatItCan() throws {
        // As the lead's first commit wrote it: a replica and choices, nothing else.
        let older = #"{"sharing":{"meals":true}}"#
        let decoded = try JSONDecoder().decode(FamilyState.self, from: Data(older.utf8))
        #expect(decoded.sharing.meals)
        #expect(decoded.replica == nil && decoded.zone == nil && decoded.lastOffline == nil)
        // A part this build can't read is dropped, and the rest kept.
        let damaged = #"{"sharing":{"collections":[]},"zone":{"zoneName":7},"lastOffline":"soon"}"#
        let kept = try JSONDecoder().decode(FamilyState.self, from: Data(damaged.utf8))
        #expect(kept.zone == nil && kept.lastOffline == nil && kept.sharing == .none)
    }

    @Test func startingAndJoiningMakeTheRightPhones() throws {
        let sam = try FamilyState.organiser(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone", now: Self.now)
        #expect(sam.isOrganiser && sam.phase == .member && sam.zone == nil)
        #expect(sam.replica?.me?.name == "Sam")
        let alex = FamilyState.member(memberName: "Alex", deviceName: "Alex's iPhone", accountReference: "alex",
                                      zone: FamilyZone(zoneName: "Family", ownerName: "sam-owner"))
        #expect(!alex.isOrganiser && alex.phase == .joining)
        // No code until it has read the family's keys.
        #expect(alex.safetyCode == nil)
        #expect(alex.pendingJoins.isEmpty && alex.endedNotice == nil)
    }

    // MARK: Off in the build

    @Test func offInTheBuildMeansNoTransport() {
        #expect(MultiDevice.inThisBuild == false)
        // Even with Family switched on and every grant given, nothing may reach iCloud.
        #expect(FamilyState.mayUseICloud(policy: Self.generousPolicy()) == false)
        #expect(FamilyState.mayUseICloud(policy: Vault.fresh.policy) == false)
        #expect(Vault.fresh.family == nil)
    }

    // MARK: Only me

    @Test func anOnlyMeItemIsNeverInAnOutbox() async throws {
        var phones = try await Self.phones()
        let sam = try #require(phones.sam.replica?.memberID)
        let alex = try #require(phones.alex.replica?.memberID)
        var onlyMe = OnlyMe()

        // Marked before it is shared: the gate refuses it.
        let present = SharedFact(text: "Lego Orchid for Alex's birthday", sharedBy: sam)
        onlyMe.set(OnlyMeMark(kind: .fact, itemID: present.id.uuidString, hiddenFrom: alex))
        #expect(throws: FamilyReplicaError.refused("This is marked Only me, so it stays on this phone.")) {
            try phones.sam.replica?.share(.fact(present), marks: FamilyOnlyMe(onlyMe))
        }

        // Shared, then marked before the sync: dropped, and nothing about it is sent.
        let surprise = SharedFact(text: "Surprise party at the Orchid Cafe", sharedBy: sam)
        try phones.sam.replica?.share(.fact(surprise))
        onlyMe.set(OnlyMeMark(kind: .fact, itemID: surprise.id.uuidString))
        await phones.syncSam(FamilyOnlyMe(onlyMe))
        #expect(await phones.cloud.records[FamilyItem.fact(surprise).recordName] == nil)
        #expect(try phones.sam.replica?.outgoingItems().isEmpty == true)

        // Shared and synced, then marked: taken back from Alex, without its words.
        let swim = SharedFact(text: "Ella's swimming kit is in the blue bag", sharedBy: sam)
        try phones.sam.replica?.share(.fact(swim))
        await phones.syncSam(FamilyOnlyMe(onlyMe))
        await phones.syncAlex()
        #expect(phones.alex.replica?.facts.map(\.text) == ["Ella's swimming kit is in the blue bag"])
        onlyMe.set(OnlyMeMark(kind: .fact, itemID: swim.id.uuidString))
        await phones.syncSam(FamilyOnlyMe(onlyMe))
        await phones.syncAlex()
        #expect(phones.alex.replica?.facts.isEmpty == true)
        let opened = try await Self.openedRecords(phones.cloud, with: phones.sam)
        let gone = try #require(opened[FamilyItem.fact(swim).recordName])
        #expect(gone.deleted)
        #expect(gone.item == .fact(SharedFact(id: swim.id, text: "Taken back", sharedBy: sam)))

        // A chore whose reminder is in an Only me list.
        let privateList = OnlyMe(calendars: ["LIST-PRIVATE"])
        let reminder = FamilyReminder(id: "r1", title: "Wrap the present", listID: "LIST-PRIVATE", listTitle: "Private", externalID: "CHORE-PRIVATE")
        let marks = FamilyOnlyMe(privateList, reminders: [reminder])
        #expect(marks.privateReminders == ["CHORE-PRIVATE"])
        try phones.sam.replica?.share(.chore(ChoreAssignment(reminderExternalID: "CHORE-PRIVATE", memberID: sam)))
        await phones.syncSam(marks)
        #expect(await phones.cloud.records[FamilyItem.chore(ChoreAssignment(reminderExternalID: "CHORE-PRIVATE", memberID: sam)).recordName] == nil)

        // Nothing readable reached iCloud at any point.
        for payload in await phones.cloud.payloads {
            let text = String(decoding: payload, as: UTF8.self)
            for word in ["Orchid", "Surprise", "swimming", "present", "CHORE-PRIVATE"] { #expect(!text.contains(word), "\(word)") }
        }
    }

    @Test func aMarkedItemIsLeftOutOfAChildsCollection() throws {
        let alex = UUID()
        let lego = SharedCollection.Item(id: UUID(), name: "Lego Orchid", state: .want)
        let cards = SharedCollection.Item(id: UUID(), name: "Football cards", state: .have)
        let collection = SharedCollection(id: UUID(), childID: UUID(), name: "Ella's wishes", items: [lego, cards])
        var onlyMe = OnlyMe()
        onlyMe.set(OnlyMeMark(kind: .listItem, itemID: lego.id.uuidString, hiddenFrom: alex))
        let marks = FamilyOnlyMe(onlyMe)
        #expect(marks.hides(.collection(collection), from: alex))
        #expect(!marks.hides(.collection(collection), from: UUID()))
        let stripped = marks.stripped(collection, from: [alex])
        #expect(stripped.items == [cards])
        #expect(!marks.hides(.collection(stripped), from: alex))
    }

    // MARK: Requests

    @Test func aRequestFromAlexNeverRunsWithoutATap() async throws {
        var phones = try await Self.phones()
        let sam = try #require(phones.sam.replica?.memberID)
        let alex = try #require(phones.alex.replica?.memberID)
        let request = FamilyRequest(from: alex, to: sam, tool: "reminders.create", arguments: ["title": "Buy Ella's swimming cap"],
                                    createdAt: Self.now, forMember: phones.ella.id)
        try phones.alex.replica?.share(.request(request))
        await phones.syncAlex()
        await phones.syncSam()

        // Every grant at its most generous, "Allow and tell me" for cloud brains too: it still waits.
        let policy = Self.generousPolicy()
        let waiting = phones.sam.waitingRequests(policy: policy)
        #expect(waiting.map(\.id) == [request.id])
        #expect(waiting.first?.decision == .needsConfirmation)
        #expect(waiting.first?.fromName == "Alex" && waiting.first?.forName == "Ella")
        #expect(ActionValidator.decide(request.proposedAction, policy: policy, from: .family) == .needsConfirmation)
        // Only the tap gets the action, and only while Family is on and the grant allows it.
        #expect(phones.sam.actionToConfirm(request.id, policy: policy) == request.proposedAction)
        #expect(phones.sam.actionToConfirm(request.id, policy: Vault.fresh.policy) == nil)
        var noReminders = policy
        noReminders.set(.off, for: .reminders)
        #expect(phones.sam.actionToConfirm(request.id, policy: noReminders) == nil)
        // Alex's own phone has nothing to confirm.
        #expect(phones.alex.waitingRequests(policy: policy).isEmpty)
        #expect(phones.alex.actionToConfirm(request.id, policy: policy) == nil)

        // A request for anything but adding, planted in iCloud behind both phones' backs, never arrives.
        let key = try #require(phones.alex.replica?.currentKey)
        let planted = FamilyRequest(from: alex, to: sam, tool: "calendar.delete", arguments: ["eventID": "E1"], createdAt: Self.now)
        let record = FamilyRecord(item: .request(planted), counter: 1, deviceID: UUID(), author: alex, at: Self.now)
        // `encoded()` refuses it, so seal the bytes by hand as a tampered phone would.
        let bytes = try JSONSerialization.data(withJSONObject: [
            "v": 1, "kind": "request", "counter": 1, "device": record.deviceID.uuidString, "deleted": false,
            "request": ["id": planted.id.uuidString, "from": alex.uuidString, "to": sam.uuidString, "tool": "calendar.delete",
                        "arguments": ["eventID": "E1"], "createdAt": 1_800_000_000],
        ])
        let name = FamilyItem.request(planted).recordName
        await phones.cloud.plant(FamilyCloudRecord(name: name, type: .item,
                                                   payload: try key.seal(bytes, recordName: name, recordType: FamilyReplica.itemType)))
        await phones.syncSam()
        #expect(phones.sam.waitingRequests(policy: policy).map(\.id) == [request.id])

        // Sam taps Add: the answer goes back, and it waits no more.
        try phones.sam.replica?.answer(request.id, .accepted, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.replica?.answerState(for: request.id) == .accepted)
        #expect(phones.sam.waitingRequests(policy: policy).isEmpty)
        #expect(phones.sam.actionToConfirm(request.id, policy: policy) == nil)
    }

    // MARK: Leaving

    @Test func leavingAndStoppingEndOnEachPhoneWithTheirWords() async throws {
        var phones = try await Self.phones()
        _ = try await phones.alex.leave(over: phones.alexClient, now: Self.now)
        #expect(phones.alex.endedNotice == FamilyRules.departure.notice)
        await phones.syncSam()
        #expect(phones.sam.replica?.adults.map(\.name) == ["Sam"])

        _ = try await phones.sam.leave(over: phones.samClient, now: Self.now)
        #expect(phones.sam.endedNotice == FamilyRules.stoppedNotice)
        #expect(await phones.cloud.stopped)
    }

    @Test func aSyncWithNoConnectionSaysSoAndLosesNothing() async throws {
        var phones = try await Self.phones()
        let sam = try #require(phones.sam.replica?.memberID)
        try phones.sam.replica?.share(.fact(SharedFact(text: "Bins go out on Thursday", sharedBy: sam)))
        await phones.cloud.setOffline("sam", true)
        await phones.syncSam()
        #expect(phones.sam.lastOffline == Self.now)
        #expect(phones.sam.replica?.waitingToSend == 1)
        await phones.cloud.setOffline("sam", false)
        await phones.syncSam()
        #expect(phones.sam.lastOffline == nil)
        #expect(phones.sam.replica?.waitingToSend == 0)
    }
}
