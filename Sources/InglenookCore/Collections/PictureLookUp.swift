import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A picture for a thing in a collection, looked up by its barcode at Open Products Facts (Michael's yes,
// 29 Dec 2026). A source of its own, off by default, with two hosts: one answers, one holds the pictures.
// Only the barcode goes: never the thing's name, its collection, whose it is, its price or note, or
// whether you've bought it. Their pictures are CC BY-SA, so a copy may be kept if it says where it is from.
// They ask for one look-up for each thing a person looks at, so there is one for each tap and no sweep.

public enum PictureLookUp {
    public static let name = "Open Products Facts"
    public static let host = "world.openproductsfacts.org"
    public static let imageHost = "images.openproductsfacts.org"
    public static let licence = "CC BY-SA 3.0"

    /// They allow 15 look-ups a minute, and may block an address that goes over. Kept well under.
    public static let perMinute = 10
    /// The picture asked for is 400 pixels high, some tens of kilobytes. Anything near this isn't one.
    public static let maxBytes = 2_000_000
    /// The most pixels along a side, read before the picture is drawn.
    public static let maxSide = 4_000

    public enum Problem: Error, Equatable, Sendable { case unreadable, tooLarge, notAPicture }

    /// What they said about one barcode.
    public struct Answer: Sendable, Hashable {
        public let picture: URL?
        /// Their name for it. Someone else's words: shown to accept, never put on the thing by itself.
        public let title: String?
    }

    /// The look-up for one barcode. Nil for anything else, such as a maker's number.
    public static func request(for code: ProductCode) -> URLRequest? {
        guard code.kind == .barcode, let digits = Barcode.clean(code.value) else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/api/v2/product/\(digits)"
        parts.queryItems = [URLQueryItem(name: "fields", value: "code,product_name,image_front_url")]
        return parts.url.map { request($0, accept: "application/json") }
    }

    /// The download of a picture an answer named.
    public static func request(forPicture url: URL) -> URLRequest { request(url, accept: "image/jpeg") }

    private static func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        // The app's own name and public contact, the same on every install, as for Food labels.
        request.setValue(FoodLabels.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        return request
    }

    /// Reads a reply. Nil when they don't know the product.
    public static func answer(from data: Data, for code: ProductCode) throws -> Answer? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Problem.unreadable }
        guard (json["status"] as? Int) == 1, let product = json["product"] as? [String: Any] else { return nil }
        // An answer about something else is no answer.
        if let told = product["code"] as? String, bare(told) != bare(code.value) { throw Problem.unreadable }
        // Cut and put on one line, as any name in a collection is.
        let title = CollectionItem(name: product["product_name"] as? String ?? "").name
        return Answer(picture: (product["image_front_url"] as? String).flatMap { picture($0, for: code) },
                      title: title.isEmpty ? nil : title)
    }

    /// The address of a picture, only if it is on their picture host, in this barcode's own folder, and named
    /// as their front pictures are: "/images/products/501/234/567/8900/front_en.4.400.jpg". So nothing in a
    /// reply can send Inglenook anywhere else, or make it say anything but the barcode.
    static func picture(_ text: String, for code: ProductCode) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme == "https", parts.host == imageHost, parts.port == nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { return nil }
        let folders = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard folders.count >= 5, folders[0].isEmpty, folders[1] == "images", folders[2] == "products", let file = folders.last else { return nil }
        let digits = folders[3..<(folders.count - 1)]
        guard digits.allSatisfy({ !$0.isEmpty && isDigits($0) }), bare(digits.joined()) == bare(code.value) else { return nil }
        let named = file.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard named.count == 4, named[0].hasPrefix("front_"), named[0].count == 8,
              named[0].dropFirst(6).allSatisfy({ $0.isASCII && $0.isLowercase }),
              (1...6).contains(named[1].count), isDigits(named[1]), named[2] == "400", named[3] == "jpg" else { return nil }
        return parts.url
    }

    /// Whether these bytes start as a JPEG or a PNG does and are no more than a picture should be.
    public static func check(_ data: Data) throws {
        guard data.count <= maxBytes else { throw Problem.tooLarge }
        let start = [UInt8](data.prefix(8))
        guard start.starts(with: [0xFF, 0xD8, 0xFF]) || start == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] else { throw Problem.notAPicture }
    }

    /// Whether another look-up may go, from the Sent log: it has a line for each one already sent.
    public static func mayAsk(sent: [EgressRecord], now: Date = Date()) -> Bool {
        sent.count { $0.host == host && (0..<60).contains(now.timeIntervalSince($0.date)) } < perMinute
    }

    /// Their page about it, for the credit their licence asks for. It opens only when tapped.
    public static func page(for picture: ItemPicture) -> URL? {
        guard picture.from == .openProductsFacts else { return nil }
        guard let digits = picture.barcode.flatMap(Barcode.clean) else { return URL(string: "https://\(host)") }
        return URL(string: "https://\(host)/product/\(digits)")
    }

    private static func isDigits(_ text: String) -> Bool { text.allSatisfy { $0.isASCII && $0.isNumber } }

    /// They pad a short barcode with zeros in front, so two are the same without them.
    private static func bare(_ digits: String) -> Substring { digits.drop { $0 == "0" } }
}

extension CollectionItem {
    /// The barcode to look a picture up by: its box's, or its code when that is one.
    public var pictureCode: ProductCode? { [barcode, code].compactMap { $0 }.first { $0.kind == .barcode } }
}

extension ItemCollection {
    /// The things with no picture that have a barcode to look one up by.
    public func picturesToFind(skipping passed: Set<CollectionItem.ID> = []) -> [CollectionItem] {
        withoutPicture(skipping: passed).filter { $0.pictureCode != nil }
    }
}

extension CollectionBook {
    /// Puts a picture that was looked up on a thing, only while it has none: your own photo always wins.
    @discardableResult
    public mutating func addLookedUp(_ picture: ItemPicture, to item: CollectionItem.ID, in id: ItemCollection.ID) -> Bool {
        var added = false
        change(item, in: id) { item in
            guard item.picture == nil else { return }
            item.picture = picture
            added = true
        }
        return added
    }

    /// Undo: takes back these looked-up pictures and nothing else. One replaced by your own photo since stays.
    public mutating func takeBack(_ pictures: Set<ItemPicture.ID>) {
        for index in collections.indices {
            for at in collections[index].items.indices {
                guard let picture = collections[index].items[at].picture, picture.from == .openProductsFacts,
                      pictures.contains(picture.id) else { continue }
                collections[index].items[at].picture = nil
            }
        }
    }
}
