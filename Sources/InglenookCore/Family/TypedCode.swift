import Foundation

// Comparing the safety code, for one person's own devices and for a family (`FamilySafetyCode`).
//
// - The new device shows all 40 digits.
// - The device that approves it shows only the first six groups, and the person types the last two
//   from the new device's screen. What they type is checked against the code worked out here, so an
//   approval always carries something read from the other screen.
// - Five wrong tries turn a request down (`CodeTries`).

/// The last two groups of a safety code, as a person types them.
public enum TypedCode {
    /// How many groups are typed rather than shown.
    static let groupCount = 2
    /// Ten digits.
    public static let length = groupCount * FamilySafetyCode.digitsPerGroup

    /// The digits in what was typed, as 0 to 9 whatever keyboard they came from. Spaces and
    /// anything else are left out.
    static func digits(_ text: String) -> String {
        text.compactMap { character in
            guard let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
            return String(value)
        }.joined()
    }

    /// Whether there are ten digits to check. The screens wait for it before offering the button.
    public static func isComplete(_ typed: String) -> Bool { digits(typed).count == length }

    /// What the approving device shows: every group but the ones to type.
    static func shownPart(of code: String) -> String {
        code.split(separator: " ").dropLast(groupCount).joined(separator: " ")
    }

    /// For VoiceOver, a digit at a time with a pause between groups: "4 0 3 1 2, 5 9 7 8 1". Read
    /// as whole numbers the groups are hard to compare.
    public static func spoken(_ code: String) -> String {
        code.split(separator: " ").map { group in
            group.map { String($0) }.joined(separator: " ")
        }.joined(separator: ", ")
    }

    /// Whether the typed digits are the end of this code. Every digit is looked at whatever the
    /// first ones were, so the time taken says nothing about which were right.
    static func matches(_ typed: String, endOf code: String) -> Bool {
        let given = Array(digits(typed).utf8)
        let expected = Array(digits(code).suffix(length).utf8)
        guard given.count == length, expected.count == length else { return false }
        var difference: UInt8 = 0
        for index in 0..<length { difference |= given[index] ^ expected[index] }
        return difference == 0
    }

    static let incomplete = "Type all ten digits: the last two groups of the code on the new device."

    static func wrong(left: Int) -> String {
        "Those digits aren't the ones expected, so nothing was approved. Check the new device's screen and type them again. "
            + (left == 1 ? "1 try left." : "\(left) tries left.")
    }
}

/// Wrong tries at typing a code, by the asking device's id. Kept with the state in the vault, so
/// closing Inglenook doesn't start the count again. A device that asks afresh has a new id, and a
/// new count. A request that was turned down and is sent again unchanged keeps its old one.
struct CodeTries: Codable, Sendable, Equatable {
    /// Wrong tries before a request is turned down.
    static let limit = 5

    enum Answer: Equatable {
        case matches
        /// Not ten digits, so not counted as a try.
        case incomplete
        case wrong(left: Int)
        /// No tries left: the request is turned down.
        case spent
    }

    private var wrong: [String: Int] = [:]

    init() {}

    /// Anything unreadable counts as no tries yet, so it never costs the rest of the state.
    init(from decoder: Decoder) throws {
        wrong = (try? decoder.singleValueContainer().decode([String: Int].self)) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrong)
    }

    func count(for device: UUID) -> Int { wrong[device.uuidString] ?? 0 }
    func isSpent(for device: UUID) -> Bool { count(for: device) >= Self.limit }

    mutating func check(_ typed: String, endOf code: String, for device: UUID) -> Answer {
        guard !isSpent(for: device) else { return .spent }
        guard TypedCode.isComplete(typed) else { return .incomplete }
        guard !TypedCode.matches(typed, endOf: code) else {
            wrong[device.uuidString] = nil
            return .matches
        }
        wrong[device.uuidString] = count(for: device) + 1
        return isSpent(for: device) ? .spent : .wrong(left: Self.limit - count(for: device))
    }
}

extension OwnDeviceState {
    static let triesSpent = "That was five wrong tries, so the request was declined. If it's your device, switch Keep my devices in step off and on again there. It then asks again with a new code."

    /// What this device shows beside a request: the first six groups of the code. The last two are
    /// typed from the new device, so they are never on this screen.
    public func codeToCompare(for join: OwnDevicePendingJoin) -> String? {
        safetyCode(for: join).map(TypedCode.shownPart)
    }

    /// Throws unless `typed` is the last ten digits of this device's code for the request. A wrong
    /// try is counted, and the fifth declines the request, so the caller keeps this state either way.
    mutating func checkTyped(_ typed: String, for join: OwnDevicePendingJoin) throws {
        guard let code = safetyCode(for: join) else { throw OwnDeviceError.refused(TypedCode.incomplete) }
        switch codeTries.check(typed, endOf: code, for: join.deviceID) {
        case .matches: return
        case .incomplete: throw OwnDeviceError.refused(TypedCode.incomplete)
        case .wrong(let left): throw OwnDeviceError.refused(TypedCode.wrong(left: left))
        case .spent:
            decline(join)
            throw OwnDeviceError.refused(Self.triesSpent)
        }
    }
}

extension FamilyReplica {
    static let triesSpent = "That was five wrong tries, so the request was turned down. If it was them, they can tap Stop joining on their phone and open the invite again. It then asks again with a new code."

    /// What this phone shows beside a request: the first six groups of the code. The last two are
    /// typed from the new phone, so they are never on this screen.
    public func codeToCompare(for join: FamilyPendingJoin) -> String? {
        safetyCode(for: join).map(TypedCode.shownPart)
    }

    /// Throws unless `typed` is the last ten digits of this phone's code for the request. A wrong
    /// try is counted, and the fifth turns the request down, so the caller keeps this replica either way.
    mutating func checkTyped(_ typed: String, for join: FamilyPendingJoin) throws {
        guard let code = safetyCode(for: join) else { throw FamilyReplicaError.refused(TypedCode.incomplete) }
        var tries = codeTries ?? CodeTries()
        let answer = tries.check(typed, endOf: code, for: join.deviceID)
        codeTries = tries
        switch answer {
        case .matches: return
        case .incomplete: throw FamilyReplicaError.refused(TypedCode.incomplete)
        case .wrong(let left): throw FamilyReplicaError.refused(TypedCode.wrong(left: left))
        case .spent:
            decline(join)
            throw FamilyReplicaError.refused(Self.triesSpent)
        }
    }

    func hasTriesLeft(_ device: UUID) -> Bool { codeTries?.isSpent(for: device) != true }
}
