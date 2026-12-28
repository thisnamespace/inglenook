#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
@testable import InglenookCore
import Testing

/// What opening the sealed files gives, and what may be written after. Names and data are invented.
@Suite("Opening the vault's files") struct VaultOpeningTests {
    static let key = VaultCrypto.newKey()

    static func vault(_ names: [String] = ["Sam", "Ella"]) -> Vault {
        var vault = Vault.fresh
        vault.profiles = ProfileBook(people: names.map { FamilyProfile(name: $0) })
        vault.collections = CollectionBook(collections: [
            ItemCollection(name: "Brickworld", owner: "Ella", items: [CollectionItem(name: "Orchid", state: .have)]),
            ItemCollection(name: "Stickers", owner: "Ella", items: [CollectionItem(name: "Fox", state: .want)])
        ])
        return vault
    }

    /// The vault's JSON with a change made to it, sealed as a file would be.
    static func sealed(_ vault: Vault, _ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> Data {
        var fields = try #require(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(vault)).fields)
        change(&fields)
        let plain = try JSONEncoder().encode(JSONValue.object(fields))
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key), authenticating: VaultCrypto.header)
        return VaultCrypto.header + (try #require(box.combined))
    }

    /// The first person, or collection, as a later version might write it: this one can't read it.
    static func spoil(_ section: String, _ list: String) -> (inout [String: JSONValue]) -> Void {
        { fields in
            guard case .object(var book)? = fields[section], case .array(var items)? = book[list], case .object(var first)? = items.first else { return }
            first["name"] = .object(["later": .bool(true)])
            items[0] = .object(first)
            book[list] = .array(items)
            fields[section] = .object(book)
        }
    }

    @Test func nothingThereIsAFreshVault() throws {
        let opened = try VaultOpening.open(.init(current: nil), key: Self.key)
        #expect(opened.vault == .fresh && opened.putAside == nil && opened.keepAsPrevious == nil && !opened.needsSaving)
    }

    @Test func aWholeVaultOpensAndIsKeptAsThePreviousOne() throws {
        let file = try VaultCrypto.seal(Self.vault(), key: Self.key)
        let opened = try VaultOpening.open(.init(current: file), key: Self.key)
        #expect(opened.vault.profiles.people.map(\.name) == ["Sam", "Ella"] && opened.vault.collections.collections.count == 2)
        #expect(opened.keepAsPrevious == file && opened.putAside == nil && !opened.needsSaving && opened.vault.unreadSections.isEmpty)
    }

    /// The audit's first finding: a later format is not a lost key, so nothing may offer to erase it.
    @Test func aLaterFormatOrVersionIsNeverCalledLost() throws {
        var later = try VaultCrypto.seal(Self.vault(), key: Self.key)
        later[later.startIndex + 7] = VaultCrypto.format + 1
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: later), key: Self.key) }
        // Whatever the key: this version can't tell a right one for a format it doesn't know.
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: later), key: VaultCrypto.newKey()) }
        let version = try Self.sealed(Self.vault()) { $0["version"] = .int(Int64(Vault.currentVersion + 1)) }
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: version), key: Self.key) }
    }

    /// The audit's second: one person or collection that can't be read never costs the rest, and the file
    /// is put aside before anything can be saved over it.
    @Test func whatCannotBeReadIsPutAsideNotLost() throws {
        for (section, list) in [("profiles", "people"), ("collections", "collections")] {
            let file = try Self.sealed(Self.vault(), Self.spoil(section, list))
            let opened = try VaultOpening.open(.init(current: file), key: Self.key)
            #expect(opened.vault.unreadSections == [section])
            #expect(opened.putAside == file && opened.keepAsPrevious == nil)
            #expect(opened.vault.profiles.people.count == (section == "profiles" ? 1 : 2))
            #expect(opened.vault.collections.collections.count == (section == "collections" ? 1 : 2))
            // The next unlock finds a copy already aside, and doesn't write over it.
            let next = try VaultOpening.open(.init(current: file, setAside: file), key: Self.key)
            #expect(next.putAside == nil)
        }
    }

    @Test func aVersionThatCanReadItBringsItBack() throws {
        // What the older version saved: one person of two, one more added since, and one collection.
        let whole = Self.vault()
        var since = whole
        since.profiles = ProfileBook(people: [whole.profiles.people[1], FamilyProfile(name: "Robin")])
        since.collections = CollectionBook(collections: [whole.collections.collections[1]])
        since.unreadSections = ["collections", "profiles"]
        let opened = try VaultOpening.open(.init(current: VaultCrypto.seal(since, key: Self.key), setAside: VaultCrypto.seal(whole, key: Self.key)), key: Self.key)
        #expect(Set(opened.vault.profiles.people.map(\.name)) == ["Sam", "Ella", "Robin"])
        #expect(Set(opened.vault.collections.collections.map(\.name)) == ["Brickworld", "Stickers"])
        #expect(opened.vault.unreadSections.isEmpty && opened.dropSetAside && opened.needsSaving)
    }

    @Test func realPeopleTakeThePlaceOfTheEmptyMe() throws {
        let whole = Self.vault()
        var since = whole
        since.profiles = .empty
        since.profiles.ensureOwner()
        since.unreadSections = ["profiles"]
        let opened = try VaultOpening.open(.init(current: VaultCrypto.seal(since, key: Self.key), setAside: VaultCrypto.seal(whole, key: Self.key)), key: Self.key)
        #expect(Set(opened.vault.profiles.people.map(\.name)) == ["Sam", "Ella"])
    }

    @Test func aCopyStillUnreadableStaysAside() throws {
        let aside = try Self.sealed(Self.vault(), Self.spoil("profiles", "people"))
        var since = Self.vault(["Ella"])
        since.unreadSections = ["profiles"]
        let opened = try VaultOpening.open(.init(current: VaultCrypto.seal(since, key: Self.key), setAside: aside), key: Self.key)
        #expect(!opened.dropSetAside && opened.vault.unreadSections == ["profiles"] && opened.vault.profiles.people.count == 1)
    }

    @Test func aDamagedVaultOpensAsTheOneBefore() throws {
        let before = try VaultCrypto.seal(Self.vault(), key: Self.key)
        var damaged = before
        damaged[damaged.endIndex - 20] ^= 0x01
        let opened = try VaultOpening.open(.init(current: damaged, previous: before), key: Self.key)
        #expect(opened.usedPrevious && opened.needsSaving && opened.putAside == damaged)
        #expect(opened.vault.profiles.people.count == 2)
        // With no earlier one, or with another key, it can't be opened.
        #expect(throws: VaultError.cannotOpen) { try VaultOpening.open(.init(current: damaged), key: Self.key) }
        #expect(throws: VaultError.cannotOpen) { try VaultOpening.open(.init(current: before, previous: before), key: VaultCrypto.newKey()) }
    }

    @Test func whatTheDiskRefusedAtALockIsOpenedAndSaved() throws {
        let old = try VaultCrypto.seal(Self.vault(["Sam"]), key: Self.key), new = try VaultCrypto.seal(Self.vault(), key: Self.key)
        let opened = try VaultOpening.open(.init(current: old, unwritten: new), key: Self.key)
        #expect(opened.vault.profiles.people.count == 2 && opened.needsSaving)
        // Sealed with a key that has gone since: the file is what there is.
        let other = try VaultCrypto.seal(Self.vault(), key: VaultCrypto.newKey())
        #expect(try VaultOpening.open(.init(current: old, unwritten: other), key: Self.key).vault.profiles.people.count == 1)
    }
}
