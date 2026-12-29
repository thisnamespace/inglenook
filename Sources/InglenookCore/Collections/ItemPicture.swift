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
        /// Looked up by its barcode (`PictureLookUp`).
        case openProductsFacts

        public var words: String {
            switch self {
            case .yourPhoto: "Your photo"
            case .openProductsFacts: PictureLookUp.name
            }
        }
    }

    public let id: UUID
    public var from: From
    public var added: Date
    /// The barcode a looked-up one was found by, so its credit still opens the right page if the code changes.
    public var barcode: String?

    public init(id: UUID = UUID(), from: From, added: Date, barcode: String? = nil) {
        self.id = id
        self.from = from
        self.added = added
        self.barcode = barcode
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
