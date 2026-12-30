import Foundation

/// A Fix or a Find pictures part-way through as Inglenook locks (asked for by Michael, 30 Dec 2026: pictures
/// that were found went with every lock). It is a part of `KeptAway`: in the vault, for three days at most, listed in
/// What Inglenook knows under Done while you were away, with Clear. The pictures aren't in it. Each was sealed in a file of
/// its own as it was found, as one that is kept is, and this says which file is of which thing. One that never
/// gets added has no thing, so its file goes with the others nothing points at (`PictureTidying`).
public struct KeptCollectionJob: Codable, Sendable, Equatable {
    public var collectionID: ItemCollection.ID
    public var name: String
    public var review: CollectionReview
    /// The picture waiting for each thing.
    public var pictures: [CollectionItem.ID: ItemPicture]
    /// And for each thing in the range that is there to choose from.
    public var choices: [RangeEntry.ID: ItemPicture]
    /// It hadn't finished looking.
    public var wasLooking: Bool

    public init(collectionID: ItemCollection.ID, name: String, review: CollectionReview, pictures: [CollectionItem.ID: ItemPicture],
                choices: [RangeEntry.ID: ItemPicture], wasLooking: Bool) {
        self.collectionID = collectionID
        self.name = name
        self.review = review
        self.pictures = pictures
        self.choices = choices
        self.wasLooking = wasLooking
    }

    /// "Thimble Row, what was found for it to look through, with 14 pictures".
    var listing: String {
        let found = pictures.count
        return "\(name), what was found for it to look through" + (found > 0 ? ", with \(found) \(found == 1 ? "picture" : "pictures")" : "")
    }

    /// The review with the pictures that could be opened again, and no other.
    public func reopened(with opened: Set<CollectionItem.ID>) -> CollectionReview {
        var review = review
        for id in pictures.keys where !opened.contains(id) { review.setPicture(false, for: id) }
        return review
    }
}
