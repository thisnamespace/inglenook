import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Pictures of what is in a collection (Michael's yes, 27 Dec 2026: collection pictures only, encrypted on
// his devices, each deleted when its item is). The vault holds which picture an item has and the key.
// Each picture is a sealed file of its own beside the vault, so the vault stays small.

/// Which picture an item has, where it came from and when.
public struct ItemPicture: Codable, Sendable, Hashable, Identifiable {
    public enum From: String, Codable, Sendable, Hashable {
        /// Taken or chosen by you.
        case yourPhoto
        /// Cut from a catalogue you chose, by its maker's number.
        case catalogue
        /// Cut from a photo of a shelf you chose. The photo itself isn't kept.
        case shelfPhoto
        /// Looked up by its barcode (`PictureLookUp`).
        case openProductsFacts
        /// From the page of a shop or a maker (`ShopPage`), whose site is kept with it.
        case productPage

        /// A picture of the thing and no more, so it is shown whole and not cut to fill its place.
        public var isOnlyTheThing: Bool { [.catalogue, .openProductsFacts, .productPage].contains(self) }

        public var words: String {
            switch self {
            case .yourPhoto: "Your photo"
            case .catalogue: "From a catalogue"
            case .shelfPhoto: "From a photo of the shelf"
            case .openProductsFacts: "From \(PictureLookUp.name)"
            case .productPage: "From a product page"
            }
        }

        /// One this build doesn't know, from a newer one, is taken for your own, so it is never replaced and
        /// the thing it belongs to is still read.
        public init(from decoder: Decoder) throws {
            self = From(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .yourPhoto
        }
    }

    public let id: UUID
    public var from: From
    public var added: Date
    /// The site a product page's picture is from: "argos.co.uk".
    public var site: String?
    /// The barcode a looked-up one was found by, so its credit still opens the right page if the code changes.
    public var barcode: String?

    public init(id: UUID = UUID(), from: From, added: Date, site: String? = nil, barcode: String? = nil) {
        self.id = id
        self.from = from
        self.added = added
        self.site = site
        self.barcode = barcode
    }

    /// "From thimblerow.example", "Your photo".
    public var fromWords: String { site.map { "From \($0)" } ?? from.words }

    /// "Saved on this device. From thimblerow.example, 30 Dec.": the picture itself is kept, and not a link to it.
    public func savedWords(now: Date = Date(), calendar: Calendar = .current) -> String {
        "Saved on this device. \(fromWords), \(ShopPrice.day(added, now: now, calendar: calendar))."
    }
}

public enum SealedPicture {
    public enum Problem: Error, Equatable { case badKey, cannotOpen }

    /// The longer side of what is kept, in pixels: enough to fill a phone, and no more than is needed.
    public static let longestSide = 1000

    public static func newKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    /// Sealed to this picture's own id, so one file can't be put in another's place.
    public static func seal(_ picture: Data, id: ItemPicture.ID, key: Data) throws -> Data {
        guard key.count == 32 else { throw Problem.badKey }
        guard let sealed = try AES.GCM.seal(picture, using: SymmetricKey(data: key), authenticating: label(id)).combined else { throw Problem.badKey }
        return sealed
    }

    public static func open(_ sealed: Data, id: ItemPicture.ID, key: Data) throws -> Data {
        guard key.count == 32 else { throw Problem.badKey }
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let picture = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: label(id)) else { throw Problem.cannotOpen }
        return picture
    }

    private static func label(_ id: ItemPicture.ID) -> Data { Data("inglenook-picture-1 \(id.uuidString)".utf8) }
}

extension CollectionBook {
    /// Every picture an item still has. A file for any other is deleted.
    public var pictureIDs: Set<ItemPicture.ID> {
        Set(collections.flatMap { $0.items.compactMap(\.picture?.id) })
    }
}
