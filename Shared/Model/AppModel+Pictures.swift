import CoreGraphics
import Foundation
import InglenookCore

/// Pictures of what is in a collection: kept sealed beside the vault, and deleted with their item. No AI is
/// sent one, and they aren't shared with the family.
extension AppModel {
    /// Puts a photo on an item, in place of the one it had. The photo itself isn't touched: what is kept is a
    /// smaller copy, without where or when it was taken.
    func setPicture(_ photo: Data, on item: CollectionItem.ID, in collection: ItemCollection.ID) async throws {
        let mark = openMark
        guard let small = await Task.detached(priority: .userInitiated, operation: {
            PictureSizing.jpeg(from: photo, longestSide: SealedPicture.longestSide)
        }).value else { throw PictureProblem.unreadable }
        guard stillOpen(mark) else { return }
        let key = vault.pictureKey ?? SealedPicture.newKey()
        let picture = ItemPicture(from: .yourPhoto, added: Date())
        let sealed = try SealedPicture.seal(small, id: picture.id, key: key)
        // The file first: an item never points at a picture that wasn't saved.
        if isUITest { testPictures[picture.id] = sealed } else { try CollectionPictureStore().save(sealed, id: picture.id) }
        update { vault in
            vault.pictureKey = key
            vault.collections.change(item, in: collection) { $0.picture = picture }
        }
    }

    func removePicture(from item: CollectionItem.ID, in collection: ItemCollection.ID) {
        update { vault in vault.collections.change(item, in: collection) { $0.picture = nil } }
    }

    /// The picture, decoded no larger than it will be shown. Nil when it isn't on this device.
    func picture(_ picture: ItemPicture, longestSide: Int) async -> CGImage? {
        guard state == .unlocked, let key = vault.pictureKey else { return nil }
        #if DEBUG
        if isUITest, testPictures[picture.id] == nil { return Self.drawnPicture() }
        #endif
        let held = isUITest ? testPictures[picture.id] : nil, fromDisk = !isUITest
        let mark = openMark
        let decoded = await Task.detached(priority: .userInitiated) { () -> Decoded? in
            guard let sealed = fromDisk ? CollectionPictureStore().load(picture.id) : held,
                  let data = try? SealedPicture.open(sealed, id: picture.id, key: key) else { return nil }
            return PictureSizing.image(from: data, longestSide: longestSide).map(Decoded.init)
        }.value
        return stillOpen(mark) ? decoded?.image : nil
    }

    /// Deletes the file of each picture no item has had for a week (`PictureTidying`). Only as Inglenook
    /// opens, never straight after a change: until that is saved, the vault on the disk still points
    /// at the old picture.
    func dropUnusedPictures() {
        guard state == .unlocked, vault.unreadSections.isEmpty, !isUITest else { return }
        let store = CollectionPictureStore()
        let step = PictureTidying.step(files: store.all(), kept: vault.collections.pictureIDs, since: vault.unusedPictures)
        step.delete.forEach(store.delete)
        if step.since != vault.unusedPictures { update { $0.unusedPictures = step.since } }
    }

    #if DEBUG
    /// A plain drawing, for a seeded item in a UI test: no real photo is in this repository (rule 7).
    private static func drawnPicture() -> CGImage? {
        guard let context = CGContext(data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0.85, green: 0.9, blue: 0.86, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        context.setFillColor(CGColor(red: 0.72, green: 0.33, blue: 0.22, alpha: 1))
        context.fill(CGRect(x: 70, y: 140, width: 260, height: 130))
        context.setFillColor(CGColor(red: 0.2, green: 0.22, blue: 0.24, alpha: 1))
        for x in [110, 230] { context.fillEllipse(in: CGRect(x: x, y: 95, width: 64, height: 64)) }
        return context.makeImage()
    }
    #endif

    /// A decoded picture never changes, so it can be handed from the thread that read it.
    private struct Decoded: @unchecked Sendable { let image: CGImage }

    enum PictureProblem: LocalizedError {
        case unreadable
        var errorDescription: String? { "Inglenook couldn't read that picture. Try another one." }
    }
}
