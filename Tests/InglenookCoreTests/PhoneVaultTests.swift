import Foundation
@testable import InglenookCore
import Testing

/// A vault saved by an earlier build opens in this one with nothing lost. `PhoneVault.eca0488` was
/// written by that commit's own code, with something in every part of it, and every name in it is
/// invented. A part this build can't read opens empty rather than stopping the vault, so a loss would
/// otherwise be silent: here each value in the old file is looked for in the file this build saves.
@Suite("A vault from an earlier build") struct PhoneVaultTests {
    private static let saved = Data(base64Encoded: PhoneVault.eca0488) ?? Data()

    /// What is expected to read differently, by path.
    private static let changed: Set<String> = [
        // An action waiting for a tap is given a new id each time it is read.
        "keptThread.pending[0].action.id",
    ]

    @Test func everythingInItIsStillThere() throws {
        let vault = try JSONDecoder().decode(Vault.self, from: Self.saved)
        let before = try #require(try JSONSerialization.jsonObject(with: Self.saved) as? [String: Any])
        let after = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        // The file holds something for every part of the vault that build had.
        #expect(before.count == 41)
        let lost = Self.missing(before, in: after, at: "").filter { !Self.changed.contains($0) }
        #expect(lost.isEmpty, "Lost on opening: \(lost.joined(separator: ", "))")
    }

    @Test func thePartsPeopleWouldMissReadAsTheyWere() throws {
        let vault = try JSONDecoder().decode(Vault.self, from: Self.saved)
        #expect(vault.profiles.people.map(\.name) == ["Robin", "Percy"])
        #expect(vault.profiles.people.last?.allergies.map(\.text) == ["nuts"])
        #expect(vault.profiles.ownerProfile?.name == "Robin")
        #expect(vault.memory.count == 2)
        #expect(vault.skills.map(\.status) == [.approved, .paused])
        #expect(vault.checkIns.count == 2)
        #expect(vault.checkInLog.entries.count == 2)
        #expect(vault.meals.recipes.map(\.title) == ["Cottage pie"])
        #expect(vault.meals.plan.meal(on: "2026-12-22", at: .dinner)?.dishes.first?.swaps.first?.title == "Veggie pie")
        #expect(vault.meals.list.items.count == 2)
        #expect(vault.stars.total(for: "Percy") == 5)
        #expect(vault.brainKey(for: .claude) == "sk-invented-123")
        #expect(vault.keptThread?.pending.count == 1)
    }

    /// Opening it gives a brain, a source or an action nothing it didn't have.
    @Test func openingItSwitchesNothingOn() throws {
        let vault = try JSONDecoder().decode(Vault.self, from: Self.saved)
        #expect(vault.policy.grant(for: .calendar).approvals["calendar.delete"] == .never)
        #expect(vault.policy.learning.mode(for: .email) == .off)
        #expect(vault.policy.grant(for: .webSearch).access == .off)
        #expect(!vault.webSearchOn)
        #expect(vault.app.look == .standard)
        #expect(vault.voice.madeVoice == nil)
    }

    /// Saved, sealed and opened again by this build, it is the same vault.
    @Test func itSealsAndOpensAgain() throws {
        let vault = try JSONDecoder().decode(Vault.self, from: Self.saved)
        let key = VaultCrypto.newKey()
        let again = try VaultCrypto.open(VaultCrypto.seal(vault, key: key), key: key)
        #expect(again.profiles == vault.profiles)
        #expect(again.meals == vault.meals)
        #expect(again.stars == vault.stars)
        #expect(again.checkInLog == vault.checkInLog)
        #expect(again.policy == vault.policy)
    }

    /// The paths of every value in `old` that `new` doesn't hold. New keys are fine. A list may come
    /// back in another order, as a set does, but every item must be there.
    static func missing(_ old: Any, in new: Any?, at path: String) -> [String] {
        guard let new else { return [path] }
        if let old = old as? [String: Any] {
            guard let new = new as? [String: Any] else { return [path] }
            return old.keys.sorted().flatMap { key -> [String] in
                // A null and a missing key say the same thing.
                if old[key] is NSNull, new[key] == nil { return [] }
                return missing(old[key]!, in: new[key], at: path.isEmpty ? key : "\(path).\(key)")
            }
        }
        if let old = old as? [Any] {
            guard let new = new as? [Any] else { return [path] }
            return old.enumerated().flatMap { index, item -> [String] in
                let here = "\(path)[\(index)]"
                let inPlace = missing(item, in: index < new.count ? new[index] : nil, at: here)
                if inPlace.isEmpty || new.contains(where: { missing(item, in: $0, at: here).isEmpty }) { return [] }
                return inPlace
            }
        }
        if let old = old as? NSNumber, let new = new as? NSNumber {
            return abs(old.doubleValue - new.doubleValue) < 0.000_001 ? [] : [path]
        }
        if let old = old as? String { return old == new as? String ? [] : [path] }
        if old is NSNull { return new is NSNull ? [] : [path] }
        return [path]
    }

    @Test func theCheckItselfFindsALoss() {
        #expect(Self.missing(["a": 1, "b": ["x", "y"]], in: ["a": 1, "b": ["y", "x"], "c": 2], at: "").isEmpty)
        #expect(Self.missing(["a": ["b": "x"]], in: ["a": [String: Any]()], at: "") == ["a.b"])
        #expect(Self.missing(["a": ["x", "y"]], in: ["a": ["x"]], at: "") == ["a[1]"])
        #expect(Self.missing(["a": "x"], in: ["a": "z"], at: "") == ["a"])
    }
}
