import Foundation
import Testing
@testable import InglenookCore

/// Family aims between two adults' phones, with a fake iCloud. Invented family: Sam and Alex, with Ella and
/// Noah (rule 7).
@Suite("Family aims, shared")
struct FamilyAimSharingTests {
    static let now = FamilyJoiningTests.now
    static let calendar = StickersTests.london
    /// `now` is Friday 15 January 2027.
    static let friday = "2027-01-15", saturday = "2027-01-16", sunday = "2027-01-17", monday = "2027-01-18"

    struct Phone {
        var vault: Vault
        let client: FakeICloud.Client

        /// What `AppModel.syncFamily` does with the aims: share, sync, take in.
        mutating func sync(at date: Date = FamilyAimSharingTests.now) async {
            let people = FamilyAimPeople(vault.profiles), snapshot = vault.aims
            var family = vault.family!
            family.shareAims(snapshot, people: people, marks: .none, now: date)
            await family.sync(over: client, marks: .none, now: date)
            family.receiveAims(into: &vault.aims, sharedFrom: snapshot, people: people)
            vault.family = family
        }

        func id(_ name: String) -> UUID { vault.profiles.people.first { $0.name == name }!.id }

        /// Ticked by hand on a day, on this phone.
        mutating func tick(_ aim: UUID, _ day: String) {
            vault.aims.tick(aim, on: day, now: FamilyAimSharingTests.later(9), calendar: FamilyAimSharingTests.calendar)
        }

        var days: [String] { vault.aims.aims.first?.days.sorted() ?? [] }
        var titles: [String] { vault.aims.aims.map(\.title).sorted() }
    }

    static func later(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }

    static func phones(sharing: Bool = true) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client) throws -> Phone {
            var vault = Vault.fresh
            vault.family = FamilyState(replica: replica)
            for member in replica.members { try FamilyMatch.add(member, to: &vault.profiles, now: now) }
            vault.family?.setSharingAims(sharing)
            return Phone(vault: vault, client: client)
        }
        return (try phone(joined.sam.replica, joined.sam.client), try phone(joined.alex.replica, joined.alex.client), joined.cloud)
    }

    /// Enough rounds for both to be the same.
    static func settle(_ sam: inout Phone, _ alex: inout Phone, at date: Date = now) async {
        for _ in 0..<3 {
            await sam.sync(at: date)
            await alex.sync(at: date)
        }
    }

    static func walks(on phone: inout Phone, times: Int = 5) throws -> UUID {
        try phone.vault.aims.add(title: "Family walks", people: phone.vault.profiles.people.map(\.id), times: times, ends: "2027-01-31",
                                 givesStars: true, now: now, calendar: calendar).id
    }

    // MARK: Counted once

    @Test func anAimReachesTheOtherPhoneWithItsOwnPeople() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        let there = try #require(alex.vault.aims.aim(id)), here = try #require(sam.vault.aims.aim(id))
        #expect(there.title == "Family walks" && there.times == 5 && there.ends == "2027-01-31" && there.givesStars && there.days == [Self.friday])
        // Each phone has its own profile for each person.
        #expect(there.people.count == 4 && Set(there.people).isDisjoint(with: here.people))
        #expect(AimWords.people(there, in: alex.vault.profiles) == AimWords.people(here, in: sam.vault.profiles))
        // What shows on a Board and what Health offers are each phone's own.
        #expect(!alex.vault.aims.onBoard && !alex.vault.aims.offersWorkouts)
    }

    /// Both apart: Friday and Saturday on one, Saturday and Sunday on the other.
    @Test(arguments: [true, false])
    func twoPhonesTickingOfflineEndTheSameCountedOnceEach(samFirst: Bool) async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        await Self.settle(&sam, &alex)
        sam.tick(id, Self.friday)
        sam.tick(id, Self.saturday)
        alex.tick(id, Self.saturday)
        alex.tick(id, Self.sunday)
        if !samFirst { await alex.sync() }
        await Self.settle(&sam, &alex)
        #expect(sam.days == [Self.friday, Self.saturday, Self.sunday] && alex.days == sam.days)
        #expect(sam.vault.aims.aim(id)?.total == 3)
        let records = try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).keys.filter { $0.hasPrefix("aim.done.") }
        #expect(records.count == 3, "Saturday is one record, whoever ticked it")
        // Settled: neither has anything more to send.
        #expect(sam.vault.family?.replica?.waitingToSend == 0 && alex.vault.family?.replica?.waitingToSend == 0)
    }

    /// Ticked by hand on Sam's phone and from a workout on Alex's, the same day.
    @Test func aWalkTickedByHandThereAndFoundInHealthHereCountsOnce() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        await Self.settle(&sam, &alex)
        sam.tick(id, Self.friday)
        alex.vault.aims.offersWorkouts = true
        let walk = PlanWorkout(start: Self.now.addingTimeInterval(-3_600), end: Self.now, kind: .walking)
        let offer = try #require(alex.vault.aims.offer(to: alex.id("Alex"), workouts: [walk], now: Self.now, calendar: Self.calendar))
        alex.tick(offer.aim, offer.day)
        await Self.settle(&sam, &alex)
        #expect(sam.days == [Self.friday] && alex.days == [Self.friday])
        // And once it has come from the other phone, it isn't offered here.
        #expect(sam.vault.aims.aim(id)?.total == 1)
        #expect(alex.vault.aims.offer(to: alex.id("Alex"), workouts: [walk], now: Self.now, calendar: Self.calendar) == nil)
    }

    @Test func bothTickingTheLastOneStillReachesTheSameTotal() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try Self.walks(on: &sam, times: 2)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        sam.tick(id, Self.saturday)
        alex.tick(id, Self.sunday)
        await Self.settle(&sam, &alex)
        for phone in [sam, alex] {
            let aim = try #require(phone.vault.aims.aim(id))
            #expect(aim.total == 2 && aim.isReached && AimWords.line(aim, today: Self.sunday, calendar: Self.calendar) == "All 2, together")
        }
    }

    // MARK: Changed and taken back

    @Test func aDayTakenBackGoesFromBothAndCanComeBack() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        alex.vault.aims.untick(id, on: Self.friday)
        await Self.settle(&sam, &alex)
        #expect(sam.days.isEmpty && alex.days.isEmpty)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        #expect(sam.days == [Self.friday] && alex.days == [Self.friday])
    }

    @Test func theLaterChangeWinsWhicheverPhoneSyncsFirst() async throws {
        for samFirst in [true, false] {
            var (sam, alex, _) = try await Self.phones()
            let id = try Self.walks(on: &sam)
            await Self.settle(&sam, &alex)
            let samsPeople = sam.vault.profiles.people.map(\.id), alexsPeople = alex.vault.profiles.people.map(\.id)
            try sam.vault.aims.change(id, title: "Walks in the woods", people: samsPeople, times: 6, ends: "2027-02-10", givesStars: false,
                                      now: Self.later(1), calendar: Self.calendar)
            try alex.vault.aims.change(id, title: "Beach walks", people: alexsPeople, times: 7, ends: "2027-02-20", givesStars: false,
                                       now: Self.later(2), calendar: Self.calendar)
            // Ticks made meanwhile are kept, whoever's change wins.
            sam.tick(id, Self.saturday)
            alex.tick(id, Self.sunday)
            if !samFirst { await alex.sync() }
            await Self.settle(&sam, &alex)
            #expect(sam.titles == ["Beach walks"] && alex.titles == ["Beach walks"], "Sam first: \(samFirst)")
            #expect(sam.vault.aims.aim(id)?.times == 7 && sam.days == [Self.saturday, Self.sunday] && alex.days == sam.days)
        }
    }

    @Test func aDeletedAimGoesFromBothWithItsDays() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        // Alex ticks a day of it while Sam deletes it.
        sam.vault.aims.delete(id)
        alex.tick(id, Self.saturday)
        await Self.settle(&sam, &alex)
        #expect(sam.vault.aims.aims.isEmpty && alex.vault.aims.aims.isEmpty)
        let left = try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).filter { $0.key.hasPrefix("aim.") && !$0.value.deleted }
        #expect(left.isEmpty)
    }

    @Test func someoneNotLinkedHereIsNotDroppedByAChangeHere() async throws {
        var (sam, alex, _) = try await Self.phones()
        alex.vault.profiles.people.removeAll { $0.name == "Noah" }
        let id = try Self.walks(on: &sam)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.aims.aim(id)?.people.count == 3)
        // Someone only Alex has, too: they stay on Alex's phone.
        let gran = FamilyProfile(name: "Gran")
        alex.vault.profiles.people.append(gran)
        let people = (alex.vault.aims.aim(id)?.people ?? []) + [gran.id]
        try alex.vault.aims.change(id, title: "Beach walks", people: people, times: 5, ends: "2027-01-31", givesStars: true, now: Self.later(1), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        #expect(sam.titles == ["Beach walks"] && sam.vault.aims.aim(id)?.people.count == 4)
        #expect(alex.vault.aims.aim(id)?.people.contains(gran.id) == true)
    }

    // MARK: What goes, and what never does

    @Test func whatGoesHoldsNoHealthFigureAndNoOnesPart() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try Self.walks(on: &sam)
        sam.vault.aims.offersWorkouts = true
        sam.tick(id, Self.friday)
        sam.vault.aims.pass(id, on: Self.saturday, now: Self.later(1), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        let records = try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).filter { $0.key.hasPrefix("aim.") }
        #expect(records.count == 2)
        for (name, record) in records {
            #expect(!name.contains(Self.friday))
            let json = String(decoding: try record.encoded(), as: UTF8.self)
            for word in ["Ella", "Noah", "orkout", "ealth", "passed", "onBoard", "minutes", "walking"] { #expect(!json.contains(word), "\(word)") }
            guard case .aims(.done(let day))? = record.item else { continue }
            #expect(Mirror(reflecting: day).children.compactMap { $0.label } == ["aimID", "day"])
        }
    }

    @Test func offOnEitherPhoneNothingGoesOrComes() async throws {
        var (sam, alex, cloud) = try await Self.phones(sharing: false)
        let id = try Self.walks(on: &sam)
        sam.tick(id, Self.friday)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.aims == .empty)
        let sent = try await FamilyWiringTests.openedRecords(cloud, with: sam.vault.family!).keys.filter { $0.hasPrefix("aim.") }
        #expect(sent.isEmpty)
        // On at Sam's only: it goes, and Alex's phone takes nothing in until Alex switches it on.
        sam.vault.family?.setSharingAims(true)
        await Self.settle(&sam, &alex)
        #expect(alex.vault.aims == .empty)
        alex.vault.family?.setSharingAims(true)
        await Self.settle(&sam, &alex)
        #expect(alex.titles == ["Family walks"] && alex.days == [Self.friday])
    }

    /// Family itself can't be switched on in a normal build, whatever is chosen for aims.
    @Test func itSitsBehindFamilysOwnSwitch() {
        #expect(ConnectorManifest.manifest(for: .family).status == .planned)
        #expect(!Vault.fresh.policy.allows(.read, on: .family))
        #expect(FamilyRules.mayShare(.familyAim, by: .user) == .allowed && FamilyRules.mayShare(.familyAim, by: .assistant) != .allowed)
    }

    @Test func theGateStillRefusesEveryHealthKind() async throws {
        let (sam, _, _) = try await Self.phones()
        let replica = try #require(sam.vault.family?.replica), me = try #require(replica.memberID)
        func check(_ title: String, choices: FamilySharingChoices = FamilySharingChoices(aims: true), members: [UUID]? = nil) -> FamilyRuleDecision {
            let aim = SharedAim(id: UUID(), title: title, memberIDs: members ?? [me], times: 5, starts: FamilyAimSharingTests.friday, ends: "2027-01-31", endedOn: nil,
                                givesStars: false, at: FamilyAimSharingTests.now)
            return FamilyShareGate.check(.aims(.aim(aim)), me: me, members: replica.members, choices: choices)
        }
        let health = FamilyRules.mayShare(.health, by: .user)
        #expect(health != .allowed)
        #expect(check("Family walks") == .allowed)
        // One that got past the form, such as from a changed file, is stopped here.
        for title in ["Lose weight", "Eat less", "Count calories", "Walk 10,000 steps a day", "Ella's asthma exercises", "Lower our blood pressure"] {
            #expect(check(title) == health, "\(title)")
        }
        #expect(check("Ella's allergy week") != .allowed)
        #expect(check("Family walks", choices: .none) != .allowed && check("Family walks", members: [UUID()]) != .allowed)
        for content in [FamilyRules.Content.health, .allergies, .profile, .age] { #expect(FamilyRules.mayShare(content, by: .user) != .allowed) }
    }

    @Test func onesTheGateRefusesStayWithTheirDays() async throws {
        var (sam, alex, _) = try await Self.phones()
        let bad = FamilyAim(title: "Eat less", people: [sam.id("Sam")], times: 5, starts: Self.friday, ends: "2027-01-31", at: Self.now, days: [Self.friday])
        sam.vault.aims.aims = [bad]
        await Self.settle(&sam, &alex)
        #expect(alex.vault.aims.aims.isEmpty && sam.vault.aims.aims == [bad])
        let written = sam.vault.family?.replica?.entries.keys.filter { $0.hasPrefix("aim.") } ?? []
        #expect(written.isEmpty)
    }

    @Test func aFamilySavedBeforeAimsStillOpens() throws {
        let state = FamilyState(sharing: FamilySharingChoices(meals: true))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        object["sharing"] = ["meals": true, "stickers": true, "collections": []]
        let back = try JSONDecoder().decode(FamilyState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(back.sharing.meals && back.sharing.stickers && !back.sharing.aims && back.aimsKnown == nil)
    }
}
