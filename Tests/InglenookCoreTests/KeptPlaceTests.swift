import Foundation
import Testing
@testable import InglenookCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Keeping your place across a lock. The photo ids are invented.
@Suite("Kept place")
struct KeptPlaceTests {
    static let saved = Date(timeIntervalSince1970: 1_798_000_000)

    static func photo(_ id: String, minute: Double = 0) -> PhotoFacts {
        PhotoFacts(id: id, created: saved.addingTimeInterval(minute * 60))
    }

    static let looks = KeptLooks(
        nearDuplicates: [.init(kept: ["a"], extras: ["b", "c"]), .init(kept: ["d"], extras: ["e"])],
        blurry: ["f"], photos: 120, compared: 6, seconds: 4.2, skippedInICloud: 1)

    static let place = KeptPlace(
        savedAt: saved,
        cleanUp: CleanUpPlace(chosen: ["b", "f"], looks: looks,
                              gallery: KeptGallery(title: "3 similar", ids: ["a", "b", "c"], isSet: true, current: "b")))

    @Test func lastsADayThenExpires() {
        #expect(!Self.place.isExpired(now: Self.saved.addingTimeInterval(23 * 60 * 60)))
        #expect(Self.place.isExpired(now: Self.saved.addingTimeInterval(24 * 60 * 60)))
        // Dated well in the future: a wrong clock, so not trusted to expire later.
        #expect(Self.place.isExpired(now: Self.saved.addingTimeInterval(-2 * 60 * 60)))
    }

    @Test func savedInTheVaultAndReadBack() throws {
        var vault = Vault()
        vault.keptPlace = Self.place
        let data = try JSONEncoder().encode(vault)
        let back = try JSONDecoder().decode(Vault.self, from: data)
        #expect(back.keptPlace == Self.place)
    }

    @Test func anOlderVaultOpensWithNoKeptPlace() throws {
        let data = try JSONEncoder().encode(Vault())
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keptPlace"] = nil
        let back = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keptPlace == nil)
    }

    @Test func oneThisBuildCantReadIsDroppedNotTheVault() throws {
        let data = try JSONEncoder().encode(Vault())
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keptPlace"] = ["savedAt": "not a date"]
        let back = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keptPlace == nil)
    }

    @Test func staysOnThisDevice() {
        var vault = Vault()
        vault.keptPlace = Self.place
        #expect(vault.forAnotherDevice().keptPlace == nil)
    }

    @Test func keepsPhotoIdsOnly() throws {
        let json = try #require(String(data: JSONEncoder().encode(Self.place), encoding: .utf8))
        // No dates, places or pixels of any photo: only the moment it was saved.
        for word in ["created", "pixels", "image", "location", "featurePrint", "sharpness"] {
            #expect(!json.contains(word))
        }
    }

    @Test func findingsComeBackFromTheLibraryAsItIsNow() {
        // "c" was deleted meanwhile, and "d", the only photo its set kept, is gone too.
        let facts = Dictionary(uniqueKeysWithValues: ["a", "b", "e", "f"].map { ($0, Self.photo($0)) })
        let found = Self.looks.findings(facts: facts)
        #expect(found.nearDuplicates.map { $0.kept.map(\.id) } == [["a"]])
        #expect(found.nearDuplicates.map { $0.extras.map(\.id) } == [["b"]])
        #expect(found.blurry.map(\.id) == ["f"])
    }

    @Test func madeFromAFinishedScan() {
        let findings = PhotoLookFindings(
            nearDuplicates: [SimilarShots(kept: [Self.photo("a")], extras: [Self.photo("b", minute: 1)])],
            blurry: [Self.photo("f")])
        let kept = KeptLooks(findings, summary: PhotoScanSummary(photos: 50, compared: 2, seconds: 1), skippedInICloud: 0)
        #expect(kept.ids == ["a", "b", "f"])
        #expect(kept.summary.photos == 50)
    }

    @Test func listedInWhatInglenookKnows() {
        #expect(Self.place.listing == "Clean up, 2 photos ticked, 4 near-duplicates and blurry shots found")
        #expect(KeptPlace(savedAt: Self.saved).listing == "Nothing")
    }

    @Test func aScanFinishedWhileLockedOpensOnlyWithTheVaultsKey() throws {
        let key = KeptScanSeal.newPrivateKey()
        let sealed = try KeptScanSeal.seal(Self.looks, to: key.publicKey)
        #expect(try KeptScanSeal.open(sealed, with: key) == Self.looks)
        #expect(throws: (any Error).self) { try KeptScanSeal.open(sealed, with: KeptScanSeal.newPrivateKey()) }
        var changed = sealed
        changed[changed.count - 1] ^= 1
        #expect(throws: (any Error).self) { try KeptScanSeal.open(changed, with: key) }
        // Not readable as it sits in memory.
        #expect(!String(decoding: sealed, as: UTF8.self).contains("blurry"))
    }
}
