import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 5.4 to 5.7: family joining, with two fake adult phones, two children and a fake iCloud.
/// Invented family: Sam (organiser) and Alex, with Ella and Noah.
@Suite("Family joining")
struct FamilyJoiningTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let chore = "CHORE-EXTERNAL-1"

    struct Family {
        let cloud: FakeICloud
        var sam: FakePhone
        var alex: FakePhone
        var ella: FamilyMember
        var noah: FamilyMember
    }

    /// Sam makes the family and adds the children; Alex accepts the invite, both compare the code,
    /// and Sam's phone approves.
    static func family() async throws -> Family {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone",
                                                             accountReference: "sam", now: now),
                            client: cloud.client("sam"))
        let ella = try sam.replica.addChild(name: "Ella", colour: .pink, now: now)
        let noah = try sam.replica.addChild(name: "Noah", colour: .green, now: now)
        await sam.sync()

        await cloud.accept("alex")
        var alex = FakePhone(replica: FamilyReplica.joining(memberName: "Alex", deviceName: "Alex's iPhone", accountReference: "alex"),
                             client: cloud.client("alex"))
        await alex.sync()
        try alex.replica.requestToJoin()
        await alex.sync()
        await sam.sync()

        let join = try #require(sam.replica.pendingJoins.first)
        #expect(join.title == "Alex's iPhone wants to join")
        let samCode = try #require(sam.replica.safetyCode(for: join))
        let alexCode = try #require(alex.replica.safetyCode)
        #expect(samCode == alexCode)
        let confirmed = alex.replica.confirmSafetyCode(alexCode)
        #expect(confirmed)
        try sam.replica.approve(join, as: .newAdult(.blue), codeCompared: true, now: now)
        await sam.sync()
        await alex.sync()
        return Family(cloud: cloud, sam: sam, alex: alex, ella: ella, noah: noah)
    }

    func generousPolicy() -> AccessPolicy {
        var policy = AccessPolicy()
        for connector in ConnectorID.allCases {
            var approvals: [String: Approval] = [:]
            for tool in ToolDescriptor.all where tool.connector == connector { approvals[tool.id] = .allowAndTell }
            policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: connector)
        }
        return policy
    }

    // MARK: Joining

    @Test func bothPhonesShowTheSameCodeAndTheNewPhoneJoins() async throws {
        let family = try await Self.family()
        #expect(family.alex.replica.phase == .member)
        #expect(family.alex.replica.me?.name == "Alex")
        #expect(family.alex.replica.members.map(\.name) == ["Alex", "Sam", "Ella", "Noah"])
        #expect(family.alex.replica.members.map(\.name) == family.sam.replica.members.map(\.name))
        #expect(family.alex.replica.children.allSatisfy { $0.devices.isEmpty && $0.accountReference == nil })
        #expect(family.sam.replica.pendingJoins.isEmpty)
        #expect(await family.cloud.records["join.\(family.alex.replica.deviceID.uuidString)"] == nil)
    }

    @Test func theCodeIsFortyDigitsInEightGroups() async throws {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone"), client: cloud.client("sam"))
        await sam.sync()
        await cloud.accept("alex")
        var alex = FakePhone(replica: FamilyReplica.joining(memberName: "Alex", deviceName: "Alex's iPhone"), client: cloud.client("alex"))
        await alex.sync()
        let code = try #require(alex.replica.safetyCode)
        #expect(code.split(separator: " ").count == 8)
        #expect(code.filter(\.isNumber).count == 40)
    }

    @Test func aKeySlippedInChangesTheCodeAndIsNeverTrusted() async throws {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone"), client: cloud.client("sam"))
        await sam.sync()
        await cloud.accept("alex")
        // Someone who can write to the zone lists a key of their own.
        let intruder = FamilyDeviceKey()
        await cloud.plant(FamilyDeviceKeyRecord(deviceID: UUID(), publicKey: intruder.publicKey).cloudRecord)
        var alex = FakePhone(replica: FamilyReplica.joining(memberName: "Alex", deviceName: "Alex's iPhone"), client: cloud.client("alex"))
        await alex.sync()
        try alex.replica.requestToJoin()
        await alex.sync()
        await sam.sync()
        let join = try #require(sam.replica.pendingJoins.first)
        let samCode = try #require(sam.replica.safetyCode(for: join))
        #expect(alex.replica.safetyCode != samCode)
        // Alex types or taps Sam's code: it doesn't match the one on Alex's phone, so nothing is trusted.
        let confirmed = alex.replica.confirmSafetyCode(samCode)
        #expect(!confirmed)
        #expect(alex.replica.trusted.isEmpty)
    }

    @Test func aPhoneThatDidNotCompareTheCodeOpensNothing() async throws {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone"), client: cloud.client("sam"))
        await sam.sync()
        await cloud.accept("alex")
        var alex = FakePhone(replica: FamilyReplica.joining(memberName: "Alex", deviceName: "Alex's iPhone"), client: cloud.client("alex"))
        await alex.sync()
        try alex.replica.requestToJoin()
        await alex.sync()
        await sam.sync()
        let join = try #require(sam.replica.pendingJoins.first)
        #expect(throws: FamilyReplicaError.refused("Compare the safety code on both devices first.")) {
            try sam.replica.approve(join, as: .newAdult(.blue), codeCompared: false)
        }
        try sam.replica.approve(join, as: .newAdult(.blue), codeCompared: true)
        await sam.sync()
        await alex.sync()
        #expect(alex.replica.phase == .joining)
        #expect(alex.replica.members.isEmpty)
    }

    @Test func anyApprovedDeviceApprovesAnotherOfTheSameAdult() async throws {
        var family = try await Self.family()
        await family.cloud.accept("alex-ipad")
        var iPad = FakePhone(replica: FamilyReplica.joining(memberName: "Alex", deviceName: "Alex's iPad"), client: family.cloud.client("alex-ipad"))
        await iPad.sync()
        try iPad.replica.requestToJoin()
        await iPad.sync()
        await family.alex.sync()
        let join = try #require(family.alex.replica.pendingJoins.first)
        let ipadCode = try #require(family.alex.replica.safetyCode(for: join))
        let confirmed = iPad.replica.confirmSafetyCode(ipadCode)
        #expect(confirmed)
        let alexID = try #require(family.alex.replica.memberID)
        try family.alex.replica.approve(join, as: .deviceOf(alexID), codeCompared: true)
        await family.alex.sync()
        await iPad.sync()
        #expect(iPad.replica.phase == .member)
        #expect(iPad.replica.memberID == alexID)
        #expect(iPad.replica.me?.devices.count == 2)
        await family.sam.sync()
        #expect(family.sam.replica.adults.count == 2)
    }

    @Test func aChildCanNeverBeGivenADeviceOrAsked() async throws {
        var family = try await Self.family()
        await family.cloud.accept("tablet")
        var tablet = FakePhone(replica: FamilyReplica.joining(memberName: "Ella", deviceName: "Ella's iPad"), client: family.cloud.client("tablet"))
        await tablet.sync()
        try tablet.replica.requestToJoin()
        await tablet.sync()
        await family.sam.sync()
        let join = try #require(family.sam.replica.pendingJoins.first)
        #expect(throws: FamilyReplicaError.refused(FamilyRules.childrenHaveNoDevice)) {
            try family.sam.replica.approve(join, as: .deviceOf(family.ella.id), codeCompared: true)
        }
        let request = FamilyRequest(from: try #require(family.sam.replica.memberID), to: family.ella.id, tool: "reminders.create",
                                    arguments: ["title": "Pack swimming kit"], createdAt: Self.now)
        #expect(throws: FamilyReplicaError.refused("Only an adult can be asked. It can be for a child.")) {
            try family.sam.replica.share(.request(request))
        }
        var withDevice = family.ella
        withDevice.devices = [FamilyDevice(name: "Ella's iPad", publicKey: FamilyDeviceKey().publicKey)]
        #expect(throws: (any Error).self) { try family.sam.replica.share(.member(withDevice)) }
    }

    // MARK: What is shared

    @Test func everySharedKindReachesTheOtherPhoneWithWhoSharedIt() async throws {
        var family = try await Self.family()
        let sam = try #require(family.sam.replica.memberID)
        let collection = ItemCollection(name: "Lego Botanical", owner: "Ella", items: [
            CollectionItem(name: "Orchid", state: .want),
            CollectionItem(name: "Bonsai", state: .have),
            CollectionItem(name: "Succulents", state: .missing, bought: BoughtMark(on: Self.now, occasion: "Birthday"))
        ])
        let choices = FamilySharingChoices(collections: [collection.id])
        let items: [FamilyItem] = [
            .personTag(SharedPersonTag(memberID: family.ella.id, collection: .calendar, title: "Ella", account: "iCloud")),
            .chore(ChoreAssignment(reminderExternalID: Self.chore, memberID: family.noah.id)),
            .fact(SharedFact(text: "Swimming kit goes in on Tuesdays", sharedBy: sam)),
            .star(SharedStarAward(childID: family.noah.id, choreExternalID: Self.chore, day: "2027-01-14", stars: 1)),
            .collection(SharedCollection(collection, childID: family.ella.id)),
            .eventOwner(SharedEventOwner(eventExternalID: "EVENT-EXTERNAL-1", memberID: family.noah.id))
        ]
        for item in items { try family.sam.replica.share(item, choices: choices, now: Self.now) }
        await family.sam.sync()
        await family.alex.sync()
        let alex = family.alex.replica
        #expect(alex.personTags.count == 1 && alex.chores.count == 1 && alex.facts.count == 1)
        #expect(alex.stars.count == 1 && alex.collections.count == 1 && alex.eventOwners.count == 1)
        for item in items {
            let provenance = try #require(alex.provenance(of: item))
            #expect(provenance.name == "Sam")
            #expect(provenance.at == Self.now)
        }
        #expect(family.sam.replica.provenance(of: items[0])?.name == "You")
        #expect(alex.lastSynced == Self.now)
    }

    @Test func aCollectionIsSharedOnlyWhenSwitchedOnAndNeverWithBought() async throws {
        var family = try await Self.family()
        let collection = ItemCollection(name: "Pokémon cards", owner: "Ella", items: [
            CollectionItem(name: "Pikachu", state: .want, bought: BoughtMark(on: Self.now, occasion: "Christmas"))
        ])
        let shared = SharedCollection(collection, childID: family.ella.id)
        #expect(throws: FamilyReplicaError.refused("Sharing is off for this collection. Switch it on in Collections first.")) {
            try family.sam.replica.share(.collection(shared))
        }
        // Only a child's.
        let samID = try #require(family.sam.replica.memberID)
        #expect(throws: FamilyReplicaError.self) {
            try family.sam.replica.share(.collection(SharedCollection(collection, childID: samID)),
                                         choices: FamilySharingChoices(collections: [collection.id]))
        }
        let json = String(decoding: try FamilyRecord(item: .collection(shared), counter: 1, deviceID: UUID()).encoded(), as: UTF8.self)
        #expect(!json.contains("bought") && !json.contains("Christmas"))

        // Alex's own "Bought" mark stays on Alex's phone when Sam's copy comes in.
        try family.sam.replica.share(.collection(shared), choices: FamilySharingChoices(collections: [collection.id]))
        await family.sam.sync()
        await family.alex.sync()
        var alexBook = CollectionBook()
        let received = try #require(family.alex.replica.collections.first)
        alexBook.receive(received, owner: "Ella", profileID: nil)
        alexBook.collections[0].items[0].bought = BoughtMark(on: Self.now, occasion: "Birthday")
        alexBook.receive(received, owner: "Ella", profileID: nil)
        #expect(alexBook.collections[0].items[0].bought?.occasion == "Birthday")
        #expect(alexBook.collections[0].items[0].state == .want)
    }

    @Test func aChoreTickedOnBothPhonesEarnsOneStar() async throws {
        var family = try await Self.family()
        await family.cloud.setOffline("sam", true)
        await family.cloud.setOffline("alex", true)
        let star = SharedStarAward(childID: family.noah.id, choreExternalID: Self.chore, day: "2027-01-14", stars: 1)
        try family.sam.replica.share(.star(star))
        try family.alex.replica.share(.star(star))
        // Each phone gave its own star locally as it was ticked.
        var samBook = StarBook(on: true, people: ["Noah"])
        var alexBook = StarBook(on: true, people: ["Noah"])
        samBook.receive(person: "Noah", choreID: "local-sam", day: "2027-01-14", stars: 1)
        alexBook.receive(person: "Noah", choreID: "local-alex", day: "2027-01-14", stars: 1)
        #expect(await family.sam.sync().offline)
        await family.cloud.setOffline("sam", false)
        await family.cloud.setOffline("alex", false)
        await family.sam.sync()
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.stars == [star])
        #expect(family.alex.replica.stars == [star])
        // Taking in the family's star where the chore already earned one that day adds nothing.
        let again = alexBook.receive(person: "Noah", choreID: "local-alex", day: "2027-01-14", stars: 1)
        #expect(again == nil)
        #expect(alexBook.total(for: "Noah") == 1)
        #expect(samBook.total(for: "Noah") == 1)
    }

    @Test func offlineChangesOnBothPhonesEndUpTheSame() async throws {
        var family = try await Self.family()
        let sam = try #require(family.sam.replica.memberID)
        let alex = try #require(family.alex.replica.memberID)
        let fact = SharedFact(text: "Bins go out on Thursday", sharedBy: sam)
        try family.sam.replica.share(.fact(fact))
        try family.sam.replica.share(.chore(ChoreAssignment(reminderExternalID: Self.chore, memberID: family.ella.id)))
        await family.sam.sync()
        await family.alex.sync()

        await family.cloud.setOffline("sam", true)
        await family.cloud.setOffline("alex", true)
        // The same chore given to different people, a fact deleted on one phone and changed on the other,
        // and a new fact on each.
        try family.sam.replica.share(.chore(ChoreAssignment(reminderExternalID: Self.chore, memberID: family.noah.id)))
        try family.alex.replica.share(.chore(ChoreAssignment(reminderExternalID: Self.chore, memberID: alex)))
        try family.sam.replica.unshare(.fact(fact))
        try family.alex.replica.share(.fact(SharedFact(id: fact.id, text: "Bins go out on Wednesday", sharedBy: alex)))
        try family.sam.replica.share(.fact(SharedFact(text: "Piano is at 5", sharedBy: sam)))
        try family.alex.replica.share(.fact(SharedFact(text: "Football boots are in the car", sharedBy: alex)))
        #expect(family.sam.replica.waitingToSend == 3)

        await family.cloud.setOffline("sam", false)
        await family.cloud.setOffline("alex", false)
        await family.alex.sync()
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.chores == family.alex.replica.chores)
        #expect(family.sam.replica.chores.count == 1)
        #expect(family.sam.replica.facts == family.alex.replica.facts)
        #expect(family.sam.replica.facts.map(\.text) == ["Football boots are in the car", "Piano is at 5"])
        #expect(family.sam.replica.waitingToSend == 0 && family.alex.replica.waitingToSend == 0)
    }

    @Test func aChoreGivenAgainAfterItWasTakenAwayComesBack() async throws {
        var family = try await Self.family()
        let chore = ChoreAssignment(reminderExternalID: Self.chore, memberID: family.ella.id)
        try family.sam.replica.share(.chore(chore))
        await family.sam.sync()
        try family.sam.replica.unshare(.chore(chore))
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.alex.replica.chores.isEmpty)
        try family.alex.replica.share(.chore(ChoreAssignment(reminderExternalID: Self.chore, memberID: family.noah.id)))
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.chores.map(\.memberID) == [family.noah.id])
    }

    // MARK: Please add this

    @Test func aRequestWaitsForATapWhateverTheGrants() async throws {
        var family = try await Self.family()
        let sam = try #require(family.sam.replica.memberID)
        let alex = try #require(family.alex.replica.memberID)
        let request = FamilyRequest(from: sam, to: alex, tool: "calendar.create",
                                    arguments: ["title": "Swimming", "start": "2027-01-14T17:00"], createdAt: Self.now, forMember: family.ella.id)
        try family.sam.replica.share(.request(request))
        await family.sam.sync()
        await family.alex.sync()
        let waiting = family.alex.replica.waitingRequests(policy: generousPolicy())
        #expect(waiting.count == 1)
        #expect(waiting.first?.decision == .needsConfirmation)
        #expect(waiting.first?.fromName == "Sam")
        #expect(waiting.first?.forName == "Ella")
        #expect(family.alex.replica.waitingRequests(policy: Vault.fresh.policy).first?.decision == .denied("Family is off"))
        // Nothing waits on Sam's phone, and Sam can't answer for Alex.
        #expect(family.sam.replica.waitingRequests(policy: generousPolicy()).isEmpty)
        #expect(throws: FamilyReplicaError.self) { try family.sam.replica.answer(request.id, .accepted) }

        try family.alex.replica.answer(request.id, .accepted)
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.answerState(for: request.id) == .accepted)
        #expect(family.alex.replica.waitingRequests(policy: generousPolicy()).isEmpty)
        #expect(throws: FamilyReplicaError.refused("This request has already been answered.")) {
            try family.alex.replica.answer(request.id, .declined)
        }
    }

    // MARK: Never shared

    struct HiddenFacts: FamilyPrivateMarks {
        let ids: Set<UUID>
        let from: UUID?
        func hides(_ item: FamilyItem, from adult: UUID) -> Bool {
            guard case .fact(let fact) = item, ids.contains(fact.id) else { return false }
            return from == nil || from == adult
        }
    }

    @Test func whatIsNeverSharedStaysOnThePhone() async throws {
        var family = try await Self.family()
        let sam = try #require(family.sam.replica.memberID)
        let alex = try #require(family.alex.replica.memberID)
        func refused(_ text: String, learnedFrom: LearningSource? = nil, marks: any FamilyPrivateMarks = NoPrivateMarks()) -> Bool {
            let fact = SharedFact(text: text, sharedBy: sam)
            return (try? family.sam.replica.share(.fact(fact), marks: marks, learnedFrom: learnedFrom)) == nil
        }
        #expect(refused("Ella is allergic to peanuts"))
        #expect(refused("Noah's asthma inhaler is in the drawer"))
        #expect(refused("Parents' evening moved to Thursday", learnedFrom: .email))
        let present = SharedFact(text: "Lego Orchid for Alex's birthday", sharedBy: sam)
        #expect((try? family.sam.replica.share(.fact(present), marks: HiddenFacts(ids: [present.id], from: nil))) == nil)
        #expect((try? family.sam.replica.share(.fact(present), marks: HiddenFacts(ids: [present.id], from: alex))) == nil)
        for content: FamilyRules.Content in [.profile, .allergies, .age, .health, .personalMemory, .giftIdeas, .collectionBought, .fromEmail, .onlyMe] {
            #expect(FamilyRules.mayShare(content, by: .user) != .allowed, "\(content)")
        }
        await family.sam.sync()
        // Nothing of those reached the zone, and nothing is readable there.
        for payload in await family.cloud.payloads {
            let text = String(decoding: payload, as: UTF8.self)
            for word in ["peanut", "asthma", "Parents", "Orchid", "Ella", "Noah", "Sam", "Alex"] { #expect(!text.contains(word), "\(word)") }
        }
        #expect(!refused("Swimming kit goes in on Tuesdays"))
    }

    @Test func aMemberRecordHoldsNoProfile() throws {
        let child = FamilyMember(name: "Ella", colour: .pink, role: .child)
        let json = String(decoding: try FamilyRecord(item: .member(child), counter: 1, deviceID: UUID()).encoded(), as: UTF8.self)
        for word in ["allerg", "birth", "age", "likes", "notes", "food"] { #expect(!json.lowercased().contains(word), "\(word)") }
    }

    // MARK: People on the phone

    @Test func membersAreMatchedToPeopleAlreadyOnThePhoneNeverASecondElla() async throws {
        let family = try await Self.family()
        var book = ProfileBook()
        let me = try book.addProfile(named: "Me")
        book.owner = me.id
        let ella = try book.addProfile(named: "Ella", stage: .child)
        let suggestions = FamilyMatch.suggestions(members: family.alex.replica.members, profiles: book, me: family.alex.replica.memberID)
        let byName = Dictionary(suggestions.map { ($0.member.name, $0.proposal) }, uniquingKeysWith: { first, _ in first })
        #expect(byName["Alex"] == .same(me.id))
        #expect(byName["Ella"] == .same(ella.id))
        #expect(byName["Noah"] == .add)
        #expect(byName["Sam"] == .add)
        // Nothing is linked until the user says yes, and Ella can't be added twice.
        #expect(book.people.allSatisfy { $0.memberID == nil })
        #expect(throws: ProfileError.self) { try FamilyMatch.add(family.ella, to: &book) }
        try FamilyMatch.link(family.ella, to: ella.id, in: &book)
        try FamilyMatch.add(family.noah, to: &book)
        #expect(book.people.filter { $0.name == "Ella" }.count == 1)
        #expect(FamilyMatch.suggestions(members: family.alex.replica.members, profiles: book, me: nil)
            .first { $0.member.name == "Ella" }?.proposal == .linked(ella.id))
    }

    /// The other adult's phone: one list with one yes, and only a name that could be two people asked about by itself.
    @Test func theOtherAdultSaysYesOnceForTheWholeList() async throws {
        let family = try await Self.family()
        let members = family.alex.replica.members, me = family.alex.replica.memberID
        var book = ProfileBook()
        book.ensureOwner()
        // Made from a calendar's name, so nobody has said she is a child.
        let ella = try book.addProfile(named: "Ella")
        book.people[1].stageIsGuessed = true
        try book.addProfile(named: "Noah Reed", stage: .child)
        let asked = FamilyMatch.toAnswer(FamilyMatch.suggestions(members: members, profiles: book, me: me), profiles: book)
        #expect(Set(asked.together.map(\.member.name)) == ["Alex", "Ella", "Sam"])
        #expect(asked.singly.map(\.member.name) == ["Noah"])
        #expect(FamilyMatch.alike(family.noah, in: book).map(\.name) == ["Noah Reed"])
        try FamilyMatch.accept(asked.together, in: &book)
        #expect(book.profile(ella.id)?.memberID == family.ella.id && book.profile(ella.id)?.stage == .child && book.profile(ella.id)?.stageIsGuessed == nil)
        #expect(book.people.filter { $0.name == "Ella" }.count == 1 && book.people.contains { $0.name == "Sam" })
        let left = FamilyMatch.toAnswer(FamilyMatch.suggestions(members: members, profiles: book, me: me), profiles: book)
        #expect(left.together.isEmpty && left.singly.count == 1)
    }

    /// Children in People are offered by name, and nothing is asked about them after.
    @Test func childrenTickedInPeopleJoinLinked() async throws {
        let family = try await Self.family()
        var replica = family.sam.replica, book = ProfileBook()
        let juno = try book.addProfile(named: "Juno", stage: .child)
        let ella = try book.addProfile(named: "Ella", stage: .child)
        #expect(FamilyMatch.childrenToOffer(profiles: book, members: replica.members).map(\.id) == [juno.id])
        try FamilyMatch.addChildren([juno.id], from: &book, to: &replica)
        let member = try #require(replica.members.first { $0.name == "Juno" })
        #expect(member.role == .child && book.profile(juno.id)?.memberID == member.id)
        #expect(FamilyMatch.childrenToOffer(profiles: book, members: replica.members).isEmpty)
        // A colour nobody had.
        #expect(replica.members.filter { $0.colour == member.colour }.count == 1)
        // One typed is the person with that name here, or somebody new.
        try FamilyMatch.addChild(named: "Percy", to: &replica, book: &book)
        #expect(book.people.last?.name == "Percy" && book.people.last?.stage == .child && book.people.last?.memberID != nil)
        #expect(book.profile(ella.id)?.memberID == nil)
    }

    /// A child typed on the Family screen is joined only to a child, or to someone nobody has said is an adult.
    @Test func aChildTypedWithAnAdultsNameIsAskedAbout() async throws {
        let family = try await Self.family()
        var replica = family.sam.replica, book = ProfileBook()
        let robin = try book.addProfile(named: "Robin")
        let percy = try book.addProfile(named: "Percy")
        let juno = try book.addProfile(named: "Juno", stage: .child)
        let owner = try book.addProfile(named: "Ottilie", stage: .child)
        book.owner = owner.id
        let place = try #require(book.people.firstIndex { $0.id == percy.id })
        book.people[place].stageIsGuessed = true
        for name in ["Robin", "Percy", "Juno", "Ottilie"] { try FamilyMatch.addChild(named: name, to: &replica, book: &book) }
        // Nobody is joined to the adult, or to whoever this phone belongs to, and nobody is added beside them.
        #expect(book.profile(robin.id)?.memberID == nil && book.profile(robin.id)?.stage == .adult)
        #expect(book.profile(owner.id)?.memberID == nil && book.people.count == 4)
        // The other two are the children they were.
        #expect(book.profile(percy.id)?.memberID != nil && book.profile(percy.id)?.stage == .child)
        #expect(book.profile(percy.id)?.stageIsGuessed == nil && book.profile(juno.id)?.memberID != nil)
        // The list on this phone asks about the adult by itself, and not in the one yes for all.
        let suggestions = FamilyMatch.suggestions(members: replica.members, profiles: book, me: replica.memberID)
        let asked = FamilyMatch.toAnswer(suggestions, profiles: book)
        let singly = asked.singly.map(\.member.name), together = asked.together.map(\.member.name)
        #expect(singly.contains("Robin") && !together.contains("Robin"))
        #expect((singly + together).contains("Ottilie"))
    }

    @Test func theSecondAdultIsAskedForEachChildsAllergies() async throws {
        let family = try await Self.family()
        var book = ProfileBook()
        let ella = try book.addProfile(named: "Ella", stage: .child)
        try FamilyMatch.link(family.ella, to: ella.id, in: &book)
        let children = family.alex.replica.children
        #expect(FamilyAllergies.notes(children: children, profiles: book) == ["No allergies entered for Ella", "No allergies entered for Noah"])
        let noah = try FamilyMatch.add(family.noah, to: &book)
        try book.addTag("Peanuts", to: .allergies, for: ella.id)
        book.people[book.people.firstIndex { $0.id == noah.id }!].noKnownAllergies = true
        #expect(FamilyAllergies.notes(children: children, profiles: book).isEmpty)
    }

    // MARK: Versions

    @Test func anItemFromANewerVersionIsSkippedWithANoteAndKept() async throws {
        var family = try await Self.family()
        let key = try #require(family.sam.replica.currentKey)
        let newer = Data(#"{"v":2,"kind":"skill","counter":1,"device":"00000000-0000-0000-0000-000000000001","deleted":false}"#.utf8)
        let name = "skill.0001"
        await family.cloud.plant(FamilyCloudRecord(name: name, type: .item, payload: try key.seal(newer, recordName: name, recordType: "Item")))
        await family.alex.sync()
        #expect(family.alex.replica.updateNote == FamilySync.updateNote)
        #expect(family.alex.replica.members.count == 4)
        #expect(await family.cloud.records[name] != nil)

        // Changing the keys seals it again rather than leaving it behind.
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        let box = try #require(await family.cloud.records[name]?.record.payload)
        #expect(try FamilyKey.epoch(of: box) == 2)
        await family.alex.sync()
        #expect(family.alex.replica.epoch == 2)
        #expect(family.alex.replica.updateNote != nil)
        #expect(family.alex.replica.members.count == 4)
    }

    // MARK: Remove, leave and change keys

    @Test func removingAnAdultChangesTheKeysAndTheChildrenStay() async throws {
        var family = try await Self.family()
        let alex = try #require(family.alex.replica.memberID)
        #expect(throws: FamilyReplicaError.refused("Only the person who made the family can remove an adult.")) {
            try family.alex.replica.remove(try #require(family.sam.replica.memberID))
        }
        try family.sam.replica.remove(alex)
        await family.sam.sync()
        #expect(family.sam.replica.epoch == 2)
        #expect(family.sam.replica.children.count == 2)
        #expect(await !family.cloud.participants.contains("alex"))
        await family.alex.sync()
        // Alex's account came off the share first, so to Alex's phone the space has gone. It gets no new
        // key, and keeps what it had for 30 days (`FamilySpaceTests`).
        #expect(family.alex.replica.spaceGoneSince != nil)
        #expect(family.alex.replica.epoch == 1)
        // Nothing sealed from now on is in an epoch Alex ever had.
        try family.sam.replica.share(.fact(SharedFact(text: "New code for the gate", sharedBy: try #require(family.sam.replica.memberID))))
        await family.sam.sync()
        for record in await family.cloud.records.values.map(\.record) where record.type == .item {
            #expect(try FamilyKey.epoch(of: record.payload) == 2)
        }
    }

    @Test func anAdultLeavingMovesTheFamilyToANewKey() async throws {
        var family = try await Self.family()
        _ = try await FamilySync.leave(&family.alex.replica, over: family.alex.client)
        #expect(family.alex.replica.phase == .ended(FamilyRules.departure.notice))
        #expect(family.alex.replica.members.isEmpty)
        await family.sam.sync()
        #expect(family.sam.replica.epoch == 2)
        #expect(family.sam.replica.adults.map(\.name) == ["Sam"])
        #expect(family.sam.replica.children.map(\.name) == ["Ella", "Noah"])
        // No wrapped key for the new epoch names Alex's phone.
        let alexDevice = family.alex.replica.deviceID
        #expect(await family.cloud.records[FamilyReplica.wrappedKeyName(epoch: 2, device: alexDevice)] == nil)
    }

    @Test func removingAChildIsPlainAndTheyGoFromBothPhones() async throws {
        var family = try await Self.family()
        try family.alex.replica.remove(family.noah.id)
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.children.map(\.name) == ["Ella"])
        #expect(family.sam.replica.epoch == 1)
    }

    @Test func theOrganiserStoppingEndsItForEveryone() async throws {
        var family = try await Self.family()
        _ = try await FamilySync.leave(&family.sam.replica, over: family.sam.client)
        #expect(family.sam.replica.phase == .ended(FamilyRules.stoppedNotice))
        let report = await family.alex.sync()
        #expect(report.spaceGone)
        let later = Self.now.addingTimeInterval(31 * 86_400)
        #expect(await family.alex.sync(at: later).ended)
        #expect(family.alex.replica.members.isEmpty)
    }

    @Test func keysChangedOnBothPhonesAtOnceSettleOnOne() async throws {
        var family = try await Self.family()
        try family.sam.replica.changeKeys()
        try family.alex.replica.changeKeys()
        await family.sam.sync()
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.epoch == family.alex.replica.epoch)
        #expect((family.sam.replica.epoch ?? 0) >= 2)
        try family.alex.replica.share(.fact(SharedFact(text: "Dentist on Friday", sharedBy: try #require(family.alex.replica.memberID))))
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Dentist on Friday"])
    }

    @Test func whenTwoPhonesClaimTheSameNewKeyTheFirstClaimWins() async throws {
        var family = try await Self.family()
        // Both phones make epoch 2 from the same state, before either has sent anything.
        try family.sam.replica.rotate(excluding: [])
        try family.alex.replica.rotate(excluding: [])
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.alex.replica.epoch == 2)
        #expect(family.alex.replica.currentKey?.rawRepresentation == family.sam.replica.currentKey?.rawRepresentation)
        try family.alex.replica.share(.fact(SharedFact(text: "Dentist on Friday", sharedBy: try #require(family.alex.replica.memberID))))
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Dentist on Friday"])
        #expect(family.sam.replica.members.count == 4)
    }

    @Test func revivingAfterADeleteWinsButAnUnseenDeleteBeatsAnEdit() {
        let phone = UUID()
        let delete = FamilyMerge.Stamp(counter: 3, deviceID: phone, deleted: true)
        let blindEdit = FamilyMerge.Stamp(counter: 7, deviceID: phone)
        let revive = FamilyMerge.Stamp(counter: 4, deviceID: phone, revivedFrom: 3)
        let staleRevive = FamilyMerge.Stamp(counter: 4, deviceID: phone, revivedFrom: 2)
        #expect(FamilyMerge.resolve(local: blindEdit, server: delete) == .server)
        #expect(FamilyMerge.resolve(local: revive, server: delete) == .local)
        #expect(FamilyMerge.resolve(local: delete, server: revive) == .server)
        #expect(FamilyMerge.resolve(local: staleRevive, server: delete) == .server)
    }

    // MARK: Off by default, and the Sent log

    @Test func everySendIsInTheSentLogAsICloud() async throws {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone"), client: cloud.client("sam"))
        let report = await sam.sync()
        let line = try #require(report.sentLog(at: Self.now))
        #expect(line.host == "iCloud (CloudKit)")
        #expect(line.sources == [.family])
        #expect(line.bytesSent == report.bytesSent && line.bytesSent > 0)
        #expect(line.purpose.hasPrefix("Family: 1 sealed item"))
        // A sync with nothing to send writes no line.
        #expect(await sam.sync().sentLog(at: Self.now) == nil)
    }

    @Test func familyStaysOffOnAFreshInstall() {
        #expect(Vault.fresh.policy.grant(for: .family).access == .off)
        #expect(ConnectorManifest.manifest(for: .family).hosts.isEmpty)
    }

    @Test func aReplicaKeepsInTheVaultAndComesBackTheSame() async throws {
        let family = try await Self.family()
        let data = try JSONEncoder().encode(family.alex.replica)
        let back = try JSONDecoder().decode(FamilyReplica.self, from: data)
        #expect(back.members == family.alex.replica.members)
        #expect(back.epoch == family.alex.replica.epoch)
        #expect(back.phase == .member)
    }
}
