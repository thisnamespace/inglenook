#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Testing
@testable import InglenookCore

/// What happens to the sealed files as Inglenook opens. The family is invented.
@Suite("Opening the vault") struct VaultOpeningTests {
    let key = VaultCrypto.newKey()

    /// A vault with people, a collection and a gift idea in it.
    static func family() -> Vault {
        var vault = Vault()
        vault.profiles = ProfileBook(people: [FamilyProfile(name: "Sam"), FamilyProfile(name: "Ella", stage: .child)])
        var collection = ItemCollection(name: "Brickworld Botanical", owner: "Ella", profileID: vault.profiles.people[1].id)
        collection.items = [CollectionItem(name: "Orchid", state: .have), CollectionItem(name: "Bonsai", state: .want)]
        _ = vault.collections.add(collection, profiles: vault.profiles)
        return vault
    }

    /// The vault's JSON with a change made to it, sealed: as a version this one doesn't know might write it.
    func sealed(_ vault: Vault, changing: (inout [String: Any]) -> Void) throws -> Data {
        var fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        changing(&fields)
        let plain = try JSONSerialization.data(withJSONObject: fields)
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key), authenticating: VaultCrypto.header)
        return VaultCrypto.header + (try #require(box.combined))
    }

    @Test func aVaultThatReadsWholeIsKeptAsThePreviousOne() throws {
        let vault = Self.family(), bytes = try VaultCrypto.seal(vault, key: key)
        let opened = try VaultOpening.open(.init(current: bytes), key: key)
        #expect(opened.vault == vault)
        #expect(opened.keepAsPrevious == bytes && opened.putAside == nil && !opened.needsSaving && !opened.usedPrevious)
    }

    @Test func withNoFileItIsAFreshInglenook() throws {
        #expect(try VaultOpening.open(.init(current: nil), key: key).vault == .fresh)
    }

    @Test func aNewerFormatOrVersionIsNeverCalledLost() throws {
        var bytes = try VaultCrypto.seal(Self.family(), key: key)
        bytes[bytes.startIndex + 7] = VaultCrypto.format + 1
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: bytes), key: key) }
        let later = try sealed(Self.family()) { $0["version"] = Vault.currentVersion + 1 }
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: later), key: key) }
        // Not even when an older copy is there that would open.
        let previous = try VaultCrypto.seal(Self.family(), key: key)
        #expect(throws: VaultError.unreadable) { try VaultOpening.open(.init(current: later, previous: previous), key: key) }
    }

    @Test func aDamagedVaultOpensTheOneBefore() throws {
        let before = Self.family()
        var damaged = try VaultCrypto.seal(before, key: key)
        damaged[damaged.endIndex - 20] ^= 0x01
        let previous = try VaultCrypto.seal(before, key: key)
        let opened = try VaultOpening.open(.init(current: damaged, previous: previous), key: key)
        #expect(opened.vault == before && opened.usedPrevious && opened.needsSaving && opened.putAside == damaged)
        #expect(throws: VaultError.cannotOpen) { try VaultOpening.open(.init(current: damaged), key: key) }
        // With the wrong key, the one before doesn't open either.
        #expect(throws: VaultError.cannotOpen) { try VaultOpening.open(.init(current: damaged, previous: previous), key: VaultCrypto.newKey()) }
    }

    @Test func onePersonThatCannotBeReadDoesNotLoseEveryone() throws {
        let vault = Self.family()
        let bytes = try sealed(vault) { fields in
            var book = fields["profiles"] as? [String: Any] ?? [:]
            var people = book["people"] as? [[String: Any]] ?? []
            people[1]["name"] = ["a later version's name"]
            book["people"] = people
            fields["profiles"] = book
        }
        let opened = try VaultOpening.open(.init(current: bytes), key: key)
        #expect(opened.vault.profiles.people.map(\.name) == ["Sam"])
        #expect(opened.putAside == bytes && opened.keepAsPrevious == nil)
        #expect(opened.vault.unreadSections == ["profiles"] && opened.vault.unreadNames == ["People"])
        // Something is put aside already: it holds the most, so it stays.
        #expect(try VaultOpening.open(.init(current: bytes, setAside: bytes), key: key).putAside == nil)
    }

    @Test func aVersionThatCanReadItBringsItBack() throws {
        let whole = Self.family()
        // An older version read no collections and only an empty "Me", and saved that.
        var now = whole
        now.collections = .empty
        now.profiles = .empty
        now.profiles.ensureOwner()
        now.unreadSections = ["collections", "profiles"]
        now.readAnswersAloud = true
        let files = VaultOpening.Files(current: try VaultCrypto.seal(now, key: key), setAside: try VaultCrypto.seal(whole, key: key))
        let opened = try VaultOpening.open(files, key: key)
        #expect(opened.vault.collections == whole.collections)
        #expect(opened.vault.profiles.people == whole.profiles.people)
        // What changed since is kept.
        #expect(opened.vault.readAnswersAloud && opened.vault.unreadSections.isEmpty)
        #expect(opened.dropSetAside && opened.needsSaving)
    }

    @Test func whatWasEnteredSinceStaysBesideWhatComesBack() throws {
        let whole = Self.family()
        var now = whole
        var second = ItemCollection(name: "Stickers", owner: "Ella", profileID: nil)
        second.items = [CollectionItem(name: "Fox", state: .have)]
        now.collections = .empty
        _ = now.collections.add(second)
        now.unreadSections = ["collections"]
        let opened = try VaultOpening.open(.init(current: try VaultCrypto.seal(now, key: key), setAside: try VaultCrypto.seal(whole, key: key)), key: key)
        #expect(Set(opened.vault.collections.collections.map(\.name)) == ["Stickers", "Brickworld Botanical"])
    }

    @Test func aSaveTheDiskRefusedComesBackAtTheNextUnlock() throws {
        var newer = Self.family()
        newer.readAnswersAloud = true
        let files = VaultOpening.Files(current: try VaultCrypto.seal(Self.family(), key: key), unwritten: try VaultCrypto.seal(newer, key: key))
        let opened = try VaultOpening.open(files, key: key)
        #expect(opened.vault == newer && opened.needsSaving)
    }

    @Test func aCopyThisVersionCannotReadAllOfSaysToUpdate() throws {
        var vault = Self.family()
        vault.version = Vault.currentVersion + 1
        let copy = try VaultBackup.seal(vault, passphrase: "a long passphrase", rounds: 10)
        #expect(throws: VaultBackupError.newerFormat) { try VaultBackup.open(copy, passphrase: "a long passphrase") }
        #expect(throws: VaultBackupError.cannotOpen) { try VaultBackup.open(copy, passphrase: "another passphrase") }
    }

    /// Nothing an ordinary vault holds may look like a loss, or every unlock would put a copy aside.
    @Test func nothingIsCalledLostInAVaultThisVersionWrote() throws {
        for vault in [Vault.fresh, Self.family()] {
            #expect(try VaultCrypto.read(VaultCrypto.seal(vault, key: key), key: key).lost.isEmpty)
        }
    }
}
