import Foundation
import Testing
@testable import InglenookCore

// Offering to delete a shared screenshot (Michael's decision of 26 Dec 2026). Invented data only.

@Suite("Deleting a shared screenshot")
struct ScreenshotCleanupTests {
    static let shot = Data("pretend PNG bytes of a school letter".utf8)
    static let other = Data("pretend PNG bytes of something else".utf8)

    static func policy(_ access: AccessLevel) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access), for: .photos)
        return policy
    }

    @Test func onlyAtReadAndWrite() {
        let origin = CaptureOrigin(pictures: [CapturePicture(of: Self.shot)], draftIDs: ["a"])
        #expect(ScreenshotCleanup.ready([origin], waiting: [], shown: ["a", "b"], policy: Self.policy(.read)).isEmpty)
        #expect(ScreenshotCleanup.ready([origin], waiting: [], shown: ["a", "b"], policy: Self.policy(.off)).isEmpty)
        #expect(ScreenshotCleanup.ready([origin], waiting: [], shown: ["a", "b"], policy: Self.policy(.readWrite)) == [origin])
    }

    @Test func onlyOnceEverythingFoundIsAddedOrSkipped() {
        let origin = CaptureOrigin(pictures: [CapturePicture(of: Self.shot)], draftIDs: ["a", "b"])
        let policy = Self.policy(.readWrite)
        #expect(ScreenshotCleanup.ready([origin], waiting: ["b"], shown: ["a", "b"], policy: policy).isEmpty)
        #expect(ScreenshotCleanup.ready([origin], waiting: ["z"], shown: ["a", "b"], policy: policy) == [origin])
    }

    @Test func neverOneThatFoundNothingOrWasntRead() {
        let policy = Self.policy(.readWrite)
        let foundNothing = CaptureOrigin(pictures: [CapturePicture(of: Self.shot)], draftIDs: [])
        #expect(ScreenshotCleanup.ready([foundNothing], waiting: [], shown: ["a", "b"], policy: policy).isEmpty)
        // A picture whose text couldn't be read keeps no fingerprint, so it can't be offered.
        let unread = CaptureInbox.Item.make(kind: .image, text: "  ", link: nil, sharedAt: Date(),
                                            pictures: [CapturePicture(of: Self.shot)])
        #expect(unread == nil)
        let read = CaptureInbox.Item.make(kind: .image, text: "Nativity on 18 December", link: nil, sharedAt: Date(),
                                          pictures: [CapturePicture(of: Self.shot)])
        #expect(read?.pictures.count == 1)
        let noPictures = CaptureOrigin(draftIDs: ["a"])
        #expect(ScreenshotCleanup.ready([noPictures], waiting: [], shown: ["a", "b"], policy: policy).isEmpty)
    }

    @Test func onlyWhenEverythingFoundWasShown() {
        let policy = Self.policy(.readWrite)
        let origin = CaptureOrigin(pictures: [CapturePicture(of: Self.shot)], draftIDs: ["a", "b"])
        // "b" was found but never reached the sheet.
        #expect(ScreenshotCleanup.ready([origin], waiting: [], shown: ["a"], policy: policy).isEmpty)
        #expect(ScreenshotCleanup.ready([origin], waiting: [], shown: ["a", "b"], policy: policy) == [origin])
        // Read only in part.
        var partly = origin
        partly.complete = false
        #expect(ScreenshotCleanup.ready([partly], waiting: [], shown: ["a", "b"], policy: policy).isEmpty)
    }

    @Test func aPictureReadOnlyInPartIsNotReadInFull() {
        #expect(ScreenshotCleanup.readInFull("Sports day 9 June", found: 1))
        #expect(!ScreenshotCleanup.readInFull("Sports day 9 June\nYour code is 482913", found: 1))
        #expect(ScreenshotCleanup.readInFull("Sports day 9 June\nYour code is 482913", found: 1, readCodes: true))
        #expect(!ScreenshotCleanup.readInFull("Sports day 9 June", found: CaptureReader.maxDrafts))
        #expect(!ScreenshotCleanup.readInFull(String(repeating: "a", count: CaptureReader.maxCharacters + 1), found: 0))
        // A share with a line left out keeps no fingerprint, so its picture is never offered.
        let item = CaptureInbox.Item.make(kind: .image, text: "Sports day 9 June\nYour code is 482913", link: nil,
                                          sharedAt: Date(), pictures: [CapturePicture(of: Self.shot)])
        #expect(item?.pictures.isEmpty == true)
    }

    @Test func onlyWhenCertainlyTheSamePicture() {
        let picture = CapturePicture(of: Self.shot)
        #expect(ScreenshotCleanup.certain([picture], candidates: [("p1", Self.other), ("p2", Self.shot)]) == ["p2"])
        // Nothing like it, or two identical files: not certain, so not offered.
        #expect(ScreenshotCleanup.certain([picture], candidates: [("p1", Self.other)]).isEmpty)
        #expect(ScreenshotCleanup.certain([picture], candidates: [("p1", Self.shot), ("p2", Self.shot)]).isEmpty)
        // A copy with one byte changed is a different picture.
        var changed = Self.shot
        changed[0] ^= 1
        #expect(!picture.matches(changed))
    }

    @Test func severalGoInOneOffer() {
        let origins = [CaptureOrigin(assetIDs: ["p1"], draftIDs: ["a"]), CaptureOrigin(assetIDs: ["p3", "p1"], draftIDs: ["b"])]
        #expect(ScreenshotCleanup.offerable(origins, matched: ["p2", "p3"]) == ["p1", "p3", "p2"])
        #expect(ScreenshotCleanup.question(3) == "Delete the 3 pictures you shared from Photos?")
        #expect(ScreenshotCleanup.confirmTitle(1) == "Delete picture")
        #expect(ScreenshotCleanup.detail(2).contains("Recently Deleted"))
    }

    @Test func aFingerprintIsSealedNotThePicture() throws {
        let key = CaptureInbox.newPrivateKey()
        let item = try #require(CaptureInbox.Item.make(kind: .image, text: "Sports day 3 July", link: nil, sharedAt: Date(),
                                                       pictures: [CapturePicture(of: Self.shot)]))
        let opened = try CaptureInbox.open(try CaptureInbox.seal(item, to: key.publicKey), with: key)
        #expect(opened.pictures == item.pictures)
        #expect(opened.pictures.first?.sha256.count == 64)
        // An item sealed before fingerprints still opens.
        let old = #"{"kind":"text","text":"x","sharedAt":0}"#
        #expect(try JSONDecoder().decode(CaptureInbox.Item.self, from: Data(old.utf8)).pictures.isEmpty)
    }
}
