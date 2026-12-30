import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Look up book details (30 Dec 2026): a public look-up under rule 1, off to start with. Open Library, from the
// Internet Archive, is asked about one book at a time, on a tap. It is sent the book's ISBN, or its title and author
// where there is none, and nothing else: never whether it was read, when, the stars, an opinion, or whose it is.
// Their terms ask for a name and a way to reach whoever made the app, one request at a time and no copying in bulk
// (openlibrary.org/developers/api, read 30 Dec 2026). They claim no rights over the details.

public enum BookLookUp {
    public static let name = "Open Library"
    public static let host = "openlibrary.org"
    static let most = 5
    /// Many times what five books come to, and the longest one look-up may take.
    public static let mostBytes = 1_000_000, longest: TimeInterval = 60

    public enum Problem: Error, Equatable, Sendable { case unreadable }

    /// What they know about a book.
    public struct Found: Codable, Sendable, Hashable, Identifiable {
        public var title: String
        public var author: String?
        /// When it was first published.
        public var year: Int?
        public var pages: Int?
        public var series: String?

        public init(title: String, author: String? = nil, year: Int? = nil, pages: Int? = nil, series: String? = nil) {
            self.title = title
            self.author = author
            self.year = year
            self.pages = pages
            self.series = series
        }

        public var id: String { [title, author ?? "", year.map(String.init) ?? ""].joined(separator: "|") }

        /// "Nora Fell, 2019, 312 pages, Harbour, book 2".
        public var line: String {
            [author, year.map(String.init), pages.map { "\($0) pages" }, series].compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// The look-up for one book. Nil with neither an ISBN nor a title.
    public static func request(for book: Book) -> URLRequest? {
        var asked: [URLQueryItem]
        if let isbn = book.isbn.flatMap(BookISBN.clean) {
            asked = [URLQueryItem(name: "q", value: "isbn:" + isbn)]
        } else {
            let title = ProfileText.oneLine(book.title)
            guard title.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            asked = [URLQueryItem(name: "title", value: title)]
            if let author = book.author { asked.append(URLQueryItem(name: "author", value: author)) }
        }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/search.json"
        parts.queryItems = asked + [URLQueryItem(name: "fields", value: "title,author_name,first_publish_year,number_of_pages_median,series_name,series_position"),
                                    URLQueryItem(name: "limit", value: String(most))]
        // A plus sign in a title would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(FoodLabels.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        return request
    }

    /// The books in a reply, the nearest first. Empty when they don't know it.
    public static func found(in data: Data) throws -> [Found] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let entries = json["docs"] as? [[String: Any]] else { throw Problem.unreadable }
        var seen = Set<String>()
        return entries.prefix(most).compactMap { entry -> Found? in
            guard let title = text(entry["title"], Book.maxTitle) else { return nil }
            let names = (entry["author_name"] as? [String] ?? []).prefix(2).compactMap { text($0, 60) }
            let series = text(first(entry["series_name"]), 90), place = text(first(entry["series_position"]), 6)
            let book = Found(title: title, author: names.isEmpty ? nil : names.joined(separator: " and "),
                             year: whole(entry["first_publish_year"], in: 1000...2200), pages: whole(entry["number_of_pages_median"], in: 1...20_000),
                             series: series.map { name in place.map { "\(name), book \($0)" } ?? name })
            return seen.insert(book.id).inserted ? book : nil
        }
    }

    private static func first(_ value: Any?) -> Any? { (value as? [Any])?.first ?? value }

    private static func text(_ value: Any?, _ most: Int) -> String? {
        let words = (value as? String) ?? (value as? NSNumber).map { "\($0)" }
        return Book.line(words, most)
    }

    private static func whole(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? Int, range.contains(number) else { return nil }
        return number
    }
}

/// The number on the back of a book. Kept as its 13 digits, whichever way it was given.
public enum BookISBN {
    /// Takes "0-00-000000-0", "978…" and a spreadsheet's `="9780000000002"`. Nil for any other barcode.
    public static func clean(_ text: String) -> String? {
        let letters = text.uppercased().filter { ($0.isASCII && $0.isNumber) || $0 == "X" }
        if letters.count == 13, letters.hasPrefix("978") || letters.hasPrefix("979") { return Barcode.clean(letters) }
        guard letters.count == 10, !letters.dropLast().contains("X") else { return nil }
        let values = letters.map { $0 == "X" ? 10 : $0.wholeNumberValue ?? 0 }
        let sum = zip(values, stride(from: 10, through: 1, by: -1)).reduce(0) { $0 + $1.0 * $1.1 }
        guard sum % 11 == 0 else { return nil }
        let start = "978" + letters.dropLast()
        let weighed = start.compactMap(\.wholeNumberValue).enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        return start + String((10 - weighed % 10) % 10)
    }
}
