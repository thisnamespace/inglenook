import Foundation
import Testing
@testable import InglenookCore

/// Firsts and questions between two parents' phones, with a fake iCloud. Invented family: Sam and Alex, with Ella
/// and Noah (rule 7).
@Suite("Firsts, shared between the parents")
struct FamilyFirstsSharingTests {
    static let now = FamilyJoiningTests.now
    static let calendar = StickersTests.london
    static let today = "2027-01-15"

    struct Phone {
        var vault: Vault
        let client: FakeICloud.Client

        /// What `AppModel.syncFamily` does with them: share, sync, take in.
        mutating func sync(at date: Date = FamilyFirstsSharingTests.now) async {
            let people = FamilyAimPeople(vault.profiles), snapshot = vault.firsts
            var family = vault.family!
            family.shareFirsts(snapshot, people: people, now: date)
            await family.sync(over: client, marks: .none, now: date)
            family.receiveFirsts(into: &vault.firsts, sharedFrom: snapshot, people: people)
            vault.family = family
        }

        func id(_ name: String) -> UUID { vault.profiles.people.first { $0.name == name }!.id }

        @discardableResult
        mutating func keep(_ line: String, for child: String = "Ella", justMe: Bool = false) throws -> UUID {
            try vault.firsts.add(line, on: FamilyFirstsSharingTests.today, for: id(child), justMe: justMe, now: FamilyFirstsSharingTests.now,
                                 calendar: FamilyFirstsSharingTests.calendar).id
        }

        var lines: [String] { vault.firsts.firsts.map(\.line).sorted() }
        var questions: [String] { vault.firsts.questions.map(\.text).sorted() }
    }

    static func later(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    static func phones(sharing: Bool = true) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client) throws -> Phone {
            var vault = Vault.fresh
            vault.family = FamilyState(replica: replica)
            for member in replica.members { try FamilyMatch.add(member, to: &vault.profiles, now: now) }
            vault.family?.setSharingFirsts(sharing)
            return Phone(vault: vault, client: client)
        }
        return (try phone(joined.sam.replica, joined.sam.client), try phone(joined.alex.replica, joined.alex.client), joined.cloud)
    }

    static func settle(_ sam: inout Phone, _ alex: inout Phone) async {
        for _ in 0..<3 {
            await sam.sync()
            await alex.sync()
        }
    }

    static func sent(_ cloud: FakeICloud, _ phone: Phone) async throws -> [String: FamilyRecord] {
        try await FamilyWiringTests.openedRecords(cloud, with: phone.vault.family!).filter { $0.key.hasPrefix(SharedFirsts.prefix) }
    }

    @Test func whatOneParentKeepsTheOtherHas() async throws {
        var (sam, alex, _) = try await Self.phones()
        try sam.keep("Took her first steps")
        try alex.keep("Said duck", for: "Noah")
        try sam.vault.firsts.ask("Is she having enough naps?", to: .healthVisitor, about: sam.id("Ella"), now: Self.now)
        await Self.settle(&sam, &alex)
        #expect(sam.lines == ["Said duck", "Took her first steps"] && alex.lines == sam.lines && alex.questions == ["Is she having enough naps?"])
        // Each phone has its own profile for each child.
        let steps = try #require(alex.vault.firsts.firsts.first { $0.line == "Took her first steps" })
        #expect(steps.childID == alex.id("Ella") && steps.childID != sam.id("Ella") && steps.fromOther)
        #expect(sam.vault.firsts.firsts.first { $0.line == "Took her first steps" }?.fromOther == false)
        #expect(sam.vault.family?.replica?.waitingToSend == 0 && alex.vault.family?.replica?.waitingToSend == 0)
    }

    @Test func oneKeptToOneParentNeverGoes() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        try sam.keep("CANARY first", justMe: true)
        try sam.vault.firsts.ask("CANARY question", to: .healthVisitor, justMe: true, now: Self.now)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.firsts.isEmpty)
        let nothing = try await Self.sent(cloud, sam)
        #expect(nothing.isEmpty)
        // Marked so after it was shared, it goes from the other phone, and stays here.
        let id = try sam.keep("Slept through the night")
        await Self.settle(&sam, &alex)
        #expect(alex.lines == ["Slept through the night"])
        try sam.vault.firsts.change(id, line: "Slept through the night", words: "", on: Self.today, kind: .sleeping, for: sam.id("Ella"), justMe: true,
                                    now: Self.later(1), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.firsts.isEmpty && sam.lines.contains("Slept through the night"))
        // One the other parent wrote can't be.
        let theirs = try alex.keep("Waved")
        await Self.settle(&sam, &alex)
        try sam.vault.firsts.change(theirs, line: "Waved", words: "At the bus.", on: Self.today, kind: .playing, for: sam.id("Ella"), justMe: true,
                                    now: Self.later(2), calendar: Self.calendar)
        #expect(sam.vault.firsts.first(theirs)?.justMe == false)
    }

    @Test func theLaterChangeWinsAndADeleteGoesFromBoth() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.keep("Took her first steps")
        await Self.settle(&sam, &alex)
        try sam.vault.firsts.change(id, line: "Took two steps", words: "", on: Self.today, kind: .moving, for: sam.id("Ella"), justMe: false,
                                    now: Self.later(1), calendar: Self.calendar)
        try alex.vault.firsts.change(id, line: "Took three steps", words: "To Gran.", on: Self.today, kind: .moving, for: alex.id("Ella"), justMe: false,
                                     now: Self.later(2), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        #expect(sam.lines == ["Took three steps"] && alex.lines == sam.lines && sam.vault.firsts.first(id)?.words == "To Gran.")
        alex.vault.firsts.delete(id)
        await Self.settle(&sam, &alex)
        #expect(sam.vault.firsts.isEmpty && alex.vault.firsts.isEmpty)
    }

    /// Apple limits health information in iCloud, so a question for the doctor and a health detail stay where they are.
    @Test func aHealthDetailNeverGoesThroughICloud() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        try sam.vault.firsts.ask("CANARY for the doctor", to: .doctor, now: Self.now)
        try sam.vault.firsts.ask("Is her eczema CANARY?", to: .healthVisitor, now: Self.now)
        try sam.keep("CANARY ate egg with no allergy to it")
        let naps = try sam.vault.firsts.ask("How many naps?", to: .healthVisitor, now: Self.now)
        await Self.settle(&sam, &alex)
        #expect(alex.questions == ["How many naps?"] && alex.vault.firsts.firsts.isEmpty)
        // An answer with one stays on the phone it was typed on, and the other keeps the question.
        try sam.vault.firsts.change(naps.id, text: naps.text, to: .healthVisitor, about: nil, answer: "CANARY fewer with a fever", justMe: false, now: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.vault.firsts.question(naps.id)?.answer.isEmpty == true)
        alex.vault.firsts.tick(naps.id, asked: true, now: Self.later(5), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        let here = try #require(sam.vault.firsts.question(naps.id))
        #expect(here.isAsked && here.answer == "CANARY fewer with a fever", "A tick there doesn't lose the answer here")
        for (name, record) in try await Self.sent(cloud, sam) {
            #expect(!String(decoding: try record.encoded(), as: UTF8.self).contains("CANARY"), "\(name)")
        }
    }

    /// Taking a child out of People on one phone takes nothing from the other parent.
    @Test func aChildTakenOutOfPeopleHereIsntTakenFromTheOther() async throws {
        var (sam, alex, _) = try await Self.phones()
        try sam.keep("Took her first steps")
        await Self.settle(&sam, &alex)
        alex.vault.profiles.people.removeAll { $0.name == "Ella" }
        await Self.settle(&sam, &alex)
        #expect(sam.lines == ["Took her first steps"] && alex.lines == sam.lines)
    }

    @Test func offOnEitherPhoneNothingGoesOrComes() async throws {
        var (sam, alex, cloud) = try await Self.phones(sharing: false)
        try sam.keep("Took her first steps")
        await Self.settle(&sam, &alex)
        let nothing = try await Self.sent(cloud, sam)
        #expect(alex.vault.firsts.isEmpty && nothing.isEmpty)
        sam.vault.family?.setSharingFirsts(true)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.firsts.isEmpty)
        alex.vault.family?.setSharingFirsts(true)
        await Self.settle(&sam, &alex)
        #expect(alex.lines == ["Took her first steps"])
    }

    /// A copy from last week lacks what was added since, and nobody deleted that.
    @Test func restoringAnOlderCopyTakesNothingFromTheOtherPhone() async throws {
        var (sam, alex, _) = try await Self.phones()
        try sam.keep("Took her first steps")
        await Self.settle(&sam, &alex)
        let copy = sam.vault.forAnotherDevice()
        try sam.keep("Waved at the bus")
        await Self.settle(&sam, &alex)
        sam.vault = sam.vault.restoring(copy)
        #expect(sam.lines == ["Took her first steps"])
        await Self.settle(&sam, &alex)
        #expect(alex.lines == ["Took her first steps", "Waved at the bus"] && sam.lines == alex.lines)
    }

    /// Family itself can't be switched on in this build, whatever is chosen here, and a brain can never share one.
    @Test func itSitsBehindFamilysOwnSwitch() {
        #expect(!MultiDevice.inThisBuild && ConnectorManifest.manifest(for: .family).status == .planned)
        #expect(!FamilySharingChoices().firsts && !Vault.fresh.policy.allows(.read, on: .family))
        #expect(FamilyRules.mayShare(.childFirsts, by: .user) == .allowed && FamilyRules.mayShare(.childFirsts, by: .assistant) != .allowed)
    }

    @Test func onlyAboutAChild() async throws {
        let (sam, _, _) = try await Self.phones()
        let replica = try #require(sam.vault.family?.replica), me = try #require(replica.memberID)
        let first = SharedFirst(id: UUID(), childID: me, line: "Ran a marathon", day: Self.today, kind: .moving, words: "", at: Self.now)
        let decision = FamilyShareGate.check(.firsts(.first(first)), me: me, members: replica.members, choices: FamilySharingChoices(firsts: true))
        #expect(decision != .allowed)
    }

    @Test func aFamilySavedBeforeTheseStillOpens() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(FamilyState(sharing: FamilySharingChoices(aims: true)))) as? [String: Any])
        object["sharing"] = ["aims": true]
        let back = try JSONDecoder().decode(FamilyState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(back.sharing.aims && !back.sharing.firsts && back.firstsKnown == nil)
    }
}
