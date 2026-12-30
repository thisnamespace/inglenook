import Foundation

/// What is said back about their books. Plain facts from the list: what they read, when, and what they thought, in
/// the words they used. No count of days, nothing to keep up, and a goal only when they typed one.
public enum BookAnswers {
    static let most = 8

    /// "You gave The Quiet Harbour by Nora Fell 4½ stars, and finished it on 12 June. You said: “…”".
    public static func whatTheyThought(_ book: Book, now: Date = Date(), calendar: Calendar = .current) -> String {
        func day(_ stamp: String) -> String { BookText.day(stamp, now: now, calendar: calendar) }
        var first: String
        switch book.state {
        case .finished: first = book.finishedOn.map { "You finished \(book.named) on \(day($0))" } ?? "You've read \(book.named)"
        case .reading: first = "You're reading \(book.named)"
        case .gaveUp: first = "You gave up on \(book.named)"
        case .wantToRead: first = "\(book.named) is on your want to read list"
        }
        if let stars = book.halfStars { first += ", and gave it \(BookText.stars(stars))" }
        if let opinion = book.opinion { return first + ". You said: \u{201C}\(opinion)\u{201D}" }
        return first + (book.wasRead ? ". You haven't said what you thought." : ".")
    }

    public static func notHere(_ title: String) -> String { "\(title) isn't in your books. Nothing was sent." }

    /// "The Quiet Harbour by Nora Fell, 4½ stars".
    private static func short(_ book: Book) -> String {
        book.named + (book.halfStars.map { ", " + BookText.stars($0) } ?? "")
    }

    private static func list(_ books: [Book]) -> String {
        let shown = books.prefix(most).map(short)
        let more = books.count - shown.count
        return shown.joined(separator: "; ") + (more > 0 ? "; and \(more) more, on the screen." : ".")
    }

    /// "3 books last summer: …". Their own goal is said only for its own year, and only once they set one.
    public static func span(_ span: BookSpan, in shelf: MyBooks) -> String {
        let read = shelf.read(from: span.from, to: span.to)
        guard !read.isEmpty else { return "Nothing is down as finished \(span.label)." }
        var words = "\(BookText.count(read.count)) \(span.label): " + list(read)
        if span.from.hasSuffix("-01-01"), span.to.hasSuffix("-01-01"), let year = Int(span.from.prefix(4)), let goal = shelf.goalLine(in: year) {
            words += " That's \(goal)."
        }
        return words
    }

    public static func by(_ author: String, in shelf: MyBooks) -> String {
        let found = shelf.by(author)
        guard !found.isEmpty else { return "Nothing by \(BookWords.tidied(author)) is in your books." }
        return "By \(found[0].author ?? BookWords.tidied(author)): " + list(found)
    }

    public static func stars(atLeast halves: Int, in shelf: MyBooks) -> String {
        let found = shelf.rated(atLeast: halves)
        guard !found.isEmpty else { return "You haven't given a book \(BookText.stars(halves)) yet." }
        return "\(BookText.stars(halves))\(halves < 10 ? " or more" : ""): " + found.prefix(most).map(\.named).joined(separator: "; ")
            + (found.count > most ? "; and \(found.count - most) more, on the screen." : ".")
    }

    public static func mentioning(_ words: String, in shelf: MyBooks) -> String {
        let found = shelf.search(BookWords.searched(words))
        return found.isEmpty ? "Nothing in your books has \u{201C}\(words)\u{201D} in it." : list(found)
    }

    public static func reading(in shelf: MyBooks) -> String {
        let now = shelf.reading
        return now.isEmpty ? "Nothing is down as being read now." : "You're reading \(BookText.list(now.map(\.named)))."
    }

    public static func wanted(in shelf: MyBooks) -> String {
        let wanted = shelf.wanted
        guard !wanted.isEmpty else { return empty }
        let shown = wanted.prefix(most).map(\.named)
        return "On your list: " + shown.joined(separator: "; ") + (wanted.count > most ? "; and \(wanted.count - most) more, on the screen." : ".")
    }

    static let empty = "Your want to read list is empty. Say \u{201C}I want to read\u{201D} and a title, and it goes on."

    /// "How about The Salt Road by Jo Reed? Gran lent it to you. Or Low Water: it's on your list."
    public static func next(in shelf: MyBooks) -> String {
        let picks = BookNext.picks(in: shelf)
        guard let first = picks.first else { return empty }
        var words = "How about \(first.book.named)? \(first.why)."
        if picks.count > 1 { words += " Or \(picks[1].book.named)." }
        return words
    }

    // MARK: Asked first

    /// Said when it may not be a book. A yes adds it.
    public static func isItABook(_ book: Book) -> String { "Is \u{201C}\(book.title)\u{201D} a book? Shall I add it to yours?" }
    public static let leftOut = "OK, I've left it."
    /// Words from Siri or a Shortcut could be anyone's, so they wait for a tap (rule 4).
    public static func handedOver(_ book: Book) -> String {
        "Those words came from Siri or a Shortcut, so \(book.named) isn't in your books yet. If they're yours, tap Add it."
    }

    public static func kept(_ book: Book, words: String?, halfStars: Int?) -> String {
        if words != nil { return "Kept with \(book.title), in your own words." }
        return halfStars.map { "\(BookText.stars($0)) for \(book.title)." } ?? "Kept."
    }

    public static let notStarted = "My books is where you can keep what you read and what you thought of it. It's yours alone. Tap to start."
    public static let here = "Here they are."
    public static let couldNotKeep = "That couldn't be kept. Nothing has changed."
    public static let handedOverWords = "Those words came from Siri or a Shortcut, so I haven't kept them. If they're yours, open the book and add them."
    /// The vault holds another person's, from a copy.
    public static let notYours = "The books on this device belong to someone else, so I haven't added anything."
}

extension MyBooks {
    /// Everything by one author, the last finished first, by their whole name or their surname.
    public func by(_ author: String) -> [Book] {
        let wanted = ProfileText.folded(author), surname = BookWords.surname(author)
        guard !wanted.isEmpty else { return [] }
        let theirs = books.filter { $0.author != nil }
        let whole = theirs.filter { ProfileText.folded($0.author ?? "").contains(wanted) }
        let found = whole.isEmpty && !wanted.contains(" ") ? theirs.filter { BookWords.surname($0.author ?? "") == surname } : whole
        return found.sorted { ($0.finishes.last ?? "", $0.addedAt) > ($1.finishes.last ?? "", $1.addedAt) }
    }

    /// The authors here, with how many books, in order of name.
    public var authors: [(name: String, books: [Book])] {
        let groups = Dictionary(grouping: books.filter { $0.author != nil }) { ProfileText.folded($0.author ?? "") }
        return groups.values.map { (name: $0[0].author ?? "", books: $0) }
            .sorted { (BookWords.surname($0.name), $0.name) < (BookWords.surname($1.name), $1.name) }
    }

    public func rated(atLeast halves: Int) -> [Book] {
        books.filter { ($0.halfStars ?? 0) >= halves }
            .sorted { ($0.halfStars ?? 0, $0.finishes.last ?? "") > ($1.halfStars ?? 0, $1.finishes.last ?? "") }
    }

    /// Keeps what they thought: words under any there already, and stars in place of any before.
    @discardableResult
    public mutating func keep(words: String?, halfStars: Int?, for id: Book.ID) -> BookLogged? {
        guard let before = book(id) else { return nil }
        change(id) { book in
            if let words { book.add(opinion: words) }
            if let halfStars, (1...10).contains(halfStars) { book.halfStars = halfStars }
        }
        return BookLogged(id: id, before: before)
    }
}

extension BookWords {
    /// "the sea" as "sea": the words worth looking for.
    static func searched(_ words: String) -> String {
        let left = words.split(separator: " ").filter { !["the", "a", "an", "about", "of", "with"].contains($0.lowercased()) }
        return left.isEmpty ? words : left.joined(separator: " ")
    }
}

/// What a brain may be shown of their books, and for which questions (rule 8). Only a question about their books,
/// only one plain code couldn't answer, and only with My books switched on for brains in Connections, which starts
/// off. One marked Only me never leaves the device, whatever is chosen, and every book starts that way.
public enum BookBrief {
    /// The most Apple's on-device model is shown, whose window is small, and any other.
    static let mostHere = 24, mostElsewhere = 200

    private static let about = [
        "my books", "books i", "book i", "books have i", "book have i", "books did i", "book did i", "books that i", "authors i", "author i", "authors have i", "novels i", "novel i",
        "my reading list", "what i ve read", "what i have read"
    ]

    /// Whether a question is about their books. One that asks for something to be done is an ordinary question.
    public static func isAbout(_ text: String) -> Bool {
        guard text.count <= 400 else { return false }
        let line = " " + BookAsk.plain(text) + " "
        // "A book I liked" is a thing, and "book a table" is something to do.
        let things = line.replacingOccurrences(of: #" (a|the|which|what|my|that|any|last|first|other) book "#, with: " $1 novel ", options: .regularExpression)
        guard MovementQuestion.asksNoChange(things) else { return false }
        return about.contains { line.contains(" " + $0 + " ") }
    }

    /// The books, those with a word of the question in them first, then the last finished. `ContextGate` then cuts them
    /// to the level chosen: titles and authors, or with the days, the stars and the opinions.
    public static func items(_ shelf: MyBooks, for question: String, onDevice: Bool, now: Date, calendar: Calendar) -> [ContextItem] {
        let skip: Set<String> = ["the", "and", "book", "books", "which", "what", "have", "read", "did", "was", "were", "are", "that", "with", "about", "for", "any"]
        let words = Set(BookAsk.plain(question).split(separator: " ").map(String.init)).filter { $0.count > 2 && !skip.contains($0) }
        func score(_ book: Book) -> Int {
            let all = ProfileText.folded([book.title, book.author, book.series, book.opinion].compactMap { $0 }.joined(separator: " "))
            return words.filter { all.contains($0) }.count
        }
        let scored = shelf.books.map { (book: $0, score: score($0), last: $0.finishes.last ?? "") }
        let sorted = scored.sorted { ($0.score, $0.last, $0.book.addedAt) > ($1.score, $1.last, $1.book.addedAt) }
        return sorted.prefix(onDevice ? mostHere : mostElsewhere).map { entry in
            let book = entry.book
            var detail = [book.state.label]
            if let day = book.finishedOn, book.state == .finished { detail.append(BookText.day(day, now: now, calendar: calendar)) }
            if let stars = book.halfStars { detail.append(BookText.stars(stars)) }
            if let series = book.series { detail.append(series) }
            if let opinion = book.opinion { detail.append("They thought: " + String(ProfileText.oneLine(opinion).prefix(300))) }
            return ContextItem(id: "book-" + String(book.id.uuidString.prefix(8)).lowercased(), source: .myBooks, title: book.named, detail: detail.joined(separator: ". "),
                               onlyMe: shelf.isOnlyMe(book))
        }
    }

    /// Added to the brain's instructions for such a question.
    public static let manner = """
        The books in the context are the person asking's own list, with what they thought in their own words. Answer only from it, and say so if it isn't \
        there. Don't count streaks or tell them to read more. Answer in words only: propose no action, skill or memory.
        """

    /// Said when the answer tried to change something.
    public static let noChanges = "An answer about your books can't change anything."
}

extension Vault {
    /// Whether this brain may be shown any of the books. Off to start with for all of them, and at Nothing for any that
    /// leaves the device until the person chooses more and has books that aren't Only me.
    public func booksMayGo(to kind: BrainKind) -> Bool {
        guard booksOpen, policy.allows(.read, on: .myBooks), !books.books.isEmpty else { return false }
        guard kind.leavesDevice else { return true }
        return policy.cloudVisibility(for: .myBooks, yourKey: kind.usesYourKey) > .none && books.books.contains { !books.isOnlyMe($0) }
    }
}
