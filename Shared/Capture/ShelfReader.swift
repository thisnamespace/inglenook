import CoreGraphics
import Foundation
import InglenookCore

/// Reads a photo of a shelf on this device: which things on the list are on it, and the part of the photo
/// that is each one. The photo itself is dropped as this returns (rule 6).
enum ShelfReader {
    struct Shelf: Sendable {
        var finds: ShelfFinds
        /// A small JPEG of each thing that stands clear of the others.
        var cuts: [CollectionItem.ID: Data]
    }

    enum Failure: LocalizedError {
        case unreadable, noWords

        var errorDescription: String? {
            switch self {
            case .unreadable: "Inglenook couldn't read that picture. Try another one."
            case .noWords: "Inglenook couldn't read any words in that picture. Try one taken closer, straight on."
            }
        }
    }

    static func read(_ photo: Data, for collection: ItemCollection) async throws -> Shelf {
        try await Task.detached(priority: .userInitiated) {
            // Large enough to read a small number on a box, and the right way up.
            guard let image = PictureSizing.image(from: photo, longestSide: 3_000) else { throw Failure.unreadable }
            let lines = PlacedWords.lines(in: image)
            guard !lines.isEmpty else { throw Failure.noWords }
            let finds = ShelfFinds(lines, in: collection)
            let bare = Set(collection.items.filter { $0.picture == nil }.map(\.id))
            let wanted = (finds.sure + finds.unsure).filter { bare.contains($0.id) }
            guard !wanted.isEmpty else { return Shelf(finds: finds, cuts: [:]) }
            let whole = PageBox(x: 0, y: 0, width: Double(image.width), height: Double(image.height))
            let things = PlacedWords.things(in: image)
            var cuts: [CollectionItem.ID: Data] = [:]
            for find in wanted {
                guard let box = finds.picture(of: find, things: things, photo: whole),
                      let cut = image.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height).integral) else { continue }
                cuts[find.id] = PictureSizing.jpeg(of: cut, longestSide: CataloguePlan.longestSide)
            }
            return Shelf(finds: finds, cuts: cuts)
        }.value
    }
}
