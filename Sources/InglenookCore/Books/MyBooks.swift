import Foundation

// My books (30 Dec 2026): what one person has read, is reading and wants to read, and what they thought, in
// their own words. It is theirs and not the family's. It is in the vault, listed in What Inglenook knows, and goes
// only between that person's own devices, sealed. Every book starts Only me. No screen, widget, notification or
// Board outside this one says anything about it, and a brain is shown it only for a question about books, at the
// level chosen in Connections, which starts at Off (`BookBrief`), and one that is Only me never leaves the device. Nothing here counts days or sets a target: a goal
// is there only if they type one.

public enum BookState: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case reading, finished, wantToRead, gaveUp

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .reading: "Reading"
        case .finished: "Finished"
        case .wantToRead: "Want to read"
        case .gaveUp: "Gave up"
        }
    }
}

public enum BookFormat: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case paper, kindle, audio

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .paper: "Paper"
        case .kindle: "Kindle"
        case .audio: "Audio"
        }
    }
}

/// Words from a book, as typed.
public struct BookQuote: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 2_000

    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxLength))
    }
}

/// One book. Everything but the title may be missing.
public struct Book: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitle = 200
    public static let maxOpinion = 10_000
    public static let maxQuotes = 50
    public static let maxEarlier = 30

    public var id: UUID
    public var title: String
    public var author: String?
    public var state: BookState
    /// Days, as "2026-12-30" (`MealDay`), so a day is the same day wherever the phone is.
    public var startedOn: String?
    /// The day it was finished, or given up.
    public var finishedOn: String?
    /// The days it was finished before, for one read again. Oldest first.
    public var earlier: [String]
    /// Stars in halves, from 1 to 10: 9 is four and a half.
    public var halfStars: Int?
    /// What they thought, word for word.
    public var opinion: String?
    public var format: BookFormat?
    public var lentBy: String?
    public var recommendedBy: String?
    public var quotes: [BookQuote]
    public var isbn: String?
    public var year: Int?
    public var pages: Int?
    /// "Harbour, book 2".
    public var series: String?
    public var addedAt: Date
    /// Whether it is Only me. Nil follows the choice for all of them (`MyBooks.keepsOnlyMe`).
    public var onlyMe: Bool?

    public init(id: UUID = UUID(), title: String, author: String? = nil, state: BookState = .wantToRead, startedOn: String? = nil,
                finishedOn: String? = nil, earlier: [String] = [], halfStars: Int? = nil, opinion: String? = nil,
                format: BookFormat? = nil, lentBy: String? = nil, recommendedBy: String? = nil, quotes: [BookQuote] = [],
                isbn: String? = nil, year: Int? = nil, pages: Int? = nil, series: String? = nil, addedAt: Date = Date(),
                onlyMe: Bool? = nil) {
        self.id = id
        self.title = Self.line(title, Self.maxTitle) ?? ""
        self.author = Self.line(author, 120)
        self.state = state
        self.startedOn = startedOn
        self.finishedOn = finishedOn
        self.earlier = Array(earlier.suffix(Self.maxEarlier))
        self.halfStars = halfStars.flatMap { (1...10).contains($0) ? $0 : nil }
        self.opinion = Self.words(opinion)
        self.format = format
        self.lentBy = Self.line(lentBy, 60)
        self.recommendedBy = Self.line(recommendedBy, 60)
        self.quotes = Array(quotes.prefix(Self.maxQuotes))
        self.isbn = isbn
        self.year = year
        self.pages = pages
        self.series = Self.line(series, 120)
        self.addedAt = addedAt
        self.onlyMe = onlyMe
    }

    enum CodingKeys: String, CodingKey {
        case id, title, author, state, startedOn, finishedOn, earlier, halfStars, opinion, format, lentBy, recommendedBy, quotes
        case isbn, year, pages, series, addedAt, onlyMe
    }

    /// A detail a version can't read is left out, never the book.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        state = try c.decode(BookState.self, forKey: .state)
        author = try? c.decodeIfPresent(String.self, forKey: .author)
        startedOn = try? c.decodeIfPresent(String.self, forKey: .startedOn)
        finishedOn = try? c.decodeIfPresent(String.self, forKey: .finishedOn)
        earlier = (try? c.decodeIfPresent([String].self, forKey: .earlier)) ?? []
        halfStars = try? c.decodeIfPresent(Int.self, forKey: .halfStars)
        opinion = try? c.decodeIfPresent(String.self, forKey: .opinion)
        format = try? c.decodeIfPresent(BookFormat.self, forKey: .format)
        lentBy = try? c.decodeIfPresent(String.self, forKey: .lentBy)
        recommendedBy = try? c.decodeIfPresent(String.self, forKey: .recommendedBy)
        quotes = ((try? c.decodeIfPresent([Lenient<BookQuote>].self, forKey: .quotes)) ?? []).compactMap(\.value)
        isbn = try? c.decodeIfPresent(String.self, forKey: .isbn)
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        pages = try? c.decodeIfPresent(Int.self, forKey: .pages)
        series = try? c.decodeIfPresent(String.self, forKey: .series)
        addedAt = (try? c.decodeIfPresent(Date.self, forKey: .addedAt)) ?? .distantPast
        onlyMe = try? c.decodeIfPresent(Bool.self, forKey: .onlyMe)
    }

    /// One line of words, or nil for nothing.
    static func line(_ text: String?, _ most: Int) -> String? {
        guard let text else { return nil }
        let line = String(ProfileText.oneLine(text).prefix(most))
        return line.isEmpty ? nil : line
    }

    /// Their own words: only the space round them is taken off.
    static func words(_ text: String?) -> String? {
        guard let text else { return nil }
        let words = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxOpinion))
        return words.isEmpty ? nil : words
    }

    /// "The Quiet Harbour by Nora Fell".
    public var named: String { author.map { "\(title) by \($0)" } ?? title }

    /// Every day it was finished, oldest first. None for one given up.
    public var finishes: [String] { state == .gaveUp ? earlier : (earlier + [finishedOn].compactMap { $0 }) }

    /// Whether it has ever been read to the end.
    public var wasRead: Bool { state == .finished || !earlier.isEmpty }

    // MARK: Changing

    /// Begun. One read before keeps the day it was finished.
    public mutating func start(on day: String) {
        putPastAway()
        state = .reading
        startedOn = day
    }

    /// Finished. Said twice for the same day changes nothing, and a book read again keeps the day before.
    public mutating func finish(on day: String) {
        if finishedOn != day { putPastAway() }
        state = .finished
        finishedOn = day
        if let begun = startedOn, begun > day { startedOn = nil }
    }

    public mutating func giveUp(on day: String) {
        putPastAway()
        state = .gaveUp
        finishedOn = day
    }

    public mutating func want() {
        putPastAway()
        state = .wantToRead
        startedOn = nil
    }

    private mutating func putPastAway() {
        if state == .finished, let last = finishedOn, !earlier.contains(last) {
            earlier = Array((earlier + [last]).sorted().suffix(Self.maxEarlier))
        }
        if state != .reading { startedOn = nil }
        finishedOn = nil
    }

    /// Adds to what they thought, under what is there. Never changes a word of it.
    public mutating func add(opinion words: String) {
        guard let words = Self.words(words), opinion?.contains(words) != true else { return }
        opinion = Self.words([opinion, words].compactMap { $0 }.joined(separator: "\n\n"))
    }

    /// Everything about it but the title, the author, the days, the stars and the opinion, as a form leaves it, tidied.
    public mutating func takeRest(of form: Book) {
        format = form.format
        lentBy = Self.line(form.lentBy, 60)
        recommendedBy = Self.line(form.recommendedBy, 60)
        quotes = Array(form.quotes.map { BookQuote(id: $0.id, text: $0.text) }.filter { !$0.text.isEmpty }.prefix(Self.maxQuotes))
        isbn = form.isbn
        year = form.year
        pages = form.pages
        series = Self.line(form.series, 120)
        addedAt = form.addedAt
        onlyMe = form.onlyMe
    }

    /// The details a look-up gave, only where there are none. What they wrote is never changed.
    public mutating func take(_ found: BookLookUp.Found) {
        if title.isEmpty { title = Self.line(found.title, Self.maxTitle) ?? "" }
        author = author ?? Self.line(found.author, 120)
        year = year ?? found.year
        pages = pages ?? found.pages
        series = series ?? Self.line(found.series, 120)
    }

    /// Fills in what isn't known from another record of the same book. What is here already stays.
    mutating func fill(from other: Book) {
        author = author ?? other.author
        halfStars = halfStars ?? other.halfStars
        format = format ?? other.format
        lentBy = lentBy ?? other.lentBy
        recommendedBy = recommendedBy ?? other.recommendedBy
        isbn = isbn ?? other.isbn
        year = year ?? other.year
        pages = pages ?? other.pages
        series = series ?? other.series
        if let theirs = other.opinion { add(opinion: theirs) }
        let had = Set(quotes.map(\.text))
        quotes = Array((quotes + other.quotes.filter { !had.contains($0.text) }).prefix(Self.maxQuotes))
    }

    /// The same, for one brought in from a file: how far they got, and the days, come with it.
    mutating func join(_ other: Book) {
        let rank: (BookState) -> Int = { state in
            switch state {
            case .wantToRead: 0
            case .reading: 1
            case .gaveUp: 2
            case .finished: 3
            }
        }
        let days = Set(earlier + other.earlier + (state == .finished ? [finishedOn] : []).compactMap { $0 }
            + (other.state == .finished ? [other.finishedOn] : []).compactMap { $0 })
        if rank(other.state) > rank(state) {
            state = other.state
            startedOn = other.startedOn ?? startedOn
            finishedOn = other.finishedOn
        } else if other.state == state {
            startedOn = startedOn ?? other.startedOn
            finishedOn = finishedOn ?? other.finishedOn
        }
        if state == .finished { finishedOn = days.max() ?? finishedOn }
        earlier = Array(days.subtracting(state == .finished ? [finishedOn].compactMap { $0 } : []).sorted().suffix(Self.maxEarlier))
        fill(from: other)
    }
}

/// How titles and people are set side by side, so one book said two ways is one book.
enum BookWords {
    /// "The Quiet Harbour: a Novel" as "quiet harbour a novel".
    static func key(_ title: String) -> String {
        var words = ProfileText.folded(title).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "'", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.count > 1, let first = words.first, ["the", "a", "an"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    /// The title without what follows a colon or is in brackets.
    static func short(_ title: String) -> String {
        let cut = title.firstIndex { $0 == ":" || $0 == "(" }.map { String(title[..<$0]) } ?? title
        let key = key(cut)
        return key.isEmpty ? self.key(title) : key
    }

    /// The first author's surname: "Nora Fell", "Fell, Nora" and "N. Fell and Jo Reed" are all "fell".
    static func surname(_ author: String) -> String {
        let folded = ProfileText.folded(author)
        let first = folded.components(separatedBy: " and ").first?.components(separatedBy: "&").first ?? folded
        let parts = first.split(separator: ",").map { $0.split { !$0.isLetter && $0 != "'" && $0 != "-" }.map(String.init) }
        guard let start = parts.first else { return "" }
        // "Fell, Nora": one word before the comma. "Nora Fell, Jo Reed" is two people.
        return (start.count == 1 ? start.first : start.last) ?? ""
    }

    static func same(_ a: Book, _ b: Book) -> Bool {
        if let one = a.isbn, let other = b.isbn, one == other { return true }
        let left = a.author.map(surname) ?? "", right = b.author.map(surname) ?? ""
        let bothKnown = !left.isEmpty && !right.isEmpty
        if bothKnown, left != right { return false }
        if key(a.title) == key(b.title) { return !key(a.title).isEmpty }
        return bothKnown && short(a.title) == short(b.title)
    }
}

/// Finds a book among many without comparing it with every one: a file may hold thousands.
struct BookIndex {
    private var places: [String: [Int]] = [:]

    init(_ books: [Book]) {
        for (place, book) in books.enumerated() { add(book, at: place) }
    }

    private static func keys(_ book: Book) -> Set<String> {
        var keys: Set<String> = ["t " + BookWords.key(book.title), "s " + BookWords.short(book.title)]
        if let isbn = book.isbn { keys.insert("i " + isbn) }
        return keys
    }

    mutating func add(_ book: Book, at place: Int) {
        for key in Self.keys(book) { places[key, default: []].append(place) }
    }

    func place(of book: Book, in books: [Book]) -> Int? {
        let near = Set(Self.keys(book).flatMap { places[$0] ?? [] }).sorted()
        return near.first { books.indices.contains($0) && BookWords.same(books[$0], book) }
    }
}

/// A number of books to read in a year. There only if they typed one.
public struct BookGoal: Codable, Sendable, Hashable {
    public var year: Int
    public var count: Int

    public init(year: Int, count: Int) {
        self.year = year
        self.count = min(max(count, 1), 1_000)
    }
}

/// A book logged, with what it was before for Undo. Nil when it was new.
public struct BookLogged: Sendable, Hashable {
    public var id: Book.ID
    public var before: Book?
}

/// One person's books.
public struct MyBooks: Codable, Sendable, Equatable {
    public static let most = 5_000

    /// Whether they have started it. Until then nothing they say is taken for a book.
    public var isOn: Bool
    /// Whose they are: a profile in People. Nil belongs to whoever this device is.
    public var person: FamilyProfile.ID?
    public private(set) var books: [Book]
    /// Every book is Only me unless it says otherwise. On to start with.
    public var keepsOnlyMe: Bool
    public var goal: BookGoal?
    /// Authors not to offer for their likes again, in order.
    public private(set) var passedOver: [String]

    public init(isOn: Bool = false, person: FamilyProfile.ID? = nil, books: [Book] = [], keepsOnlyMe: Bool = true, goal: BookGoal? = nil,
                passedOver: [String] = []) {
        self.isOn = isOn
        self.person = person
        self.books = books
        self.keepsOnlyMe = keepsOnlyMe
        self.goal = goal
        self.passedOver = passedOver
    }

    public static let empty = MyBooks()

    enum CodingKeys: String, CodingKey { case isOn, person, books, keepsOnlyMe, goal, passedOver }

    /// One book this build can't read is dropped, not the rest (`VaultLoss` notices).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
        person = try? c.decodeIfPresent(UUID.self, forKey: .person)
        books = ((try? c.decodeIfPresent([Lenient<Book>].self, forKey: .books)) ?? []).compactMap(\.value)
        // Read as on when it can't be read: never less private than was chosen.
        keepsOnlyMe = (try? c.decodeIfPresent(Bool.self, forKey: .keepsOnlyMe)) ?? true
        goal = try? c.decodeIfPresent(BookGoal.self, forKey: .goal)
        passedOver = (try? c.decodeIfPresent([String].self, forKey: .passedOver)) ?? []
    }

    // MARK: Reading

    public func book(_ id: Book.ID) -> Book? { books.first { $0.id == id } }

    public func isOnlyMe(_ book: Book) -> Bool { book.onlyMe ?? keepsOnlyMe }

    /// Being read now, the last begun first.
    public var reading: [Book] { of(.reading).sorted { ($0.startedOn ?? "", $0.addedAt) > ($1.startedOn ?? "", $1.addedAt) } }

    /// To read, in the order they were added.
    public var wanted: [Book] { of(.wantToRead).sorted { $0.addedAt < $1.addedAt } }

    public func of(_ state: BookState) -> [Book] { books.filter { $0.state == state } }

    /// Read to the end, the last finished first, and those with no day after the rest.
    public var read: [Book] {
        books.filter(\.wasRead).sorted { ($0.finishes.last ?? "", $0.addedAt) > ($1.finishes.last ?? "", $1.addedAt) }
    }

    /// Finished between two days, the first counted and the last not.
    public func read(from first: String, to last: String) -> [Book] {
        read.filter { $0.finishes.contains { $0 >= first && $0 < last } }
    }

    public func read(in year: Int) -> [Book] { read(from: "\(year)-01-01", to: "\(year + 1)-01-01") }

    /// The years something was finished in, newest first.
    public var years: [Int] { Set(books.flatMap(\.finishes).compactMap { Int($0.prefix(4)) }).sorted(by: >) }

    /// The one these words name, by title, and by author when one is given.
    public func find(title: String, author: String? = nil) -> Book? {
        let wanted = Book(title: title, author: author)
        guard !wanted.title.isEmpty else { return nil }
        return books.first { BookWords.same($0, wanted) }
            ?? books.first { author == nil && BookWords.short($0.title) == BookWords.key(title) }
    }

    /// Any with every one of these words in its title, author, series, opinion, quotes, or who it came from.
    public func search(_ words: String) -> [Book] {
        let wanted = ProfileText.folded(words).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !wanted.isEmpty else { return books }
        return books.filter { book in
            let all = ProfileText.folded(([book.title, book.author, book.series, book.opinion, book.lentBy, book.recommendedBy].compactMap { $0 }
                + book.quotes.map(\.text)).joined(separator: " "))
            return wanted.allSatisfy(all.contains)
        }
    }

    /// "9 of the 12 you set for 2026". Nil with no goal, or for a year gone by.
    public func goalLine(in year: Int) -> String? {
        guard let goal, goal.year == year else { return nil }
        return "\(read(in: year).count) of the \(goal.count) you set for \(year)"
    }

    // MARK: Changing

    /// Adds a book, or puts what was said with the one already here. Nil when there is no title, or no room.
    /// - Parameter day: for a book that says no day of its own. Nil leaves it with none.
    @discardableResult
    public mutating func log(_ said: Book, on day: String?) -> BookLogged? {
        guard !said.title.isEmpty else { return nil }
        if let index = books.firstIndex(where: { BookWords.same($0, said) }) {
            let before = books[index]
            guard let when = (said.state == .reading ? said.startedOn : said.finishedOn) ?? day else {
                if before.state != said.state, said.state != .wantToRead { books[index].state = said.state }
                books[index].fill(from: said)
                return BookLogged(id: before.id, before: before)
            }
            if Self.isSameReading(before, as: said.state, on: when) {
                // Said again, or put right: never a second reading.
                if let given = said.finishedOn { books[index].finishedOn = given }
            } else {
                books[index].move(to: said.state, on: when)
            }
            // What was just said is the newer word on these.
            if let stars = said.halfStars { books[index].halfStars = stars }
            if let format = said.format { books[index].format = format }
            books[index].fill(from: said)
            return BookLogged(id: before.id, before: before)
        }
        guard books.count < Self.most else { return nil }
        var book = said
        switch said.state {
        case .reading: book.startedOn = said.startedOn ?? day
        case .finished, .gaveUp: book.finishedOn = said.finishedOn ?? day
        case .wantToRead: break
        }
        books.append(book)
        return BookLogged(id: book.id, before: nil)
    }

    /// Finished or given up already, and within a month of when it is said to be.
    private static func isSameReading(_ book: Book, as state: BookState, on day: String) -> Bool {
        guard book.state == state, state == .finished || state == .gaveUp, let last = book.finishedOn,
              let days = MealDay.days(from: last, to: day) else { return false }
        return abs(days) <= 31
    }

    public mutating func undo(_ logged: BookLogged) {
        guard let index = books.firstIndex(where: { $0.id == logged.id }) else { return }
        if let before = logged.before { books[index] = before } else { books.remove(at: index) }
    }

    public mutating func change(_ id: Book.ID, _ edit: (inout Book) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        edit(&books[index])
    }

    public mutating func delete(_ id: Book.ID) { books.removeAll { $0.id == id } }

    mutating func restore(_ book: Book) { books.append(book) }

    public mutating func delete(_ ids: Set<Book.ID>) { books.removeAll { ids.contains($0.id) } }

    /// Brings books in, each put with the one it is already or added as it is. Returns how many were new and
    /// how many were here.
    @discardableResult
    public mutating func bringIn(_ found: [Book]) -> (added: Int, joined: Int) {
        var added = 0, joined = 0
        var index = BookIndex(books)
        for book in found where !book.title.isEmpty {
            if let place = index.place(of: book, in: books) {
                books[place].join(book)
                joined += 1
            } else if books.count < Self.most {
                index.add(book, at: books.count)
                books.append(book)
                added += 1
            }
        }
        return (added, joined)
    }

    public mutating func passOver(_ author: String) {
        let key = ProfileText.folded(author)
        guard !key.isEmpty, !passedOver.contains(key) else { return }
        passedOver.append(key)
    }
}

extension Book {
    /// Moves it along, keeping the days it was read before.
    public mutating func move(to state: BookState, on day: String) {
        switch state {
        case .reading: if self.state != .reading { start(on: day) }
        case .finished: finish(on: day)
        case .gaveUp: giveUp(on: day)
        // Wanting to read one that is being read says nothing new.
        case .wantToRead: if self.state != .wantToRead, self.state != .reading { want() }
        }
    }
}

extension Vault {
    /// Whether the books here are this person's: a copy opened on someone else's phone must not show them.
    public var booksAreYours: Bool { books.person == nil || books.person == profiles.owner }

    /// Whose they are, when not yours: "Ella", or nil when that person isn't in People.
    public var booksAreFrom: String? {
        booksAreYours ? nil : books.person.flatMap(profiles.profile)?.name
    }

    /// Started, and yours: what the conversation may use.
    public var booksOpen: Bool { books.isOn && booksAreYours }

    public mutating func startBooks() {
        guard booksAreYours else { return }
        books.isOn = true
        books.person = profiles.owner
    }
}
