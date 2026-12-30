import Foundation
import Testing
@testable import InglenookCore

/// Steps together: today's steps against their own goal, for each adult who shares. Invented family: Sam and Alex,
/// with Ella and Noah (rule 7).
@Suite("Steps together")
struct StepsTogetherTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027, 08:00.
    static let now = FamilyJoiningTests.now
    static let midnight = Date(timeIntervalSince1970: 1_800_057_600)

    struct Phone {
        var replica: FamilyReplica
        var steps = StepsTogether()

        var member: UUID { replica.memberID! }

        mutating func seal(_ figure: SharedSteps?, at date: Date = StepsTogetherTests.now) throws -> [StepsLetter] {
            try steps.seal(figure, for: replica, now: date, calendar: StepsTogetherTests.calendar)
        }

        @discardableResult
        mutating func take(_ letters: [StepsLetter], at date: Date = StepsTogetherTests.now) -> Bool {
            steps.take(letters.map(\.envelope), from: replica, now: date, calendar: StepsTogetherTests.calendar)
        }

        func showing(at date: Date = StepsTogetherTests.now) -> [Int] { steps.showing(now: date).map(\.steps.steps) }
    }

    static func figure(_ steps: Int = 6_200, goal: Int? = 8_000, days: Int? = 3, at date: Date = now) -> SharedSteps {
        SharedSteps(steps: steps, goal: goal, daysReached: days, readAt: date)
    }

    static func hours(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }

    /// Sam shares with Alex, and Alex looks.
    static func phones(sharing: Bool = true) async throws -> (sam: Phone, alex: Phone) {
        let joined = try await FamilyJoiningTests.family()
        var sam = Phone(replica: joined.sam.replica), alex = Phone(replica: joined.alex.replica)
        if sharing {
            let decision = sam.steps.share(with: alex.member, true, in: sam.replica)
            #expect(decision == .allowed)
            alex.steps.setReceives(true)
        }
        return (sam, alex)
    }

    // MARK: Off to start with

    @Test func aFreshInstallSharesListensForAndHoldsNothing() async throws {
        #expect(Vault.fresh.stepsTogether == .off && !StepsTogether.off.isActive(now: Self.now))
        var (sam, alex) = try await Self.phones(sharing: false)
        let letters = try sam.seal(Self.figure())
        #expect(letters.isEmpty && sam.steps == .off)
        #expect(alex.steps.mailboxes(for: alex.replica, now: Self.now, calendar: Self.calendar).isEmpty)
        // One that comes to someone who doesn't look isn't kept.
        sam.steps.share(with: alex.member, true, in: sam.replica)
        let sent = try sam.seal(Self.figure())
        alex.take(sent)
        #expect(sent.count == 1 && alex.steps == .off)
    }

    // MARK: Sealing

    @Test func aFigureGoesToThePhoneItIsForAndOpensNowhereElse() async throws {
        var (sam, alex) = try await Self.phones()
        let letters = try sam.seal(Self.figure())
        #expect(letters.count == 1 && letters.first?.to == alex.replica.deviceID)
        alex.take(letters)
        let heard = try #require(alex.steps.showing(now: Self.now).first)
        // The week's days weren't shared, so they aren't there.
        #expect(heard.steps == Self.figure(days: nil) && heard.member == sam.member)
        #expect(alex.steps.showing(now: Self.now).count == 1)

        // Nothing on the outside says whose it is, whose it is for or what is in it.
        let json = String(decoding: try JSONEncoder().encode(letters[0].envelope), as: UTF8.self)
        // The counter is a time, 1800000000 here, which has 8000 in it.
        let outside = json.replacingOccurrences(of: "1800000000", with: "")
        for word in ["6200", "8000", "steps", "Alex", sam.replica.deviceID.uuidString, alex.replica.deviceID.uuidString, sam.member.uuidString] {
            #expect(!outside.lowercased().contains(word.lowercased()), "\(word)")
        }
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["v", "mailbox", "n", "until", "key", "box"])
        #expect(object["until"] as? String == "2027-01-16T00:00:00Z")
        // The home's, or anyone's, own key opens nothing, and neither does the sender's.
        let peer = try #require(alex.replica.stepsPeers.first)
        let stranger = try StepsPair(me: alex.replica.deviceID, key: FamilyDeviceKey(), peer: peer)
        #expect(throws: FamilyCryptoError.cannotOpen) { try stranger.open(letters[0].envelope) }
        let own = try sam.replica.stepsPair(with: #require(sam.replica.stepsPeers.first))
        #expect(throws: FamilyCryptoError.cannotOpen) { try own.open(letters[0].envelope) }
    }

    @Test func oneThatWasChangedOrMadeBySomeoneElseIsDropped() async throws {
        var (sam, alex) = try await Self.phones()
        let letters = try sam.seal(Self.figure())
        let good = try #require(letters.first).envelope
        var box = good.box
        box[box.startIndex] ^= 1
        let changed = [
            StepsEnvelope(mailbox: good.mailbox, counter: good.counter, until: good.until, encapsulatedKey: good.encapsulatedKey, box: box),
            StepsEnvelope(mailbox: good.mailbox, counter: good.counter + 1, until: good.until, encapsulatedKey: good.encapsulatedKey, box: good.box),
            StepsEnvelope(mailbox: good.mailbox, counter: good.counter, until: good.until.addingTimeInterval(3_600), encapsulatedKey: good.encapsulatedKey, box: good.box),
            StepsEnvelope(mailbox: String(repeating: "0", count: 32), counter: good.counter, until: good.until, encapsulatedKey: good.encapsulatedKey, box: good.box)
        ]
        for envelope in changed {
            alex.steps.take([envelope], from: alex.replica, now: Self.now, calendar: Self.calendar)
            #expect(alex.showing().isEmpty)
        }
        // Sealed to Alex with the right name on it, by a phone that isn't Sam's.
        let to = StepsPeer(member: alex.member, device: alex.replica.deviceID, publicKey: alex.replica.publicKey)
        let forged = try StepsPair(me: sam.replica.deviceID, key: FamilyDeviceKey(), peer: to)
            .seal(StepsMessage(steps: Self.figure(99)), day: "2027-01-15", counter: good.counter + 5, until: good.until)
        let relabelled = StepsEnvelope(mailbox: good.mailbox, counter: forged.counter, until: forged.until, encapsulatedKey: forged.encapsulatedKey, box: forged.box)
        alex.steps.take([forged, relabelled], from: alex.replica, now: Self.now, calendar: Self.calendar)
        #expect(alex.showing().isEmpty)
        // And none of that stops the real one.
        alex.steps.take([good], from: alex.replica, now: Self.now, calendar: Self.calendar)
        #expect(alex.showing() == [6_200])
    }

    @Test func anEnvelopeReadsBackAsTheHomeWouldHoldIt() async throws {
        var (sam, _) = try await Self.phones()
        let letters = try sam.seal(Self.figure())
        let envelope = try #require(letters.first).envelope
        let back = try JSONDecoder().decode(StepsEnvelope.self, from: JSONEncoder().encode(envelope))
        let size = try JSONEncoder().encode(envelope).count
        #expect(back == envelope && size < 1_024)
        for bad in [#"{"v":2}"#, #"{"v":1,"mailbox":"ab","n":1,"until":"2027-01-16T00:00:00Z","key":"","box":""}"#, "[]"] {
            #expect(throws: (any Error).self) { try JSONDecoder().decode(StepsEnvelope.self, from: Data(bad.utf8)) }
        }
    }

    // MARK: Replay

    @Test func anOldOneIsNeverTakenForANewOne() async throws {
        var (sam, alex) = try await Self.phones()
        let first = try sam.seal(Self.figure(3_000)), second = try sam.seal(Self.figure(6_200, at: Self.hours(4)), at: Self.hours(4))
        alex.take(second, at: Self.hours(4))
        alex.take(first, at: Self.hours(5))
        alex.take(second, at: Self.hours(5))
        #expect(alex.showing(at: Self.hours(5)) == [6_200])
        // Cleared here, the same envelope doesn't bring it back. The next one does.
        alex.steps.clearHeard()
        alex.take(second, at: Self.hours(5))
        #expect(alex.showing(at: Self.hours(5)).isEmpty)
        alex.take(try sam.seal(Self.figure(7_000, at: Self.hours(6)), at: Self.hours(6)), at: Self.hours(6))
        #expect(alex.showing(at: Self.hours(6)) == [7_000])
        // Two in the same second still count up.
        let one = try sam.seal(Self.figure(7_100, at: Self.hours(6)), at: Self.hours(6)), two = try sam.seal(Self.figure(7_200, at: Self.hours(6)), at: Self.hours(6))
        #expect(one[0].envelope.counter < two[0].envelope.counter)
    }

    // MARK: Midnight

    @Test func everythingHeardGoesAtMidnight() async throws {
        var (sam, alex) = try await Self.phones()
        let letters = try sam.seal(Self.figure())
        #expect(letters.first?.envelope.until == Self.midnight)
        alex.take(letters)
        let late = Self.midnight.addingTimeInterval(-1)
        #expect(alex.showing(at: late) == [6_200] && !alex.steps.heard.isEmpty)
        // Not shown from midnight, and deleted at the first look after it.
        #expect(alex.showing(at: Self.midnight).isEmpty)
        alex.steps.tidy(alex.replica, now: Self.midnight)
        #expect(alex.steps.heard.isEmpty)
        // Yesterday's, arriving late, isn't taken in, even at a phone that never saw it.
        var other = Phone(replica: alex.replica)
        other.steps.setReceives(true)
        other.take(letters, at: Self.midnight)
        #expect(other.steps.heard.isEmpty)
        // Nor is a figure read yesterday sent today.
        let stale = try sam.seal(Self.figure(), at: Self.midnight.addingTimeInterval(60))
        #expect(stale.isEmpty)
    }

    @Test func nothingIsKeptPastThisPhonesOwnMidnightWhateverItSays() async throws {
        let (sam, alex) = try await Self.phones()
        let pair = try sam.replica.stepsPair(with: #require(sam.replica.stepsPeers.first))
        for (ahead, isTaken) in [(20.0, true), (30.0, false)] {
            var phone = alex
            let envelope = try pair.seal(StepsMessage(steps: Self.figure()), day: "2027-01-15", counter: 1, until: Self.hours(ahead))
            phone.steps.take([envelope], from: phone.replica, now: Self.now, calendar: Self.calendar)
            #expect(phone.steps.heard.isEmpty != isTaken)
            #expect(phone.showing(at: Self.midnight).isEmpty)
        }
        // Figures no honest phone sends.
        for bad in [Self.figure(0), Self.figure(900_000), Self.figure(goal: 5), Self.figure(days: 9), Self.figure(at: Self.hours(3))] {
            var phone = alex
            let envelope = try pair.seal(StepsMessage(steps: bad), day: "2027-01-15", counter: 1, until: Self.midnight)
            phone.steps.take([envelope], from: phone.replica, now: Self.now, calendar: Self.calendar)
            #expect(phone.steps.heard.isEmpty)
        }
    }

    // MARK: Stopping

    @Test func stoppingTellsTheOtherPhoneToDeleteIt() async throws {
        var (sam, alex) = try await Self.phones()
        let shared = try sam.seal(Self.figure())
        alex.take(shared)
        sam.steps.share(with: alex.member, false, in: sam.replica)
        #expect(sam.steps.sharingWith.isEmpty && sam.steps.isActive(now: Self.now), "There is still something to take back")
        let stop = try sam.seal(Self.figure(), at: Self.hours(1))
        #expect(stop.count == 1)
        alex.take(stop, at: Self.hours(1))
        #expect(alex.steps.heard.isEmpty)
        // The one before, out of an old copy, doesn't bring it back.
        alex.take(shared, at: Self.hours(2))
        #expect(alex.steps.heard.isEmpty)
        // After midnight there is nothing left to tell.
        #expect(!sam.steps.isActive(now: Self.midnight))
        let after = try sam.seal(nil, at: Self.midnight.addingTimeInterval(60))
        #expect(after.isEmpty)
    }

    /// Health numbers put out of sight, or steps switched off: nothing to share, and what was told is taken back.
    @Test func withNoFigureToShareTheLastOneIsTakenBack() async throws {
        var (sam, alex) = try await Self.phones()
        alex.take(try sam.seal(Self.figure()))
        alex.take(try sam.seal(nil, at: Self.hours(1)), at: Self.hours(1))
        #expect(alex.steps.heard.isEmpty && sam.steps.sharingWith == [alex.member])
        alex.take(try sam.seal(Self.figure(6_400, at: Self.hours(2)), at: Self.hours(2)), at: Self.hours(2))
        #expect(alex.showing(at: Self.hours(2)) == [6_400])
    }

    @Test func lookingAwayOrLeavingTheFamilyForgetsIt() async throws {
        var (sam, alex) = try await Self.phones()
        alex.take(try sam.seal(Self.figure()))
        var away = alex
        away.steps.setReceives(false)
        #expect(away.steps.heard.isEmpty)
        alex.steps.share(with: sam.member, true, in: alex.replica)
        alex.steps.tidy(nil, now: Self.now)
        #expect(alex.steps.heard.isEmpty && alex.steps.sharingWith.isEmpty && !alex.steps.receives)
        // Sam takes Alex out: nothing more is sealed for Alex's phone, and nothing from it is opened.
        try sam.replica.remove(alex.member, now: Self.now)
        let letters = try sam.seal(Self.figure(), at: Self.hours(1))
        #expect(letters.isEmpty && sam.steps.sharingWith.isEmpty)
    }

    @Test func theWeeksDaysGoOnlyIfChosen() async throws {
        var (sam, alex) = try await Self.phones()
        sam.steps.shareDays(with: alex.member, true)
        alex.take(try sam.seal(Self.figure()))
        #expect(alex.steps.heard.first?.steps.daysReached == 3)
        sam.steps.share(with: alex.member, false, in: sam.replica)
        #expect(sam.steps.sharingDaysWith.isEmpty)
        sam.steps.shareDays(with: alex.member, true)
        #expect(sam.steps.sharingDaysWith.isEmpty, "Not without sharing the steps")
    }

    // MARK: Adults only

    @Test func neverWithAChildOrAboutOne() async throws {
        var (sam, _) = try await Self.phones(sharing: false)
        for child in sam.replica.children {
            let decision = sam.steps.share(with: child.id, true, in: sam.replica)
            #expect(decision != .allowed)
        }
        let me = sam.steps.share(with: sam.member, true, in: sam.replica), stranger = sam.steps.share(with: UUID(), true, in: sam.replica)
        #expect(me != .allowed && stranger != .allowed && sam.steps == .off)
        #expect(sam.replica.stepsAdults.map(\.name) == ["Alex"])
        #expect(sam.replica.stepsPeers.allSatisfy { peer in sam.replica.adults.contains { $0.id == peer.member } })
        // A figure put down to a child some other way has no line.
        let child = try #require(sam.replica.children.first)
        let made = StepsTogether.invented(4_000, goal: 5_000, days: 1, from: child.id, now: Self.now, calendar: Self.calendar)
        #expect(StepsRow.rows(mine: nil, together: made, members: sam.replica.members, profiles: .empty, now: Self.now).isEmpty)
        // The app asks only for the adult whose device it is.
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Steps.swift")
        #expect(app.contains("&& planPerson != nil") && app.contains("numbersHidden || planPerson == nil ? nil"))
    }

    // MARK: Never through iCloud

    @Test func iCloudIsRefused() throws {
        for sharer in [FamilyRules.Sharer.user, .assistant] {
            #expect(FamilyRules.mayShare(.steps, by: sharer) != .allowed && FamilyRules.mayShare(.health, by: sharer) != .allowed)
        }
        // There is no kind of shared item for them, so there is nothing the family's zone could hold.
        for kind in FamilyItemKind.allCases { #expect(!kind.rawValue.lowercased().contains("step") && FamilyRules.content(of: kind) != .steps) }
        // And nothing that talks to iCloud, or keeps one person's devices in step, names them.
        let cloud = try RepositoryRulesTests.swiftFiles(in: ["Shared/Sources"]).filter { $0.source.contains("CloudKit") }
        let sync = try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Family", "Sources/InglenookCore/Connector"])
        #expect(!cloud.isEmpty && !sync.isEmpty)
        for file in cloud + sync {
            for word in ["StepsLetter", "StepsEnvelope", "StepsCarrier", "SharedSteps", "stepsTogether"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
    }

    // MARK: Where it is kept

    static func heardVault() async throws -> (vault: Vault, replica: FamilyReplica) {
        var (sam, alex) = try await phones()
        alex.take(try sam.seal(figure(62_137)))
        var vault = Vault.fresh
        vault.stepsTogether = alex.steps
        return (vault, alex.replica)
    }

    @Test func neverInACopyAnotherDeviceOrOutsideTheLock() async throws {
        var (vault, _) = try await Self.heardVault()
        let whole = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(whole.contains("62137"))
        #expect(vault.forAnotherDevice().stepsTogether == .off)
        #expect(vault.restoring(.fresh).stepsTogether == vault.stepsTogether)
        #expect(OwnDeviceSection(rawValue: "stepsTogether") == nil)
        vault.briefing = BriefingSettings(level: .details)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let travels = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        let copied = String(decoding: try JSONEncoder().encode(vault.forAnotherDevice()), as: UTF8.self)
        for text in [outside, travels, copied] { #expect(!text.contains("62137")) }
        #expect(NeverOutside.Kind.allCases.contains(.health))
    }

    @Test func anOlderVaultOpensWithItOff() async throws {
        let (vault, _) = try await Self.heardVault()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().stepsTogether == vault.stepsTogether)
        json["stepsTogether"] = nil
        #expect(try opened().stepsTogether == .off)
        json["stepsTogether"] = "later"
        #expect(try opened().stepsTogether == .off)
        json["stepsTogether"] = ["receives": "maybe", "heard": [["member": 7]]] as [String: Any]
        #expect(try opened().stepsTogether == .off)
    }

    /// A vault from when figures also went from phone to phone (30 Dec 2026): it opens with its choices, and its counts
    /// carry on, so an envelope from then isn't taken for a new one.
    @Test func aVaultFromWhenPhonesSpokeNearbyOpensAndCountsOn() async throws {
        var (sam, alex) = try await Self.phones()
        let before = try sam.seal(Self.figure())
        alex.take(before)
        func reopened(_ steps: StepsTogether) throws -> StepsTogether {
            var vault = Vault.fresh
            vault.stepsTogether = steps
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
            var kept = try #require(json["stepsTogether"] as? [String: Any])
            // The names it was written with then, and one this build doesn't know.
            #expect(Set(kept.keys) == ["receives", "sharingWith", "sharingDaysWith", "heard", "told", "counter", "highest"])
            kept["nearby"] = ["counter": 7]
            json["stepsTogether"] = kept
            return try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).stepsTogether
        }
        let samThen = sam.steps, alexThen = alex.steps
        sam.steps = try reopened(samThen)
        alex.steps = try reopened(alexThen)
        #expect(sam.steps == samThen && alex.steps == alexThen && alex.showing() == [6_200])
        alex.steps.clearHeard()
        alex.take(before)
        #expect(alex.showing().isEmpty)
        let after = try sam.seal(Self.figure(7_000))
        #expect(after[0].envelope.counter > before[0].envelope.counter)
        alex.take(after)
        #expect(alex.showing() == [7_000])
    }

    @Test func theBoardWidgetsNotificationsAndBrainsNeverNameThem() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "Shared/Brain", "ShareExtension",
                                                            "Sources/InglenookCore/Briefing", "Sources/InglenookCore/Brain"])
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") }
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).filter { $0.path.contains("Scheduler") || $0.path.contains("Nudges") }
        #expect(files.count > 10)
        for file in files {
            for word in ["StepsTogether", "stepsTogether", "SharedSteps", "StepsRow", "HomeAimsCard"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
        #expect(ToolDescriptor.all.allSatisfy { !$0.id.lowercased().contains("steps") })
    }

    // MARK: The words

    @Test func peopleAreInTheFamilysOrderAndNobodyIsMissingOutLoud() async throws {
        let (sam, alex) = try await Self.phones()
        var book = ProfileBook.empty
        let me = try book.addProfile(named: "Sam", now: Self.now)
        try FamilyMatch.add(#require(sam.replica.members.first { $0.id == alex.member }), to: &book, now: Self.now)
        book.owner = me.id
        func rows(_ mine: Int, _ theirs: Int) -> [StepsRow] {
            let heard = StepsTogether.invented(theirs, goal: 5_000, days: 2, from: alex.member, now: Self.now, calendar: Self.calendar)
            return StepsRow.rows(mine: Self.figure(mine), together: heard, members: sam.replica.members, profiles: book, now: Self.now)
        }
        // The same order whoever has walked further.
        #expect(rows(100, 9_000).map(\.name) == ["Sam", "Alex"] && rows(9_000, 100).map(\.name) == ["Sam", "Alex"])
        let both = rows(6_200, 5_100)
        #expect(both.map { StepsWords.count($0.steps) } == ["6,200 of 8,000", "5,100 of 5,000"])
        #expect(both.map(\.hasReached) == [false, true] && both.map(\.isYou) == [true, false])
        #expect(StepsWords.under(both[0], calendar: Self.calendar) == "Goal reached on 3 days this week")
        #expect(StepsWords.under(both[1], calendar: Self.calendar) == "As of 08:00. Goal reached on 2 days this week")
        // No days is said as nothing at all, and no goal as steps alone.
        let plain = StepsRow(id: UUID(), name: "Sam", steps: Self.figure(goal: nil, days: 0), isYou: true)
        #expect(StepsWords.under(plain, calendar: Self.calendar) == nil && StepsWords.count(plain.steps) == "6,200 steps" && plain.fraction == nil)
        // Someone who hasn't shared has no line.
        #expect(StepsRow.rows(mine: Self.figure(), together: .off, members: sam.replica.members, profiles: book, now: Self.now).map(\.name) == ["Sam"])
        for row in both {
            let words = [StepsWords.count(row.steps), StepsWords.under(row, calendar: Self.calendar) ?? "", StepsWords.reached].joined(separator: " ").lowercased()
            for word in ["only", "behind", "ahead", "winner", "first", "streak", "missed", "short", "should", "more than", "less than"] { #expect(!words.contains(word), "\(words)") }
        }
    }

    @Test func yourOwnFigureIsWorkedOutFromWhatHealthAnswered() throws {
        let start = MovementFigures.start(now: Self.now, calendar: Self.calendar)
        func day(_ back: Int) -> Date { Self.calendar.date(byAdding: .day, value: 6 - back, to: start)! }
        // The week began on whichever day this calendar starts it: the days before it don't count.
        let steps = Dictionary(uniqueKeysWithValues: (0...6).map { (day($0), $0 == 0 ? 6_200 : 9_000) })
        let figures = MovementFigures(now: Self.now, steps: steps, standHours: [:], calendar: Self.calendar)
        let week = try #require(Self.calendar.dateInterval(of: .weekOfYear, for: Self.now))
        let expected = (1...6).filter { day($0) >= week.start }.count
        let mine = try #require(SharedSteps(figures, goal: 8_000, now: Self.now, calendar: Self.calendar))
        #expect(mine.steps == 6_200 && mine.goal == 8_000 && mine.daysReached == expected && mine.readAt == Self.now)
        #expect(SharedSteps(figures, goal: nil, now: Self.now, calendar: Self.calendar)?.daysReached == nil)
        // No steps to show is nothing to share, never none done.
        let empty = MovementFigures(now: Self.now, steps: [:], standHours: [:], calendar: Self.calendar)
        #expect(SharedSteps(empty, goal: 8_000, now: Self.now, calendar: Self.calendar) == nil)
        // The fields there are: steps and the goal, and nothing else from Health.
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(mine)) as? [String: Any])
        #expect(Set(object.keys) == ["steps", "goal", "daysReached", "readAt"])
    }
}
