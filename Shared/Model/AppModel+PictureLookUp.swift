import Foundation
import ImageIO
import InglenookCore

/// Looking a picture up by barcode at Open Products Facts (`PictureLookUp`): one thing for each tap, through
/// the network guard, and only with Product pictures switched on. Each request is in the Sent log.
extension AppModel {
    var pictureLookUpOn: Bool { vault.policy.grant(for: .productPictures).access > .off }

    /// How a look-up ended, to say where it was asked for.
    struct PictureFind {
        /// The picture put on the thing, or nil when none was.
        var added: ItemPicture.ID?
        /// Their name for it, to offer. Never put on the thing by itself.
        var title: String?
        var note: String
        /// Whether to stop and say so, and not go on to the next thing.
        var isProblem = false
    }

    /// Looks up a picture for one thing with none, by its barcode, and puts it on. Never in place of one it has.
    func findPicture(for itemID: CollectionItem.ID, in collectionID: ItemCollection.ID) async -> PictureFind {
        guard state == .unlocked, let item = vault.collections.collections.first(where: { $0.id == collectionID })?.items.first(where: { $0.id == itemID })
        else { return PictureFind(note: "Unlock Inglenook first.", isProblem: true) }
        guard item.picture == nil else { return PictureFind(note: "It has a picture already, so nothing was sent.") }
        guard let code = item.pictureCode, let request = PictureLookUp.request(for: code) else {
            return PictureFind(note: "It needs the barcode from its box to look a picture up.")
        }
        guard pictureLookUpOn else { return PictureFind(note: "Product pictures is off, so nothing was sent.", isProblem: true) }
        let mark = openMark
        // No network in UI tests: an invented picture, drawn on the device.
        if isUITest { return put(ItemPicture(from: .openProductsFacts, added: Date(), barcode: code.value), on: itemID, in: collectionID, title: nil) }
        guard PictureLookUp.mayAsk(sent: vault.ledger) else {
            return PictureFind(note: "\(PictureLookUp.name) asks for a pause between look-ups. Nothing was sent. Try again in a minute.", isProblem: true)
        }
        var title: String?
        do {
            let reply = try await sendForPicture(request, purpose: "Picture look-up", code: code)
            guard stillOpen(mark) else { return lockedMeanwhile }
            guard let answer = try PictureLookUp.answer(from: reply, for: code) else { return PictureFind(note: "\(PictureLookUp.name) doesn't know that barcode.") }
            // Offered only when it says something its own name doesn't.
            title = answer.title == item.name ? nil : answer.title
            guard let url = answer.picture else { return PictureFind(title: title, note: "\(PictureLookUp.name) has no picture of it.") }

            let data = try await sendForPicture(PictureLookUp.request(forPicture: url), purpose: "Picture download", code: code)
            try PictureLookUp.check(data)
            guard let small = await Task.detached(priority: .userInitiated, operation: { AppModel.redrawn(data) }).value else {
                throw PictureLookUp.Problem.notAPicture
            }
            guard stillOpen(mark) else { return lockedMeanwhile }
            let key = vault.pictureKey ?? SealedPicture.newKey()
            let picture = ItemPicture(from: .openProductsFacts, added: Date(), barcode: code.value)
            // The file first, as for a photo of yours: an item never points at a picture that wasn't saved.
            try CollectionPictureStore().save(try SealedPicture.seal(small, id: picture.id, key: key), id: picture.id)
            update { $0.pictureKey = key }
            return put(picture, on: itemID, in: collectionID, title: title)
        } catch BrainError.provider(let status, _) {
            switch status {
            // Not known, or moved to their food, beauty or pet food lists: a redirect is never followed.
            case 300..<400, 404: return PictureFind(title: title, note: "\(PictureLookUp.name) has no picture of it.")
            case 429, 503: return PictureFind(title: title, note: "\(PictureLookUp.name) is busy. Try again in a few minutes.", isProblem: true)
            default: return PictureFind(title: title, note: "\(PictureLookUp.name) answered with an error (\(status)).", isProblem: true)
            }
        } catch is NetworkGuardError {
            return PictureFind(title: title, note: "Product pictures is off, so nothing more was sent.", isProblem: true)
        } catch is PictureLookUp.Problem {
            return PictureFind(title: title, note: "\(PictureLookUp.name) sent something that isn't a picture Inglenook can use, so nothing was kept.")
        } catch {
            return PictureFind(title: title, note: "The look-up didn't finish. Check the connection and try again.", isProblem: true)
        }
    }

    /// Undo: takes back the pictures just looked up. A photo of your own put on since stays.
    func takeBack(_ pictures: Set<ItemPicture.ID>) {
        update { $0.collections.takeBack(pictures) }
    }

    private var lockedMeanwhile: PictureFind { PictureFind(note: "Locked before the picture came.", isProblem: true) }

    private func put(_ picture: ItemPicture, on item: CollectionItem.ID, in collection: ItemCollection.ID, title: String?) -> PictureFind {
        var added = false
        update { added = $0.collections.addLookedUp(picture, to: item, in: collection) }
        // Your own photo put on while it was looked up is the one that stays.
        return added ? PictureFind(added: picture.id, title: title, note: "Found at \(PictureLookUp.name).")
            : PictureFind(note: "It has a picture already, so this one wasn't kept.")
    }

    /// One request, in the Sent log before it goes and marked with how it ended.
    private func sendForPicture(_ request: URLRequest, purpose: String, code: ProductCode) async throws -> Data {
        let line = beginSend(EgressRecord(host: request.url?.host ?? PictureLookUp.host, purpose: purpose,
                                          sources: [.productPictures], bytesSent: code.value.utf8.count))
        do {
            let data = try await GuardedHTTP.download(request, networkGuard: vault.networkGuard, atMost: PictureLookUp.maxBytes)
            finishSend(line, .answered)
            return data
        } catch {
            // Not known, moved or too large is an answer, not a refusal.
            var answered = error is PictureLookUp.Problem
            if case .provider(let status, _)? = error as? BrainError, status == 404 || (300..<400).contains(status) { answered = true }
            finishSend(line, answered ? .answered : SendOutcome.of(error))
            throw error
        }
    }

    /// The picture drawn again on this device, no larger than any other here and free of whatever else the
    /// file carried. Nil when it isn't a picture, or has more pixels than one should.
    private nonisolated static func redrawn(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              (1...PictureLookUp.maxSide).contains(width), (1...PictureLookUp.maxSide).contains(height) else { return nil }
        return PictureSizing.jpeg(from: data, longestSide: SealedPicture.longestSide)
    }
}
