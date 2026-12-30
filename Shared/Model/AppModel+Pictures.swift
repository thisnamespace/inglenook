import CoreGraphics
import Foundation
import InglenookCore

/// Pictures of what is in a collection, your own, cut from a catalogue or found on a product's page
/// (`AppModel+CollectionJob.swift`): kept sealed beside the vault, and
/// deleted with their item. No AI is sent one, and they aren't shared with the family.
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

    /// Several pictures at once, each a small JPEG already, with whatever else was confirmed with them. Only
    /// onto things that have none, so your own photo always wins. Returns the collection as it was, for one
    /// Undo, or nil when Inglenook locked first or the collection has gone.
    func addPictures(_ pictures: [CollectionItem.ID: Data], from: ItemPicture.From, to id: ItemCollection.ID,
                     with change: (inout ItemCollection) -> Void = { _ in }) async throws -> ItemCollection? {
        try await addPictures(pictures.mapValues { NewPicture(jpeg: $0, picture: ItemPicture(from: from, added: Date())) }, to: id, with: change)
    }

    /// The same, for pictures that each say where they are from.
    func addPictures(_ pictures: [CollectionItem.ID: NewPicture], to id: ItemCollection.ID,
                     with change: (inout ItemCollection) -> Void = { _ in }) async throws -> ItemCollection? {
        guard state == .unlocked else { return nil }
        let mark = openMark
        // Before the first is sealed, so two lots at once can't each make a key of their own.
        if !pictures.isEmpty, vault.pictureKey == nil { update { $0.pictureKey = SealedPicture.newKey() } }
        let key = vault.pictureKey ?? Data(), testing = isUITest
        let kept = try await Task.detached(priority: .userInitiated) { () throws -> [CollectionItem.ID: KeptPicture] in
            var kept: [CollectionItem.ID: KeptPicture] = [:]
            for (item, new) in pictures {
                let sealed = try SealedPicture.seal(new.jpeg, id: new.picture.id, key: key)
                // The file first, as for one. If a later one can't be saved, the files so far go in a week.
                if !testing { try CollectionPictureStore().save(sealed, id: new.picture.id) }
                kept[item] = KeptPicture(picture: new.picture, sealed: testing ? sealed : nil)
            }
            return kept
        }.value
        guard stillOpen(mark), let before = vault.collections.collections.first(where: { $0.id == id }) else { return nil }
        for one in kept.values { if let sealed = one.sealed { testPictures[one.picture.id] = sealed } }
        var after = before
        change(&after)
        after.setPictures(kept.mapValues(\.picture))
        update { $0.collections.update(after) }
        return before
    }

    /// Seals a found picture in its file at once, while it waits to be looked through, so a lock or a phone put away
    /// can't lose it. It is on nothing yet: one that is never added goes as any unused file does (`dropUnusedPictures`).
    func saveWaiting(_ new: NewPicture) async {
        guard !isUITest else { return }
        // Its file's key is in the vault, so while this is locked it waits sealed another way (`AwaySeal`).
        guard state == .unlocked else {
            awayWork.seal(.picture(new.picture, jpeg: new.jpeg))
            return
        }
        if vault.pictureKey == nil { update { $0.pictureKey = SealedPicture.newKey() } }
        guard let key = vault.pictureKey else { return }
        await Task.detached(priority: .userInitiated) {
            guard let sealed = try? SealedPicture.seal(new.jpeg, id: new.picture.id, key: key) else { return }
            // Not saved, it is still in memory for the tap, which tries again and says so if it can't.
            try? CollectionPictureStore().save(sealed, id: new.picture.id)
        }.value
    }

    /// A small JPEG to keep, and what is known of it.
    struct NewPicture: Sendable {
        let jpeg: Data
        let picture: ItemPicture

        /// Locked, only what is known of it stays in memory: its bytes are sealed, and read again after Face ID.
        func held(open: Bool) -> NewPicture { open ? self : NewPicture(jpeg: Data(), picture: picture) }
    }

    /// A picture that has been sealed, with its bytes only in a UI test, which writes no file.
    private struct KeptPicture: Sendable {
        let picture: ItemPicture
        let sealed: Data?
    }

    func removePicture(from item: CollectionItem.ID, in collection: ItemCollection.ID) {
        update { vault in vault.collections.change(item, in: collection) { $0.picture = nil } }
    }

    /// The picture, decoded no larger than it will be shown. Nil when it isn't on this device.
    func picture(_ picture: ItemPicture, longestSide: Int) async -> CGImage? {
        guard state == .unlocked, let key = vault.pictureKey else { return nil }
        #if DEBUG
        if isUITest, testPictures[picture.id] == nil { return Self.drawnPicture(picture.id) }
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
    /// A file for each picture the test household has none for (`TestHousehold`).
    func saveDrawnPictures() throws {
        guard let key = vault.pictureKey else { return }
        let store = CollectionPictureStore()
        for id in vault.collections.pictureIDs where store.load(id) == nil {
            guard let image = Self.drawnPicture(id), let jpeg = PictureSizing.jpeg(of: image, longestSide: SealedPicture.longestSide) else { continue }
            try store.save(SealedPicture.seal(jpeg, id: id, key: key), id: id)
        }
    }

    /// A plain drawing, for a seeded item in a UI test: no real photo is in this repository (rule 7).
    private static func drawnPicture(_ id: UUID) -> CGImage? {
        guard let context = CGContext(data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0.85, green: 0.9, blue: 0.86, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        // A colour of its own for each, so a grid of them can be told apart.
        let paints: [(CGFloat, CGFloat, CGFloat)] = [(0.72, 0.33, 0.22), (0.16, 0.42, 0.55), (0.24, 0.5, 0.3), (0.78, 0.58, 0.18), (0.45, 0.3, 0.55)]
        let paint = paints[Int(id.uuid.0) % paints.count]
        context.setFillColor(CGColor(red: paint.0, green: paint.1, blue: paint.2, alpha: 1))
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
