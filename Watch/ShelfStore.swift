import Foundation

/// The watch's two small files, shared by its app and its complications. The page can't be read while the watch is
/// locked, which is what watchOS does off the wrist when it has a passcode; it can still be replaced, or deleted, then.
/// What was tapped is ids and times, never a word, so it can be read whenever the phone is there to take it.
/// The design is at the top of `WatchPage.swift`.
enum ShelfStore {
    static let appGroup = "group.com.thisnamespace.inglenook"

    private static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }
    private static var pageURL: URL? { folder?.appendingPathComponent("page.json") }
    private static var marksURL: URL? { folder?.appendingPathComponent("marks.json") }

    static func load() -> WatchShelf {
        let page = read(WatchPage.self, from: pageURL)
        return WatchShelf(page: page, marks: read(WatchMarks.self, from: marksURL) ?? WatchMarks())
    }

    static func save(_ shelf: WatchShelf) {
        write(shelf.page, to: pageURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        write(shelf.marks.isEmpty ? nil : shelf.marks, to: marksURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private static func read<T: Decodable>(_ type: T.Type, from url: URL?) -> T? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return WatchTalk.decode(type, from: data)
    }

    /// Nothing to keep is no file at all.
    private static func write<T: Encodable>(_ value: T?, to url: URL?, options: Data.WritingOptions) {
        guard var url else { return }
        guard let value, let data = WatchTalk.encode(value) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard (try? data.write(to: url, options: options)) != nil else { return }
        // In no backup: it is for this watch's screen now, and the phone sends it again.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
