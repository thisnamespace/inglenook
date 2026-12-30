import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 5.1: what a family shares, its limits and versions. Invented family: Sam and Ella.
@Suite("Family model")
struct FamilyModelTests {
    static let sam = UUID(uuidString: "00000000-0000-0000-0000-00000000005A")!
    static let ella = UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!
    static let phone = UUID(uuidString: "00000000-0000-0000-0000-0000000000D1")!
    static let key = Data(repeating: 7, count: 32)

    static let member = FamilyMember(id: sam, name: "Sam", colour: .teal,
                                     devices: [FamilyDevice(id: phone, name: "Sam's iPhone", publicKey: key)])
    static let tag = SharedPersonTag(memberID: ella, collection: .calendar, title: "Ella", account: "iCloud")
    static let request = FamilyRequest(
        from: sam, to: ella,
        tool: "calendar.create", arguments: ["title": "Parents' evening", "start": "2027-01-14T18:00"],
        createdAt: Date(timeIntervalSince1970: 1_800_000_000))

    static let items: [FamilyItem] = [
        .member(member),
        .personTag(tag),
        .chore(ChoreAssignment(reminderExternalID: "5E1B7C2A-EXTERNAL", memberID: ella)),
        .fact(SharedFact(text: "Swimming kit goes in on Tuesdays", sharedBy: sam)),
        .request(request),
        .answer(FamilyRequestAnswer(requestID: request.id, state: .accepted, by: ella)),
        .star(SharedStarAward(childID: ella, choreExternalID: "5E1B7C2A-EXTERNAL", day: "2027-01-14", stars: 2)),
        .collection(SharedCollection(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C0")!, childID: ella, name: "Lego Botanical",
                                     items: [.init(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!, name: "Orchid", code: "10311", state: .want)])),
        .eventOwner(SharedEventOwner(eventExternalID: "EVENT-EXTERNAL", day: "2027-01-14", memberID: ella)),
        .recipe(SharedRecipe(Recipe(title: "Soup", serves: 4, ingredients: [Ingredient(name: "carrot", amount: 4)], steps: ["Simmer."], minutes: 30))),
        .meal(SharedMeal(day: "2027-01-14", slot: .dinner, dishes: [
            .init(id: request.id, recipeID: nil, title: "Soup", eaters: [sam, ella],
                  swaps: [.init(id: request.id, eaters: [ella], title: "Toast", recipeID: nil, without: [], with: [])], leftoverOf: nil)
        ])),
        .eatsElsewhere(SharedEatsElsewhere(EatsElsewhere(person: sam, place: "nursery", weekdays: [2, 3], slots: [.lunch]), memberID: ella)),
        .voicePick(SharedVoicePick(MadeVoice.crispAndCheerful, from: sam)),
        .conversation(SharedConversation(from: sam, turns: [.init(question: "When is swimming?", reply: "Tuesday at half past five.")],
                                         at: Date(timeIntervalSince1970: 1_800_000_000))),
        .familySetting(SharedFamilySetting(.shops(SharedShops(ShopRules(shops: [.tesco, .custom("Butcher")],
                                                                        rules: [.aisle(.meatAndFish, at: .custom("Butcher"))]))),
                                           previous: .shops(SharedShops(ShopRules(shops: [.tesco]))))),
        .stickers(.placed(SharedSticker(childID: ella, choreExternalID: "5E1B7C2A-EXTERNAL", day: "2027-01-14", sticker: "unicorn",
                                        first: Date(timeIntervalSince1970: 1_800_000_000), at: Date(timeIntervalSince1970: 1_800_000_060)))),
        .aims(.aim(SharedAim(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000D0")!, title: "Family walks", memberIDs: [sam, ella], times: 5,
                             starts: "2027-01-14", ends: "2027-01-31", endedOn: nil, givesStars: true, at: Date(timeIntervalSince1970: 1_800_000_000)))),
        .aims(.done(SharedAimDay(aimID: UUID(uuidString: "00000000-0000-0000-0000-0000000000D0")!, day: "2027-01-15"))),
        .firsts(.first(SharedFirst(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000E0")!, childID: ella, line: "Took her first steps",
                                   day: "2027-01-14", kind: .moving, words: "From the sofa to Gran.", at: Date(timeIntervalSince1970: 1_800_000_000)))),
        .firsts(.question(SharedQuestion(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!, childID: ella, text: "Is she having enough naps?",
                                         to: .healthVisitor, added: Date(timeIntervalSince1970: 1_800_000_000), askedOn: "2027-01-15",
                                         answer: "Two is plenty.", at: Date(timeIntervalSince1970: 1_800_000_060)))),
        .stories(.story(SharedStory(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000E2")!, whose: SharedStoryOf(memberIDs: [ella], isFamily: false),
                                    title: "Ella's story", from: "2026-07", until: nil, chapters: [StoryChapter(name: "By the sea")],
                                    at: Date(timeIntervalSince1970: 1_800_000_000)))),
        .stories(.moment(SharedStoryMoment(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000E3")!,
                                           storyID: UUID(uuidString: "00000000-0000-0000-0000-0000000000E2")!, whose: SharedStoryOf(memberIDs: [ella], isFamily: false),
                                           chapterID: nil, when: "2026-07", title: "", words: "Sang to the ducks", saidBy: "", liked: "", kind: .other,
                                           order: nil, at: Date(timeIntervalSince1970: 1_800_000_060)))),
        .aiKey(.key(SharedAIKey(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000F0")!, kind: .claude, key: "an-invented-family-key", addedBy: sam,
                                addedAt: Date(timeIntervalSince1970: 1_800_000_000), month: 20_000_000))),
        .aiKey(.spent(SharedAISpend(keyID: UUID(uuidString: "00000000-0000-0000-0000-0000000000F0")!, deviceID: phone, month: "2027-01", cents: 320))),
        .chat(.room(SharedChatRoom(id: chatID, from: sam, people: [sam, robin], title: "A new hoover", keep: .oneWeek, at: chatAt, salt: chatSalt))),
        .chat(.message(SharedChatMessage(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!, chatID: chatID, from: sam, text: "Look for a light one.",
                                         at: chatAt, order: 1_800_000_000_000, isAnswer: true, brain: .onDevice, fromBefore: false))),
        .chat(.option(SharedChatOption(id: optionID, chatID: chatID, from: robin, name: "The red one", price: "£120", line: "Cordless",
                                       link: "https://example.com/red", at: chatAt, order: 1_800_000_000_001))),
        .chat(.view(SharedChatView(chatID: chatID, optionID: optionID, by: sam, likes: true, salt: chatSalt))),
        .chat(.pick(SharedChatPick(chatID: chatID, optionID: optionID, by: robin, at: chatAt))),
        .chat(.agreement(SharedChatAgreement(chatID: chatID, by: sam, company: .claude, at: chatAt, salt: chatSalt)))
    ]
    static let robin = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    static let chatID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    static let optionID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!
    static let chatSalt = UUID(uuidString: "00000000-0000-0000-0000-0000000000C4")!
    static let chatAt = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Off by default, no host

    @Test func familyIsOffOnAFreshInstall() {
        #expect(Vault.fresh.policy.grant(for: .family).access == .off)
        #expect(!Vault.fresh.policy.enabledConnectors.contains(.family))
    }

    @Test func familyNeverAddsANetworkHost() {
        #expect(ConnectorManifest.manifest(for: .family).hosts.isEmpty)
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .family)
        let guardian = NetworkGuard(policy: policy, brain: .onDevice)
        #expect(guardian.allowedHosts.isEmpty)
        #expect(throws: NetworkGuardError.hostNotAllowed("api.apple-cloudkit.com")) {
            try guardian.check(URL(string: "https://api.apple-cloudkit.com/")!)
        }
    }

    @Test func manifestSaysPersonalMemoryIsNeverShared() {
        #expect(ConnectorManifest.manifest(for: .family).writes.contains("personal memory is never shared"))
    }

    // MARK: Round trips

    @Test(arguments: items)
    func everyKindRoundTrips(item: FamilyItem) throws {
        let record = FamilyRecord(item: item, counter: 3, deviceID: Self.phone)
        let decoded = try FamilyRecord.decode(record.encoded())
        #expect(decoded == record)
        #expect(decoded.version == FamilyRecord.currentVersion)
    }

    @Test func everyKindIsCovered() {
        #expect(Set(Self.items.map(\.kind)) == Set(FamilyItemKind.allCases))
    }

    @Test func aDeleteKeepsItsFlag() throws {
        let record = FamilyRecord(item: Self.items[2], counter: 9, deviceID: Self.phone, deleted: true)
        #expect(try FamilyRecord.decode(record.encoded()).deleted)
    }

    // MARK: Refused

    @Test func oversizedDataIsRefusedUnread() {
        let data = Data(repeating: 0x20, count: FamilyRecord.maxEncodedBytes + 1)
        #expect(throws: FamilyModelError.tooLarge(data.count)) { try FamilyRecord.decode(data) }
    }

    @Test func aNewerVersionIsRefused() throws {
        let data = try rewrite(FamilyRecord(item: Self.items[3], counter: 1, deviceID: Self.phone)) { $0["v"] = 2 }
        #expect(throws: FamilyModelError.unsupportedVersion(2)) { try FamilyRecord.decode(data) }
    }

    @Test func anUnknownKindIsRefused() throws {
        let data = try rewrite(FamilyRecord(item: Self.items[3], counter: 1, deviceID: Self.phone)) { $0["kind"] = "skill" }
        #expect(throws: FamilyModelError.unknownKind("skill")) { try FamilyRecord.decode(data) }
    }

    @Test func aKindWithoutItsBodyIsRefused() throws {
        let data = try rewrite(FamilyRecord(item: Self.items[3], counter: 1, deviceID: Self.phone)) { $0["kind"] = "member" }
        #expect(throws: FamilyModelError.self) { try FamilyRecord.decode(data) }
    }

    @Test func rubbishIsRefused() {
        #expect(throws: FamilyModelError.invalid("Not a family record")) { try FamilyRecord.decode(Data("hello".utf8)) }
    }

    @Test func aFactTooLongIsNeitherSentNorRead() throws {
        let long = SharedFact(text: String(repeating: "a", count: SharedFact.maxTextLength + 1), sharedBy: Self.sam)
        let record = FamilyRecord(item: .fact(long), counter: 1, deviceID: Self.phone)
        #expect(throws: FamilyModelError.self) { try record.encoded() }
        // Another phone that skipped the check still can't get it in.
        let short = FamilyRecord(item: .fact(SharedFact(id: long.id, text: "x", sharedBy: Self.sam)), counter: 1, deviceID: Self.phone)
        let data = try rewrite(short) { json in
            var fact = json["fact"] as! [String: Any]
            fact["text"] = long.text
            json["fact"] = fact
        }
        #expect(throws: FamilyModelError.self) { try FamilyRecord.decode(data) }
    }

    @Test func badMembersAreRefused() {
        let shortKey = FamilyMember(name: "Sam", colour: .blue, devices: [FamilyDevice(name: "iPad", publicKey: Data(count: 16))])
        let noName = FamilyMember(name: "  ", colour: .blue)
        let tooMany = FamilyMember(name: "Sam", colour: .blue, devices: (0...FamilyMember.maxDevices).map { _ in
            FamilyDevice(name: "iPad", publicKey: Self.key)
        })
        let twice = FamilyMember(name: "Sam", colour: .blue, devices: Array(repeating: FamilyDevice(id: Self.phone, name: "iPad", publicKey: Self.key), count: 2))
        for member in [shortKey, noName, tooMany, twice] {
            #expect(throws: FamilyModelError.self) { try FamilyRecord(item: .member(member), counter: 1, deviceID: Self.phone).encoded() }
        }
    }

    @Test func aRequestCanOnlyAskToAdd() {
        for tool in ["calendar.delete", "reminders.complete", "photos.delete", "memory.save", "gmail.send"] {
            var request = Self.request
            request.tool = tool
            #expect(throws: FamilyModelError.self) { try FamilyRecord(item: .request(request), counter: 1, deviceID: Self.phone).encoded() }
        }
    }

    @Test func aRequestBecomesAPlainProposalWithItsID() {
        let action = Self.request.proposedAction
        #expect(action.id == Self.request.id)
        #expect(action.tool == "calendar.create")
        #expect(action.arguments == Self.request.arguments)
        #expect(!action.fromMail)
    }

    @Test func aRequestWithAnUnknownArgumentOrToItsSenderIsRefused() {
        var extra = Self.request
        extra.arguments["script"] = "anything"
        var toSelf = Self.request
        toSelf.to = toSelf.from
        for request in [extra, toSelf] {
            #expect(throws: FamilyModelError.self) { try FamilyRecord(item: .request(request), counter: 1, deviceID: Self.phone).encoded() }
        }
    }

    // MARK: Rule 6 and record names

    @Test func aChoreHoldsNoTitleAndItsRecordNameHidesTheIdentifier() throws {
        let chore = FamilyItem.chore(ChoreAssignment(reminderExternalID: "5E1B7C2A-EXTERNAL", memberID: Self.ella))
        #expect(chore.recordName.hasPrefix("chore."))
        #expect(!chore.recordName.contains("5E1B7C2A"))
        #expect(chore.recordName.count == "chore.".count + 64)
        // Both parents assigning the same reminder edit the same record.
        let other = FamilyItem.chore(ChoreAssignment(reminderExternalID: "5E1B7C2A-EXTERNAL", memberID: Self.sam))
        #expect(chore.recordName == other.recordName)
        let json = try String(decoding: FamilyRecord(item: chore, counter: 1, deviceID: Self.phone).encoded(), as: UTF8.self)
        #expect(!json.contains("title"))
    }

    @Test func recordNamesFitCloudKit() {
        for item in Self.items {
            #expect(item.recordName.count <= 255)
            #expect(item.recordName.unicodeScalars.allSatisfy { $0.isASCII })
        }
    }

    // MARK: Person tags

    static let locals = [
        LocalCollection(identifier: "cal-1", collection: .calendar, title: "ella ", account: "iCloud"),
        LocalCollection(identifier: "cal-2", collection: .calendar, title: "Ella", account: "Google"),
        LocalCollection(identifier: "list-1", collection: .reminderList, title: "Ella", account: "iCloud")
    ]

    @Test func aTagMatchesByTitleAndAccountOnly() {
        #expect(Self.tag.candidates(in: Self.locals).map(\.identifier) == ["cal-1"])
    }

    @Test func eachPhoneConfirmsATagOnce() throws {
        var confirmations = PersonTagConfirmations()
        let members = [Self.member, FamilyMember(id: Self.ella, name: "Ella", colour: .pink)]
        #expect(confirmations.personTags(tags: [Self.tag], members: members).isEmpty)
        try confirmations.confirm(Self.tag, as: Self.locals[0])
        #expect(confirmations.personTags(tags: [Self.tag], members: members) == ["cal-1": "Ella"])
        // A member who has left no longer tags anything.
        #expect(confirmations.personTags(tags: [Self.tag], members: [Self.member]).isEmpty)
        confirmations.forget(Self.tag.id)
        #expect(confirmations.personTags(tags: [Self.tag], members: members).isEmpty)
    }

    @Test func aCalendarTagCannotBeConfirmedAsAList() {
        var confirmations = PersonTagConfirmations()
        #expect(throws: FamilyModelError.self) { try confirmations.confirm(Self.tag, as: Self.locals[2]) }
    }

    @Test func confirmationsRoundTrip() throws {
        var confirmations = PersonTagConfirmations()
        try confirmations.confirm(Self.tag, as: Self.locals[0])
        let decoded = try JSONDecoder().decode(PersonTagConfirmations.self, from: JSONEncoder().encode(confirmations))
        #expect(decoded == confirmations)
        #expect(decoded.version == PersonTagConfirmations.currentVersion)
    }

    // MARK: Helpers

    private func rewrite(_ record: FamilyRecord, _ change: (inout [String: Any]) -> Void) throws -> Data {
        var json = try JSONSerialization.jsonObject(with: record.encoded()) as! [String: Any]
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }
}

extension FamilyItem: CustomTestStringConvertible {
    public var testDescription: String { kind.rawValue }
}
