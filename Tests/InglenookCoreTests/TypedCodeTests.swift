import Foundation
import Testing
@testable import InglenookCore

// For tests that are about something else: approves as a person does, by typing the last ten digits.

extension OwnDeviceState {
    /// `code` is the whole code read on the new device.
    mutating func approve(_ join: OwnDevicePendingJoin, code: String) throws {
        try approve(join, typed: String(TypedCode.digits(code).suffix(TypedCode.length)))
    }
}

extension FamilyReplica {
    /// The new phone's digits are this phone's own when nothing has been slipped in. Not compared
    /// means nothing was typed.
    mutating func approve(_ join: FamilyPendingJoin, as approval: FamilyApproval, codeCompared: Bool, now: Date = Date()) throws {
        let code = codeCompared ? safetyCode(for: join) ?? "" : ""
        try approve(join, as: approval, typed: String(TypedCode.digits(code).suffix(TypedCode.length)), now: now)
    }
}

/// The safety code's rounds and cache, and the last ten digits typed on the device that approves.
/// Invented names only (rule 7).
@Suite("Typed safety code")
struct TypedCodeTests {
    static let code = "40312 59781 00456 71240 85156 37935 38096 02417"

    // MARK: Working the code out

    @Test func theSameDigitsInAnyOrderOfKeysAndOthersForTheOtherPurpose() throws {
        let keys = (0..<3).map { _ in FamilyDeviceKey().publicKey }
        for purpose in SealedKeyPurpose.allCases {
            let code = try FamilySafetyCode.groups(for: keys, purpose: purpose)
            // Asked again, in another order, and with a key twice: the same, from the cache.
            #expect(try FamilySafetyCode.groups(for: keys, purpose: purpose) == code)
            #expect(try FamilySafetyCode.groups(for: keys.reversed(), purpose: purpose) == code)
            #expect(try FamilySafetyCode.groups(for: keys + [keys[1]], purpose: purpose) == code)
            // And the same as working it out afresh.
            let sorted = keys.sorted { $0.lexicographicallyPrecedes($1) }
            #expect(FamilySafetyCode.derive(from: sorted, purpose: purpose) == code)
        }
        #expect(try FamilySafetyCode.groups(for: keys, purpose: .family) != FamilySafetyCode.groups(for: keys, purpose: .ownDevices))
    }

    /// Worked out separately with Python's hashlib, as the family's vector in `FamilyCryptoTests` is.
    @Test func ownDevicesVector() throws {
        let keys = [FamilyCryptoTests.bobPublic, FamilyCryptoTests.alicePublic]
        #expect(FamilySafetyCode.rounds == 5_200)
        #expect(try FamilySafetyCode.display(for: keys, purpose: .ownDevices) == "96460 42508 73150 36196 60039 14178 79015 53639")
    }

    @Test func theCacheWorksEachCodeOutOnceAndForgetsTheOldest() {
        let cache = SafetyCodeCache(limit: 2)
        let questions = (1...3).map { SafetyCodeCache.Question(purpose: .family, sortedKeys: [Data(repeating: UInt8($0), count: 32)]) }
        var worked = 0
        func ask(_ index: Int) -> [String] {
            cache.groups(for: questions[index]) {
                worked += 1
                return ["\(index)"]
            }
        }
        #expect(ask(0) == ["0"])
        #expect(ask(0) == ["0"])
        #expect(worked == 1)
        #expect(ask(1) == ["1"])
        #expect(ask(2) == ["2"])
        #expect(worked == 3)
        #expect(ask(2) == ["2"])
        #expect(ask(1) == ["1"])
        #expect(worked == 3)
        #expect(ask(0) == ["0"])
        #expect(worked == 4)
        // The same keys for the other purpose are another question.
        let other = SafetyCodeCache.Question(purpose: .ownDevices, sortedKeys: questions[0].sortedKeys)
        #expect(cache.groups(for: other) { ["other"] } == ["other"])
    }

    // MARK: Typing

    @Test func onlyTheLastTenDigitsMatch() {
        #expect(TypedCode.matches("3809602417", endOf: Self.code))
        #expect(TypedCode.matches("38096 02417", endOf: Self.code))
        #expect(TypedCode.matches(" 38 09 60 24 17 ", endOf: Self.code))
        // Digits from an Arabic keyboard.
        #expect(TypedCode.matches("٣٨٠٩٦ ٠٢٤١٧", endOf: Self.code))
        for wrong in ["", "02417", "380960241", "38096024170", "3809602418", "2809602417", "0241738096", "4031259781",
                      Self.code, "abcdefghij"] {
            #expect(!TypedCode.matches(wrong, endOf: Self.code), "\(wrong)")
        }
        #expect(!TypedCode.matches("", endOf: ""))
        #expect(TypedCode.isComplete("38096 02417"))
        #expect(!TypedCode.isComplete("38096 0241"))
    }

    @Test func theShownPartLeavesOutWhatIsTyped() {
        #expect(TypedCode.shownPart(of: Self.code) == "40312 59781 00456 71240 85156 37935")
        #expect(TypedCode.spoken("40312 59781") == "4 0 3 1 2, 5 9 7 8 1")
    }

    @Test func triesReadBackAndNeverFailToOpen() throws {
        let id = UUID()
        var tries = CodeTries()
        #expect(tries.check("1111111111", endOf: Self.code, for: id) == .wrong(left: 4))
        // Not ten digits is a slip, not a try.
        #expect(tries.check("38096", endOf: Self.code, for: id) == .incomplete)
        #expect(tries.count(for: id) == 1)
        #expect(tries.count(for: UUID()) == 0)
        let again = try JSONDecoder().decode(CodeTries.self, from: JSONEncoder().encode(tries))
        #expect(again == tries)
        for odd in ["[]", "\"five\"", "{\"a\":\"b\"}", "7"] {
            #expect(try JSONDecoder().decode(CodeTries.self, from: Data(odd.utf8)) == CodeTries())
        }
        // The right digits clear the count.
        #expect(tries.check("38096 02417", endOf: Self.code, for: id) == .matches)
        #expect(tries.count(for: id) == 0)
    }

    // MARK: One person's own devices

    /// Sam's iPhone, in step, with a request waiting from Sam's iPad.
    static func asking(_ zone: FakePrivateZone) async throws -> (phone: OwnDevicesTests.Device, pad: OwnDevicesTests.Device) {
        var phone = OwnDevicesTests.Device("Sam's iPhone", zone: zone, vault: OwnDevicesTests.samsVault())
        var pad = OwnDevicesTests.Device("Sam's iPad", zone: zone)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        return (phone, pad)
    }

    static func lastTen(_ code: String) -> String { code.split(separator: " ").suffix(2).joined(separator: " ") }
    static func wrongTen(_ code: String) -> String { lastTen(code) == "11111 11111" ? "22222 22222" : "11111 11111" }

    @Test func theApprovingDeviceShowsSixGroupsAndTakesTheRestFromTheNewOne() async throws {
        var (phone, pad) = try await Self.asking(FakePrivateZone(account: "sam"))
        let join = try #require(phone.state.pendingJoins.first)
        let padCode = try #require(pad.state.safetyCode)
        let shown = try #require(phone.state.codeToCompare(for: join))
        #expect(shown.split(separator: " ").count == 6)
        #expect(padCode == shown + " " + Self.lastTen(padCode))
        // What the approving device shows is not enough to approve.
        #expect(throws: OwnDeviceError.self) { try phone.vault.ownDevices!.approve(join, typed: shown) }
        #expect(throws: OwnDeviceError.self) { try phone.vault.ownDevices!.approve(join, typed: String(shown.suffix(11))) }
        #expect(throws: OwnDeviceError.self) { try phone.vault.ownDevices!.approve(join, typed: "") }
        #expect(phone.state.otherDevices.isEmpty)
        try phone.vault.ownDevices!.approve(join, typed: Self.lastTen(padCode))
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(padCode)
        #expect(confirmed)
        try await phone.sync()
        try await pad.sync()
        #expect(pad.state.phase == .member)
        #expect(phone.state.codeTries == CodeTries())
    }

    @Test func fiveWrongTriesDeclineTheRequestEvenAcrossRelaunches() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.asking(zone)
        let join = try #require(phone.state.pendingJoins.first)
        let padCode = try #require(pad.state.safetyCode)
        for left in [4, 3, 2, 1] {
            #expect(throws: OwnDeviceError.refused(TypedCode.wrong(left: left))) {
                try phone.vault.ownDevices!.approve(join, typed: Self.wrongTen(padCode))
            }
            #expect(phone.state.pendingJoins == [join])
            // Closed and opened again: the count carries on.
            phone.vault.ownDevices = try JSONDecoder().decode(OwnDeviceState.self, from: JSONEncoder().encode(phone.state))
        }
        #expect(throws: OwnDeviceError.refused(OwnDeviceState.triesSpent)) {
            try phone.vault.ownDevices!.approve(join, typed: Self.wrongTen(padCode))
        }
        #expect(phone.state.pendingJoins.isEmpty)
        // Too late for the right digits, from a screen still showing the request.
        #expect(throws: OwnDeviceError.refused(OwnDeviceState.triesSpent)) {
            try phone.vault.ownDevices!.approve(join, typed: Self.lastTen(padCode))
        }
        #expect(phone.state.otherDevices.isEmpty)
        try await phone.sync()
        #expect(await zone.records["join.\(join.deviceID.uuidString)"] == nil)

        // The same request sent again stays declined.
        await zone.plant(try OwnDeviceJoin.make(deviceID: join.deviceID, publicKey: join.publicKey, name: join.name,
                                                to: [phone.state.deviceID: phone.state.publicKey]).cloudRecord)
        try await phone.sync()
        #expect(phone.state.pendingJoins.isEmpty)

        // Switched off and on, the iPad asks afresh, with a new code and five more tries.
        pad = OwnDevicesTests.Device("Sam's iPad", zone: zone)
        try await pad.sync()
        try await phone.sync()
        let fresh = try #require(phone.state.pendingJoins.first)
        let freshCode = try #require(pad.state.safetyCode)
        #expect(freshCode != padCode)
        try phone.vault.ownDevices!.approve(fresh, typed: Self.lastTen(freshCode))
    }

    @Test func aStateWithUnreadableTriesStillOpens() async throws {
        let (phone, _) = try await Self.asking(FakePrivateZone(account: "sam"))
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(phone.state)) as? [String: Any])
        object["codeTries"] = "not a count"
        let odd = try JSONDecoder().decode(OwnDeviceState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(odd.isInStep)
        #expect(odd.codeTries == CodeTries())
        object["codeTries"] = nil
        let older = try JSONDecoder().decode(OwnDeviceState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.isInStep)
        #expect(older.codeTries == CodeTries())
    }

    // MARK: A family

    /// Sam's phone, with a request waiting from Robin's.
    static func robinAsks() async throws -> (sam: FakePhone, robin: FakePhone) {
        let cloud = FakeICloud(owner: "sam")
        var sam = FakePhone(replica: try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone"),
                            client: cloud.client("sam"))
        await sam.sync()
        await cloud.accept("robin")
        var robin = FakePhone(replica: FamilyReplica.joining(memberName: "Robin", deviceName: "Robin's iPhone"),
                              client: cloud.client("robin"))
        await robin.sync()
        try robin.replica.requestToJoin()
        await robin.sync()
        await sam.sync()
        return (sam, robin)
    }

    @Test func theFamilysPhoneTakesTheLastTenDigitsFromTheJoiningOne() async throws {
        var (sam, robin) = try await Self.robinAsks()
        let join = try #require(sam.replica.pendingJoins.first)
        let robinCode = try #require(robin.replica.safetyCode)
        let shown = try #require(sam.replica.codeToCompare(for: join))
        #expect(robinCode == shown + " " + Self.lastTen(robinCode))
        #expect(throws: FamilyReplicaError.refused(TypedCode.incomplete)) {
            try sam.replica.approve(join, as: .newAdult(.blue), typed: "12345")
        }
        #expect(throws: FamilyReplicaError.refused(TypedCode.wrong(left: 4))) {
            try sam.replica.approve(join, as: .newAdult(.blue), typed: Self.wrongTen(robinCode))
        }
        #expect(sam.replica.adults.count == 1)
        try sam.replica.approve(join, as: .newAdult(.blue), typed: Self.lastTen(robinCode))
        let confirmed = robin.replica.confirmSafetyCode(robinCode)
        #expect(confirmed)
        await sam.sync()
        await robin.sync()
        #expect(robin.replica.phase == .member)
        #expect(sam.replica.adults.count == 2)
    }

    @Test func fiveWrongTriesTurnAFamilyRequestDown() async throws {
        var (sam, robin) = try await Self.robinAsks()
        let join = try #require(sam.replica.pendingJoins.first)
        let robinCode = try #require(robin.replica.safetyCode)
        for left in [4, 3, 2, 1] {
            #expect(throws: FamilyReplicaError.refused(TypedCode.wrong(left: left))) {
                try sam.replica.approve(join, as: .newAdult(.blue), typed: Self.wrongTen(robinCode))
            }
            sam.replica = try JSONDecoder().decode(FamilyReplica.self, from: JSONEncoder().encode(sam.replica))
        }
        #expect(throws: FamilyReplicaError.refused(FamilyReplica.triesSpent)) {
            try sam.replica.approve(join, as: .newAdult(.blue), typed: Self.wrongTen(robinCode))
        }
        #expect(sam.replica.pendingJoins.isEmpty)
        #expect(throws: FamilyReplicaError.refused(FamilyReplica.triesSpent)) {
            try sam.replica.approve(join, as: .newAdult(.blue), typed: Self.lastTen(robinCode))
        }
        #expect(sam.replica.adults.count == 1)
        await sam.sync()
        // The joining phone sends its request again at each sync: it stays turned down.
        try robin.replica.requestToJoin()
        await robin.sync()
        await sam.sync()
        #expect(sam.replica.pendingJoins.isEmpty)
    }

    @Test func aFamilyWithUnreadableTriesStillOpens() async throws {
        let (sam, _) = try await Self.robinAsks()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sam.replica)) as? [String: Any])
        // From before there was a count.
        #expect(object["codeTries"] == nil)
        object["codeTries"] = "not a count"
        let odd = try JSONDecoder().decode(FamilyReplica.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(odd.phase == .member)
        #expect(odd.pendingJoins.count == 1)
    }
}
