import Foundation
import Testing
@testable import InglenookCore

/// Stage 3: who comes off the family's iCloud share when an adult goes.
/// Invented family: Sam (organiser), Alex and Robin; Ottilie has only been invited.
@Suite("Family share")
struct FamilyShareTests {
    static let owner = FamilyParticipant(account: "sam", standing: .owner)
    static func joined(_ account: String) -> FamilyParticipant { FamilyParticipant(account: account, standing: .joined) }
    static func device(_ account: String?) -> FamilyDeviceAccount { FamilyDeviceAccount(id: UUID(), account: account) }

    // MARK: The decision

    @Test func onlyTheAccountThatWentComesOff() {
        let list = [Self.owner, Self.joined("alex"), Self.joined("robin"), FamilyParticipant(account: "ottilie", standing: .invited)]
        let off = FamilyShareRules.toTakeOff(list, staying: [Self.device("robin")], leaving: [Self.device("alex")], asking: [])
        #expect(off == ["alex"])
    }

    @Test func theOwnerNeverComesOff() {
        let list = [Self.owner, Self.joined("alex")]
        #expect(FamilyShareRules.toTakeOff(list, staying: [], leaving: [Self.device("sam"), Self.device("alex")], asking: []) == ["alex"])
        #expect(FamilyShareRules.toTakeOff(list, staying: [], leaving: [Self.device(nil)], asking: []) == ["alex"])
    }

    @Test func nobodyComesOffAListThatWasNotRead() {
        let leaving = [Self.device("alex"), Self.device(nil)]
        #expect(FamilyShareRules.toTakeOff([], staying: [], leaving: leaving, asking: []).isEmpty)
        #expect(FamilyShareRules.toTakeOff([Self.joined("alex")], staying: [], leaving: leaving, asking: []).isEmpty)
        #expect(FamilyShareRules.settled([], staying: [], leaving: leaving, takenOff: [], asking: []).isEmpty)
    }

    @Test func anAccountARemainingAdultUsesStays() {
        let list = [Self.owner, Self.joined("alex")]
        #expect(FamilyShareRules.toTakeOff(list, staying: [Self.device("alex")], leaving: [Self.device("alex")], asking: []).isEmpty)
    }

    @Test func someoneWaitingToBeLetInStays() {
        // Robin has asked, Percy has opened the invite and not asked, Ottilie hasn't opened it.
        let list = [Self.owner, Self.joined("alex"), Self.joined("robin"), Self.joined("percy"),
                    FamilyParticipant(account: "ottilie", standing: .invited)]
        #expect(FamilyShareRules.toTakeOff(list, staying: [], leaving: [Self.device("alex")], asking: ["robin"]) == ["alex"])
    }

    @Test func anUnknownAccountComesOffOnlyWhenItCanOnlyBeTheirs() {
        let list = [Self.owner, Self.joined("alex"), Self.joined("robin"), Self.joined("someone")]
        let gone = [Self.device(nil)]
        // Everyone who stays is known, and Robin is asking to join.
        #expect(FamilyShareRules.toTakeOff(list, staying: [Self.device("alex")], leaving: gone, asking: ["robin"]) == ["someone"])
        // It may be a remaining adult's: nobody comes off, and it is looked at again.
        let staying = [Self.device("alex"), Self.device(nil)]
        #expect(FamilyShareRules.toTakeOff(list, staying: staying, leaving: gone, asking: ["robin"]).isEmpty)
        #expect(FamilyShareRules.settled(list, staying: staying, leaving: gone, takenOff: [], asking: ["robin"]).isEmpty)
    }

    @Test func aDeviceIsMatchedToTheAccountICloudNamesAndOnlyIfItIsOnTheShare() {
        let list = [Self.owner, Self.joined("alex"), Self.joined("robin")]
        let alex = Self.device("alex"), stranger = Self.device("elsewhere"), unknown = Self.device(nil)
        #expect(FamilyShareRules.match([alex], known: [:], participants: list, asking: []) == [alex.id: "alex"])
        // Two accounts are left for a device iCloud's list doesn't explain: neither is guessed.
        #expect(FamilyShareRules.match([stranger], known: [:], participants: list, asking: []).isEmpty)
        // One left: it is theirs.
        #expect(FamilyShareRules.match([alex, unknown], known: [:], participants: list, asking: []) == [alex.id: "alex", unknown.id: "robin"])
        #expect(FamilyShareRules.match([alex, unknown], known: [:], participants: list, asking: ["robin"]) == [alex.id: "alex"])
    }

    // MARK: On the phones

    @Test func whatAPhoneSaysAboutItsOwnAccountDecidesNothing() async throws {
        var family = try await FamilyJoiningTests.family()
        // Robin's phone gives Alex's account as its own.
        let robin = try await ThirdAdult.joined(&family, stated: "alex")
        try family.sam.replica.remove(try #require(robin.replica.memberID))
        await family.sam.sync()
        #expect(await family.cloud.participants == ["alex"])
    }

    @Test func anInvitedAdultAndOneWaitingAreNotThrownOffByARemoval() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.invite("ottilie")
        var robin = try await ThirdAdult.asking(family)
        await family.sam.sync()
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        await family.sam.sync()
        #expect(await family.cloud.participants == ["robin"])
        #expect(await family.cloud.invited == ["ottilie"])
        // Robin can still be let in, with the new key.
        await robin.sync()
        try await ThirdAdult.letIn(&robin, by: &family.sam)
        await family.sam.sync()
        await robin.sync()
        #expect(robin.replica.epoch == 2)
        #expect(robin.replica.adults.map(\.name) == ["Robin", "Sam"])
    }

    @Test func anAdultSomeoneElseLetInComesOffTooWhenRemoved() async throws {
        var family = try await FamilyJoiningTests.family()
        var robin = try await ThirdAdult.asking(family)
        try await ThirdAdult.letIn(&robin, by: &family.alex)
        await family.alex.sync()
        await robin.sync()
        await family.sam.sync()
        try family.sam.replica.remove(try #require(robin.replica.memberID))
        await family.sam.sync()
        #expect(await family.cloud.participants == ["alex"])
        #expect(family.sam.replica.leavingShare.isEmpty)
    }

    @Test func aListWithoutItsOwnerRemovesNobodyAndIsTriedAgain() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.setShareWithoutOwner(true)
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        #expect(await family.sam.sync().offline)
        #expect(await family.cloud.participants == ["alex"])
        await family.cloud.setShareWithoutOwner(false)
        await family.sam.sync()
        #expect(await family.cloud.participants.isEmpty)
        #expect(family.sam.replica.epoch == 2)
    }

    @Test func aJoinRequestsAccountIsKeptOnlyFromICloud() async throws {
        var family = try await FamilyJoiningTests.family()
        let robin = try await ThirdAdult.joined(&family, stated: "alex")
        let member = try #require(family.sam.replica.adults.first { $0.name == "Robin" })
        #expect(member.devices.map(\.account) == ["robin"])
        #expect(member.accountReference == nil)
        #expect(family.sam.replica.accounts[robin.replica.deviceID] == "robin")
    }
}
