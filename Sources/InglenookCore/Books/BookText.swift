import Foundation

/// The words the screens and answers use for books. Short, with no counting of days and nothing to keep up.
public enum BookText {
    /// "4½ stars", "1 star".
    public static func stars(_ halves: Int) -> String {
        let whole = halves / 2
        if halves % 2 == 0 { return whole == 1 ? "1 star" : "\(whole) stars" }
        return whole == 0 ? "½ a star" : "\(whole)½ stars"
    }

    /// "12 June 2026". The year is left out for this one.
    public static func day(_ stamp: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return formatter.string(from: date)
    }

    /// Under a title: "Nora Fell, finished 12 June, 4½ stars".
    /// - Parameter author: false where who wrote it is said already.
    public static func line(_ book: Book, now: Date = Date(), calendar: Calendar = .current, author: Bool = true) -> String {
        let writer = author ? book.author : nil
        var parts = [writer].compactMap { $0 }
        switch book.state {
        case .reading: parts.append(book.startedOn.map { "started \(day($0, now: now, calendar: calendar))" } ?? "reading")
        case .finished: parts.append(book.finishedOn.map { "finished \(day($0, now: now, calendar: calendar))" } ?? "finished")
        case .gaveUp: parts.append(book.finishedOn.map { "gave up \(day($0, now: now, calendar: calendar))" } ?? "gave up")
        case .wantToRead:
            if let who = book.lentBy { parts.append("lent by \(who)") } else if let who = book.recommendedBy { parts.append("\(who) recommended it") }
        }
        if let stars = book.halfStars { parts.append(self.stars(stars)) }
        guard !parts.isEmpty else { return book.state.label }
        // With no author first, the line starts with a small letter.
        if writer == nil { parts[0] = SearchShield.capitalisedFirst(parts[0]) }
        return parts.joined(separator: ", ")
    }

    /// Which of a few colours a drawn cover has: the same each time for one title. No picture is ever fetched.
    public static func cover(_ title: String, of colours: Int) -> Int {
        guard colours > 0 else { return 0 }
        return ProfileText.folded(title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colours
    }

    /// "QH" for "The Quiet Harbour".
    public static func initials(_ title: String) -> String {
        BookWords.key(title).split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    public static func count(_ books: Int) -> String { books == 1 ? "1 book" : "\(books) books" }

    /// "a, b and c".
    static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " and " + last
    }

    /// Said once a book is logged. The question is one line, once, and nothing follows it up.
    public static let howWasIt = "How was it?"

    public static func logged(_ book: Book, wasHere: Bool, asks: Bool, now: Date = Date(), calendar: Calendar = .current) -> String {
        let today = MealDay.stamp(now, calendar: calendar)
        func when(_ stamp: String?) -> String {
            guard let stamp, stamp != today else { return "" }
            return ", " + day(stamp, now: now, calendar: calendar)
        }
        let words = switch book.state {
        case .finished: "\(book.named) is down as finished\(when(book.finishedOn))."
        case .reading: "You're reading \(book.named)\(when(book.startedOn))."
        case .gaveUp: "\(book.named) is down as given up."
        case .wantToRead: wasHere ? "\(book.named) is on your want to read list." : "\(book.named) is on your want to read list now."
        }
        return asks ? words + " " + howWasIt : words
    }

    /// One book, to show someone by a tap. What they thought goes only when they ask for it.
    public static func share(_ book: Book, withWords: Bool) -> String {
        guard withWords else { return book.named }
        return [book.named, book.halfStars.map(stars), book.opinion].compactMap { $0 }.joined(separator: "\n")
    }

    /// Several books, to show someone by a tap: titles and authors, and nothing else. One they marked Only me
    /// for itself is left out.
    public static func share(_ books: [Book], called name: String) -> String {
        ([name] + books.filter { $0.onlyMe != true }.map { "- " + $0.named }).joined(separator: "\n")
    }
}

/// What to read next, chosen by plain code from their own want to read list, with the reason in a few words.
public enum BookNext {
    public struct Pick: Sendable, Hashable {
        public var book: Book
        public var why: String
    }

    /// Every one on the list, the best first: something lent, since it has to go back; an author they gave four
    /// stars or more; one somebody recommended; then whichever has waited longest.
    public static func picks(in shelf: MyBooks) -> [Pick] {
        var liked: [String: Book] = [:]
        for book in shelf.books where (book.halfStars ?? 0) >= 8 {
            guard let author = book.author.map(BookWords.surname), !author.isEmpty else { continue }
            if (liked[author]?.halfStars ?? 0) < (book.halfStars ?? 0) { liked[author] = book }
        }
        let ranked = shelf.wanted.enumerated().map { place, book -> (rank: Int, place: Int, pick: Pick) in
            if let who = book.lentBy { return (0, place, Pick(book: book, why: "\(who) lent it to you")) }
            if let before = book.author.map(BookWords.surname).flatMap({ liked[$0] }), let stars = before.halfStars {
                return (1, place, Pick(book: book, why: "You gave \(before.title) \(BookText.stars(stars))"))
            }
            if let who = book.recommendedBy { return (2, place, Pick(book: book, why: "\(who) recommended it")) }
            return (3, place, Pick(book: book, why: place == 0 ? "It has waited longest" : "It's on your list"))
        }
        return ranked.sorted { ($0.rank, $0.place) < ($1.rank, $1.place) }.map { $0.pick }
    }
}

/// Something their books say about what they like, offered for their profile and never added by itself. It
/// follows the learning switch for My books, which starts at Ask me.
public enum BookHabits {
    /// An author with three or more books at four stars or over: "Books by Nora Fell".
    public static func offer(in shelf: MyBooks, likes: [ProfileTag], learning: LearningMode) -> (author: String, like: String)? {
        guard learning != .off else { return nil }
        let known = Set(likes.map { ProfileText.folded($0.text) })
        let groups = Dictionary(grouping: shelf.books.filter { $0.wasRead && $0.author != nil && ($0.halfStars ?? 0) >= 8 }) { ProfileText.folded($0.author ?? "") }
        for (key, books) in groups.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) where books.count >= 3 {
            guard !shelf.passedOver.contains(key), let author = books[0].author else { continue }
            let like = "Books by \(author)"
            guard like.count <= ProfileTag.maxLength, !known.contains(ProfileText.folded(like)) else { continue }
            return (author, like)
        }
        return nil
    }
}
