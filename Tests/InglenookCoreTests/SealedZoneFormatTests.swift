import Foundation
import Testing
@testable import InglenookCore

/// Stage 3's shared ground: the build switch, the two zones, the key labels and which parts of the
/// vault may travel between one person's own devices. Invented names only (rule 7).
@Suite struct SealedZoneFormatTests {
    @Test func switchedOffInThisBuild() {
        #expect(MultiDevice.inThisBuild == false)
        #expect(MultiDevice.debugOverride == false)
        // Own devices are being tried in a Debug build for iOS, the only one with the entitlement.
        #expect(MultiDevice.allows(.family, switchedOn: true) == false)
        #expect(MultiDevice.allows(.ownDevices, switchedOn: true) == MultiDevice.ownDevicesInThisBuild)
        for zone in SealedZoneKind.allCases { #expect(!MultiDevice.allows(zone, switchedOn: false)) }
        #if !os(iOS)
        #expect(!MultiDevice.ownDevicesInThisBuild)
        #endif
    }

    @Test func zonesHoldTheirOwnTypes() {
        let family = Set(SealedZoneKind.family.recordTypes)
        let own = Set(SealedZoneKind.ownDevices.recordTypes)
        #expect(family.isDisjoint(with: own))
        #expect(family.union(own) == Set(FamilyCloudRecord.RecordType.allCases))
        #expect(SealedZoneKind.family.zoneName == "Family")
        #expect(SealedZoneKind.ownDevices.zoneName == "Devices")
        #expect(family.contains(SealedZoneKind.family.itemType))
        #expect(own.contains(SealedZoneKind.ownDevices.itemType))
    }

    @Test func oldVaultOpensWithNeither() throws {
        let old = try JSONEncoder().encode(Vault())
        var object = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
        object["family"] = nil
        object["ownDevices"] = nil
        let vault = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(vault.family == nil)
        #expect(vault.ownDevices == nil)
    }

    @Test func aCopyCarriesNeitherAndARestoreKeepsThisDevices() throws {
        var vault = Vault()
        vault.family = FamilyState(sharing: FamilySharingChoices(meals: true))
        vault.ownDevices = OwnDeviceState()
        let copy = vault.forAnotherDevice()
        #expect(copy.family == nil)
        #expect(copy.ownDevices == nil)
        let restored = vault.restoring(copy)
        #expect(restored.family == vault.family)
        #expect(restored.ownDevices == vault.ownDevices)
        let decoded = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(decoded.ownDevices == vault.ownDevices)
        #expect(decoded.family?.sharing.meals == true)
    }

    @Test func aKeyWrappedForOneUseDoesNotOpenAsTheOther() throws {
        let a = FamilyDeviceKey(), b = FamilyDeviceKey()
        let idA = UUID(), idB = UUID()
        let key = FamilyKey(epoch: 1)
        let own = try key.wrap(forDevice: idB, publicKey: b.publicKey, by: a, senderDeviceID: idA, purpose: .ownDevices)
        let family = try key.wrap(forDevice: idB, publicKey: b.publicKey, by: a, senderDeviceID: idA)
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try own.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey)
        }
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try family.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey, purpose: .ownDevices)
        }
        _ = try own.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey, purpose: .ownDevices)
        _ = try family.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey)
    }

    @Test func safetyCodesDifferByUse() throws {
        let keys = [FamilyDeviceKey().publicKey, FamilyDeviceKey().publicKey]
        let family = try FamilySafetyCode.digits(for: keys)
        let own = try FamilySafetyCode.digits(for: keys, purpose: .ownDevices)
        #expect(family != own)
        #expect(own.count == 40)
        #expect(try FamilySafetyCode.digits(for: keys, purpose: .family) == family)
    }

    @Test func aBoxMovedBetweenZonesFails() throws {
        let key = FamilyKey(epoch: 3)
        let box = try key.seal(Data("Ottilie swims on Tuesdays".utf8), recordName: "section.memory",
                               recordType: SealedZoneKind.ownDevices.itemType.rawValue)
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try key.open(box, recordName: "section.memory", recordType: SealedZoneKind.family.itemType.rawValue)
        }
    }

    @Test func theFamilyIgnoresOwnDeviceRecordsInItsZone() async throws {
        let cloud = FakeICloud(owner: "sam")
        var phone = FakePhone(replica: FamilyReplica(deviceID: UUID(), deviceKeyRaw: FamilyDeviceKey().rawRepresentation,
                                                     isOrganiser: true, phase: .member),
                              client: cloud.client("sam"))
        await cloud.plant(FamilyCloudRecord(name: "section.memory", type: .deviceItem, payload: Data([1, 2, 3])))
        await phone.sync()
        #expect(phone.replica.entries.isEmpty)
        #expect(phone.replica.held.isEmpty)
    }

    // MARK: What travels between one person's devices

    static func fullVault() throws -> Vault {
        var vault = Vault()
        vault.setBrainKey("sk-test-canary", for: .claude)
        vault.homeAssistantToken = "ha-token-canary"
        _ = vault.mail.signIn(GoogleTokens(accessToken: "google-access-canary", refreshToken: "google-refresh-canary", expiresAt: .distantFuture,
                                           grantedScopes: [GoogleOAuth.readScope]))
        vault.record(EgressRecord(host: "api.example.invalid", purpose: "canary-sent-line", sources: [.memory], bytesSent: 12))
        vault.captureInboxKey = Data("capture-key-canary".utf8)
        vault.localConnectorEnabled = true
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        let me = try vault.profiles.addProfile(named: "Ottilie", stage: .child)
        vault.profiles.owner = me.id
        vault.family = FamilyState(sharing: FamilySharingChoices(meals: true))
        vault.ownDevices = OwnDeviceState()
        return vault
    }

    @Test func nothingThatBelongsToThisDeviceTravels() throws {
        let records = try Self.fullVault().ownDeviceRecords()
        let all = records.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
        for canary in ["sk-test-canary", "ha-token-canary", "google-refresh-canary", "google-access-canary", "canary-sent-line", "Y2FwdHVyZS1rZXktY2FuYXJ5", "deviceKeyRaw", "replica"] {
            #expect(!all.contains(canary), "\(canary) left the device")
        }
        #expect(all.contains("Ottilie swims on Tuesdays"))
        let never: Set<String> = ["policy", "brain", "brainChoices", "brainModels", "sizing", "brainKeys", "familyKey", "homeAssistantToken", "ledger",
                                  "actionLog", "cloudConsents", "captureInboxKey", "localConnectorEnabled", "taskTimer",
                                  "keptPlace", "keptThread", "away", "conversations", "family", "ownDevices", "webSearch",
                                  // What shows outside this device's lock, and what names its own calendars.
                                  "briefing", "nudges", "nudgeHistory", "hiddenCalendars", "seenHere", "dueMissing", "eventOwnersMissing",
                                  // Money kept by the month, and what guards it.
                                  "moneyMonths", "statementReminder", "moneyLock", "companyLogos",
                                  // What this person chose for Home and opens on it, and what they have a hand with.
                                  "homeLayout", "homeHabits", "whatIUse", "nextThings",
                                  // Google's sign-in, and which emails were dealt with here.
                                  "mail", "handledMailIDs",
                                  // Who this device's own Email automation is for, and when one last came.
                                  "emailWatch",
                                  // How the morning ends on this device: how many headlines, and what to play.
                                  "mornings",
                                  // The link with the home, which is this phone's own keys.
                                  "homeLink",
                                  // What another adult shared of their steps today.
                                  "stepsTogether",
                                  // A child's firsts and questions, which go between the parents or not at all.
                                  "firsts",
                                  // Stories, which go the same way.
                                  "stories",
                                  // What one adult said would make next week easier.
                                  "nextWeek",
                                  // Events deleted on this device, to put back.
                                  "deletedEvents", "deletedThings",
                                  // How the family gets to places, with this person's own National Rail key.
                                  "ways",
                                  // Which sites were agreed to for pictures on this device.
                                  "pictureSites", "pictureKey", "unusedPictures",
                                  // Words marked as places when this device's web search held them back.
                                  "placeWords",
                                  // What the family sees in place of an event of yours, by this device's own identifiers.
                                  "daysThatMatter"]
        #expect(never.isDisjoint(with: OwnDeviceSection.allCases.map(\.rawValue)))
    }

    /// What the keys cost travels as each device's totals, and never which device this is or a single use.
    @Test func onlyTotalsOfWhatTheKeysCostTravel() throws {
        var vault = try Self.fullVault()
        let calendar = Calendar(identifier: .gregorian), now = Date(timeIntervalSince1970: 1_798_600_000)
        let use = vault.costs.use(AnswerUsage(input: 1_000, output: 100), for: .questions, askedFor: "claude-sonnet-5-5", kind: .claude, at: now, calendar: calendar)
        vault.costs.record(use, keyMark: CostBook.mark(of: "sk-test-canary"), deviceName: "Ottilie's iPad")
        vault.costs.carryOn(.claude, now: now, calendar: calendar)
        let sent = try #require(vault.ownDeviceRecords()[.costs]).asText
        #expect(sent.contains("claude-sonnet-5-5") && sent.contains("Ottilie's iPad"))
        for stays in ["sk-test-canary", use.id.uuidString, "\"uses\"", "\"device\"", "carriedOn", "warned"] {
            #expect(!sent.contains(stays), "\(stays) left the device")
        }
    }

    @Test func everySectionIsAVaultKey() throws {
        let keys = Set(try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.fullVault())) as? [String: Any]).keys)
        for section in OwnDeviceSection.allCases {
            #expect(keys.contains(section.rawValue), "\(section) is not a vault key")
            #expect(OwnDeviceSection(recordName: section.recordName) == section)
        }
    }

    @Test func sectionsArriveOnAnotherDeviceAndYouStayYou() throws {
        let from = try Self.fullVault()
        var other = Vault()
        let mine = try other.profiles.addProfile(named: "Bram")
        other.profiles.owner = mine.id
        try other.applyOwnDeviceRecords(from.ownDeviceRecords())
        #expect(other.memory.map(\.text) == ["Ottilie swims on Tuesdays"])
        #expect(other.brainKey(for: .claude) == nil)
        #expect(other.homeAssistantToken.isEmpty)
        #expect(other.ownDevices == nil)
        // Bram's own profile went with the arriving book, so a new "Me" is marked for him to pick.
        #expect(other.profiles.owner != nil)
        #expect(other.profiles.owner != from.profiles.owner)
    }

    @Test func anUnreadableSectionChangesNothing() throws {
        var vault = try Self.fullVault()
        let before = vault
        #expect(throws: OwnDeviceSectionError.unreadable(.memory)) {
            try vault.applyOwnDeviceRecords([.memory: Data("{\"not\":\"a list\"}".utf8)])
        }
        #expect(vault == before)
        #expect(throws: OwnDeviceSectionError.unreadable(.skills)) {
            try vault.applyOwnDeviceRecords([.skills: Data("not json".utf8)])
        }
        #expect(vault == before)
    }

    @Test func aRoundTripChangesNothing() throws {
        var vault = try Self.fullVault()
        let before = vault
        try vault.applyOwnDeviceRecords(vault.ownDeviceRecords())
        #expect(vault == before)
    }

    // MARK: What guards one device stays on it

    @Test func onlyTheAssistantsNameAndTipsTravelFromTheAppsSettings() throws {
        var from = Vault()
        from.app.lockAfter = .fiveMinutes
        from.app.keepConversations = .thirtyDays
        from.app.setupHidden = true
        from.app.welcomeSeen = true
        from.app.answered = ["people"]
        from.app.outsideHintAt = Date(timeIntervalSinceReferenceDate: 1)
        from.app.appearance = .dark
        from.app.showTips = false
        from.app.assistantName = "Juniper"
        let sent = try from.ownDeviceRecords()
        let body = try #require(sent[.app])
        let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(fields.keys) == ["assistantName", "showTips"])

        var here = Vault()
        here.app.keepConversations = .untilLock
        let before = here.app
        try here.applyOwnDeviceRecords(sent)
        #expect(here.app.assistantName == "Juniper")
        #expect(!here.app.showTips)
        var expected = before
        expected.assistantName = "Juniper"
        expected.showTips = false
        #expect(here.app == expected)

        // The name taken away there goes here too.
        from.app.assistantName = nil
        try here.applyOwnDeviceRecords(from.ownDeviceRecords())
        #expect(here.app.assistantName == nil)
        #expect(here.app.lockAfter == .atOnce)
    }

    @Test func aRecordThatHoldsAGuardingSettingChangesNoneHere() throws {
        var here = Vault()
        let body = Data(#"{"lockAfter":"fiveMinutes","keepConversations":"thirtyDays","showTips":false}"#.utf8)
        try here.applyOwnDeviceRecords([.app: body])
        #expect(here.app.lockAfter == .atOnce)
        #expect(here.app.keepConversations == .standard)
        #expect(!here.app.showTips)
        // A setting this version doesn't know is held for one that does, never dropped.
        let before = here
        #expect(throws: OwnDeviceSectionError.unreadable(.app)) {
            try here.applyOwnDeviceRecords([.app: Data(#"{"showTips":true,"somethingNew":true}"#.utf8)])
        }
        #expect(here == before)
    }

    @Test func whatShowsOutsideTheLockIsEachDevicesOwn() throws {
        var from = Vault()
        from.briefing = BriefingSettings(level: .details, hour: 6, minute: 0)
        from.nudges.newClash = true
        from.hiddenCalendars.adopt(["there": "kept"])
        var here = Vault()
        here.hiddenCalendars.adopt(["here": "kept"])
        let before = here
        try here.applyOwnDeviceRecords(from.ownDeviceRecords())
        #expect(here.briefing == before.briefing)
        #expect(here.nudges == before.nudges)
        #expect(here.hiddenCalendars == before.hiddenCalendars)
    }

    @Test func theMealsArriveAndTheDevicesOwnListsStay() throws {
        let sam = UUID(), dish = UUID(), item = UUID()
        var from = Vault()
        from.meals.cupboard = ["salt"]
        from.meals.eaten = [dish]
        from.meals.thisPerson = sam
        from.meals.outsideLists = [OutsideList(kind: .reminders, listID: "theirs", name: "Groceries", links: ["r-1": item])]
        let sent = try from.ownDeviceRecords()
        let body = try #require(sent[.meals])
        let words = String(decoding: body, as: UTF8.self)
        #expect(!words.contains("theirs"))
        #expect(!words.contains(dish.uuidString))

        var here = Vault()
        let mine = OutsideList(kind: .reminders, listID: "mine", name: "Shopping", links: ["r-9": item])
        here.meals.outsideLists = [mine]
        here.meals.eaten = [item]
        try here.applyOwnDeviceRecords(sent)
        #expect(here.meals.cupboard == ["salt"])
        #expect(here.meals.outsideLists == [mine])
        #expect(here.meals.eaten == [item])
        #expect(here.meals.thisPerson == nil)
        // The part deleted there empties the meals here, and leaves this device's lists connected.
        try here.applyOwnDeviceRecords([.meals: #require(Vault.fresh.ownDeviceRecords()[.meals])])
        #expect(here.meals.cupboard.isEmpty)
        #expect(here.meals.outsideLists == [mine])
    }

    @Test func whatIsTakenOutOnlyEverGetsStricter() throws {
        var strict = Vault(), loose = Vault()
        strict.shield.set(.remove, for: .school)
        strict.shield.setWord(ShieldWord(text: "Project Heron", treatment: .remove))
        loose.shield.set(.keep, for: .school)
        loose.shield.set(.keep, for: .club)
        loose.shield.set(.label, for: .workplace)
        loose.shield.checksWithModel = false
        loose.shield.setWord(ShieldWord(text: "project heron", treatment: .keep))
        loose.shield.setWord(ShieldWord(text: "Hillside Primary", treatment: .keep))
        loose.shield.setWord(ShieldWord(text: "Larch"))

        var a = strict, b = loose
        try a.applyOwnDeviceRecords([.shield: #require(loose.ownDeviceRecords()[.shield])])
        try b.applyOwnDeviceRecords([.shield: #require(strict.ownDeviceRecords()[.shield])])
        for vault in [a, b] {
            #expect(vault.shield.chosen(.school) == .remove)
            #expect(vault.shield.chosen(.club) == nil)
            #expect(vault.shield.chosen(.workplace) == .label)
            #expect(vault.shield.checksWithModel)
            #expect(Dictionary(uniqueKeysWithValues: vault.shield.words.map { ($0.text.lowercased(), $0.treatment) })
                    == ["project heron": .remove, "larch": .label])
        }
        // Both come to the same rules, so neither goes on sending its own back.
        #expect(a.shield == b.shield)
        // A reset there takes nothing away here.
        try a.applyOwnDeviceRecords([.shield: #require(Vault.fresh.ownDeviceRecords()[.shield])])
        #expect(a.shield == b.shield)
    }

    @Test func aWordChangedToTwoOthersKeepsBoth() {
        let id = UUID()
        var a = ShieldRules.standard, b = ShieldRules.standard
        a.setWord(ShieldWord(id: id, text: "Elm Road"))
        b.setWord(ShieldWord(id: id, text: "Oak Road"))
        let both = a.strictest(with: b)
        #expect(both.words.map(\.text) == ["Elm Road", "Oak Road"])
        #expect(Set(both.words.map(\.id)).count == 2)
        #expect(b.strictest(with: a) == both)
        #expect(both.strictest(with: a) == both)
        #expect(a.strictest(with: both) == both)
    }

    /// A set is written in no particular order. The same contents are the same bytes, and arrive.
    @Test func setsTravelWhateverTheirOrder() throws {
        let ids = (0..<20).map { "calendar-\($0)" }
        var one = Vault(), other = Vault()
        for id in ids {
            one.onlyMe.calendars.insert(id)
            one.sharedWithOthers.insert(id)
        }
        other.onlyMe.calendars.reserveCapacity(500)
        for id in ids.reversed() {
            other.onlyMe.calendars.insert(id)
            other.sharedWithOthers.insert(id)
        }
        let sent = try one.ownDeviceRecords()
        #expect(try other.ownDeviceRecords() == sent)
        for section in [OwnDeviceSection.onlyMe, .sharedWithOthers] {
            var here = Vault()
            try here.applyOwnDeviceRecords([section: #require(sent[section])])
            #expect(try here.ownDeviceRecords()[section] == sent[section])
        }
        // In the order they were sent, not the one this device would write.
        var here = Vault()
        let backwards = try JSONSerialization.data(withJSONObject: Array(ids.reversed()))
        try here.applyOwnDeviceRecords([.sharedWithOthers: backwards])
        #expect(here.sharedWithOthers == Set(ids))
    }

    @Test func thePrivateZoneFakeKeepsDevicesApart() async throws {
        let zone = FakePrivateZone(account: "sam")
        let phone = zone.client(device: "Sam's iPhone"), pad = zone.client(device: "Sam's iPad")
        _ = try await phone.save(FamilyCloudRecord(name: "section.memory", type: .deviceItem, payload: Data([1])))
        await zone.setOffline("Sam's iPad", true)
        await #expect(throws: FamilyTransportError.offline) { try await pad.fetchChanges(since: nil) }
        await zone.setOffline("Sam's iPad", false)
        #expect(try await pad.fetchChanges(since: nil).records.count == 1)
        await zone.signOut(true)
        await #expect(throws: FamilyTransportError.offline) { try await phone.fetchChanges(since: nil) }
    }
}

private extension Data {
    var asText: String { String(decoding: self, as: UTF8.self) }
}
