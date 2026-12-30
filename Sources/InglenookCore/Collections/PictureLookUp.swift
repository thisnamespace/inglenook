import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A picture for a thing in a collection, looked up by its barcode at Open Products Facts (Michael's yes,
// 29 Dec 2026). Two hosts: one answers, one holds the pictures. Only the barcode goes: never the thing's
// name, its collection, whose it is, its price or note, or whether you've bought it. Their pictures are
// CC BY-SA, so a copy may be kept if it says where it is from.

public enum PictureLookUp {
    public static let name = "Open Products Facts"
    public static let host = "world.openproductsfacts.org"
    public static let imageHost = "images.openproductsfacts.org"
    public static let licence = "CC BY-SA 3.0"

    /// They allow 15 look-ups a minute, and may block an address that goes over. Kept well under.
    public static let perMinute = 10
    /// They are for looking things up, not for copying in bulk, so one run asks for no more than this.
    public static let mostInARun = 30

    public enum Problem: Error, Equatable, Sendable { case unreadable }

    /// The look-up for one barcode. Nil for anything else, such as a maker's number.
    public static func request(for code: ProductCode) -> URLRequest? {
        guard code.kind == .barcode, let digits = Barcode.clean(code.value) else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/api/v2/product/\(digits)"
        parts.queryItems = [URLQueryItem(name: "fields", value: "code,image_front_url")]
        return parts.url.map { ShopAddress.request($0, accept: "application/json") }
    }

    /// The picture a reply names. Nil when they don't know the product, or have none of it.
    public static func picture(from data: Data, for code: ProductCode) throws -> URL? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Problem.unreadable }
        guard (json["status"] as? Int) == 1, let product = json["product"] as? [String: Any] else { return nil }
        // An answer about something else is no answer.
        if let told = product["code"] as? String, bare(told) != bare(code.value) { throw Problem.unreadable }
        return (product["image_front_url"] as? String).flatMap { picture($0, for: code) }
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

    /// How long to wait before another look-up, from when the last ones went.
    public static func wait(after sent: [Date], now: Date = Date()) -> TimeInterval {
        let recent = sent.filter { (0..<60).contains(now.timeIntervalSince($0)) }.sorted()
        guard recent.count >= perMinute else { return 0 }
        return 60 - now.timeIntervalSince(recent[recent.count - perMinute])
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
