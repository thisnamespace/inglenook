import Foundation
import Testing
@testable import InglenookCore

struct ItemPictureTests {
    @Test func aPictureOpensOnlyWithItsOwnKeyAndID() throws {
        let key = SealedPicture.newKey(), id = UUID(), picture = Data("a picture of an acorn cart".utf8)
        let sealed = try SealedPicture.seal(picture, id: id, key: key)
        #expect(sealed.range(of: Data("acorn".utf8)) == nil)
        let opened = try SealedPicture.open(sealed, id: id, key: key)
        #expect(opened == picture)
        #expect(throws: SealedPicture.Problem.cannotOpen) { try SealedPicture.open(sealed, id: UUID(), key: key) }
        #expect(throws: SealedPicture.Problem.cannotOpen) { try SealedPicture.open(sealed, id: id, key: SealedPicture.newKey()) }
        #expect(throws: SealedPicture.Problem.badKey) { try SealedPicture.seal(picture, id: id, key: Data([1])) }
    }

    @Test func whatIsKeptWithAnItemSurvivesTheVault() throws {
        let picture = ItemPicture(from: .yourPhoto, added: Date(timeIntervalSince1970: 1_800_000_000))
        var item = CollectionItem(name: "Acorn cart", state: .have)
        item.picture = picture
        item.count = 2
        item.note = "One wheel is loose"
        var vault = Vault()
        vault.collections = CollectionBook(collections: [ItemCollection(name: "Thimble Row", owner: "Isla", items: [item])])
        vault.pictureKey = SealedPicture.newKey()
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.collections == vault.collections && read.pictureKey == vault.pictureKey)
        #expect(read.collections.pictureIDs == [picture.id])
        // The key stays on this device, and a copy restored here doesn't lose it.
        #expect(vault.forAnotherDevice().pictureKey == nil)
        #expect(vault.restoring(vault.forAnotherDevice()).pictureKey == vault.pictureKey)
    }

    @Test func deletingAnItemLetsItsPictureGo() {
        var item = CollectionItem(name: "Acorn cart")
        item.picture = ItemPicture(from: .yourPhoto, added: Date())
        let collection = ItemCollection(name: "Thimble Row", owner: "Isla", items: [item])
        var book = CollectionBook(collections: [collection])
        book.deleteItem(item.id, from: collection.id)
        #expect(book.pictureIDs.isEmpty)
    }
}

struct NewHomeScreenTests {
    /// The home screen's switch went on 29 Dec 2026: a vault saved with it, on or off, still opens whole.
    @Test func aVaultSavedWithTheOldSwitchStillOpens() throws {
        var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault())) as? [String: Any])
        for on in [true, false] {
            saved["conversationHome"] = on
            let read = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: saved))
            #expect(read.unreadNames.isEmpty)
        }
    }

    /// A file no item has waits a week, and one an item has again is left alone.
    @Test func anUnusedPictureWaitsAWeek() {
        let used = UUID(), gone = UUID(), start = Date()
        let first = PictureTidying.step(files: [used, gone], kept: [used], since: [:], now: start)
        #expect(first.delete.isEmpty && first.since == [gone: start])
        // Collections that couldn't be read for a day don't take every picture with them.
        let empty = PictureTidying.step(files: [used, gone], kept: [], since: first.since, now: start.addingTimeInterval(86_400))
        #expect(empty.delete.isEmpty)
        let later = PictureTidying.step(files: [used, gone], kept: [used], since: empty.since, now: start.addingTimeInterval(PictureTidying.waits))
        #expect(later.delete == [gone] && later.since.isEmpty)
        // A clock put back doesn't end the wait.
        #expect(PictureTidying.step(files: [gone], kept: [], since: [gone: start.addingTimeInterval(86_400)], now: start).since == [gone: start])
    }
}
