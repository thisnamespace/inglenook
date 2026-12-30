import Foundation

// Bringing books in, and taking them out again (30 Dec 2026). A file from Goodreads or StoryGraph, a list pasted, or
// the words on a shelf read from a photo on the device, each made into a table to look through before anything is
// added. The file, the words and the picture are never kept. Taking them out is the person's own tap: a table any of
// those apps or a spreadsheet can read, or plain words.

/// Books read from somewhere, to look through before they are added.
public struct BookImport: Sendable, Hashable {
    public enum From: Sendable, Hashable { case goodreads, storyGraph, table, list, photo }

    public struct Row: Sendable, Hashable, Identifiable {
        public var id: UUID { book.id }
        public var book: Book
        /// It goes in when it is ticked.
        public var isIn = true
        /// Here already: what is new in it is added to that one.
        public var isHere = false
    }

    public var from: From
    public var rows: [Row]
    /// How many were in it more than once, and joined.
    public var joined = 0

    /// A list or a photo doesn't say whether they were read, so the person does.
    public var asksState: Bool { from == .list || from == .photo }

    public var chosen: [Book] { rows.filter(\.isIn).map(\.book) }

    /// "12 books. 9 are new, and 3 are here already."
    public var line: String {
        let here = rows.filter(\.isHere).count, new = rows.count - here
        guard here > 0 else { return BookText.count(rows.count) + "." }
        return "\(BookText.count(rows.count)). \(new) \(new == 1 ? "is" : "are") new, and \(here) \(here == 1 ? "is" : "are") here already."
    }

    init(from: From, found: [Book], shelf: MyBooks) {
        self.from = from
        var books: [Book] = []
        var index = BookIndex([]), joined = 0
        for book in found where !book.title.isEmpty {
            if let place = index.place(of: book, in: books) {
                books[place].join(book)
                joined += 1
            } else if books.count < MyBooks.most {
                index.add(book, at: books.count)
                books.append(book)
            }
        }
        let here = BookIndex(shelf.books)
        rows = books.map { Row(book: $0, isHere: here.place(of: $0, in: shelf.books) != nil) }
        self.joined = joined
    }

    /// Whether they were read or are wanted, for all of a list at once.
    public mutating func set(_ state: BookState) {
        for index in rows.indices { rows[index].book.state = state }
    }

    /// A spine is often read as two lines, the title and then who wrote it: makes one the author of the one above.
    public mutating func isAuthorOfOneAbove(_ id: Row.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index > 0 else { return }
        rows[index - 1].book.author = Book.line(rows[index].book.title, 120)
        rows.remove(at: index)
    }

    public mutating func change(_ id: Row.ID, title: String, author: String) {
        guard let index = rows.firstIndex(where: { $0.id == id }), let title = Book.line(title, Book.maxTitle) else { return }
        rows[index].book.title = title
        rows[index].book.author = Book.line(author, 120)
    }
}

public enum BookFiles {
    public enum Problem: Error, Equatable, Sendable, LocalizedError {
        case tooLarge, noBooks, noTitles

        public var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large for a list of books."
            case .noBooks: "Inglenook couldn't find any books in that."
            case .noTitles: "Inglenook couldn't find a column of titles. In Goodreads, choose My Books, Import and export, Export library. In StoryGraph, choose Manage account, Export."
            }
        }
    }

    static let maxCharacters = 20_000_000
    static let maxListLines = 3_000

    // MARK: A file

    /// A table from Goodreads, StoryGraph, Inglenook or a spreadsheet with a Title column.
    public static func read(csv text: String, shelf: MyBooks) throws -> BookImport {
        guard text.count <= maxCharacters else { throw Problem.tooLarge }
        let clean = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        let firstLine = clean.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let rows = CSV.rows(clean, separator: separator(in: firstLine))
        guard let header = rows.first else { throw Problem.noBooks }
        let columns = Columns(header)
        guard columns.has("title") else { throw Problem.noTitles }
        let from: BookImport.From = columns.has("exclusive shelf") ? .goodreads : columns.has("read status") ? .storyGraph : .table
        let found = rows.dropFirst().prefix(MyBooks.most * 2).compactMap { row -> Book? in
            switch from {
            case .goodreads: goodreads(row, columns)
            case .storyGraph: storyGraph(row, columns)
            default: table(row, columns)
            }
        }
        guard !found.isEmpty else { throw Problem.noBooks }
        return BookImport(from: from, found: found, shelf: shelf)
    }

    private static func separator(in header: String) -> Character {
        let marks: [Character] = [",", ";", "\t"]
        func count(_ mark: Character) -> Int { header.filter { $0 == mark }.count }
        return marks.max { count($0) < count($1) } ?? ","
    }

    private struct Columns {
        private var places: [String: Int] = [:]

        init(_ header: [String]) {
            for (place, name) in header.enumerated() where places[ProfileText.folded(name)] == nil { places[ProfileText.folded(name)] = place }
        }

        func has(_ name: String) -> Bool { places[name] != nil }

        /// The first of these columns with something in it. A spreadsheet's guard against a formula is taken off.
        func cell(_ row: [String], _ names: String...) -> String? {
            for name in names {
                guard let place = places[name], row.indices.contains(place) else { continue }
                var cell = row[place].trimmingCharacters(in: .whitespacesAndNewlines)
                if cell.hasPrefix("'"), let next = cell.dropFirst().first, "=+-@".contains(next) { cell.removeFirst() }
                if !cell.isEmpty { return cell }
            }
            return nil
        }
    }

    // A line at a time: the compiler gives up on one long call with this many parts.

    private static func goodreads(_ row: [String], _ columns: Columns) -> Book? {
        guard let whole = columns.cell(row, "title") else { return nil }
        let split = splitSeries(whole)
        let shelf = ProfileText.folded(columns.cell(row, "exclusive shelf") ?? "")
        var book = Book(title: split.title, author: columns.cell(row, "author"), state: stated(shelf) ?? .wantToRead, series: split.series,
                        addedAt: added(columns.cell(row, "date added")))
        if book.state == .finished || book.state == .gaveUp { book.finishedOn = columns.cell(row, "date read").flatMap(day) }
        book.halfStars = stars(columns.cell(row, "my rating"))
        let words = [columns.cell(row, "my review"), columns.cell(row, "private notes")].compactMap { $0 }.map(plainWords).filter { !$0.isEmpty }
        book.opinion = Book.words(words.joined(separator: "\n\n"))
        book.format = columns.cell(row, "binding").flatMap(format)
        book.isbn = columns.cell(row, "isbn13").flatMap(BookISBN.clean) ?? columns.cell(row, "isbn").flatMap(BookISBN.clean)
        book.year = number(columns.cell(row, "original publication year", "year published"))
        book.pages = number(columns.cell(row, "number of pages"))
        return book
    }

    private static func storyGraph(_ row: [String], _ columns: Columns) -> Book? {
        guard let title = columns.cell(row, "title") else { return nil }
        let writers = columns.cell(row, "authors", "author")?.replacingOccurrences(of: ", ", with: " and ")
        let status = ProfileText.folded(columns.cell(row, "read status") ?? "")
        var book = Book(title: title, author: writers, state: stated(status) ?? .wantToRead, addedAt: added(columns.cell(row, "date added")))
        // "2026/01/02-2026/01/15, 2026/05/01-2026/05/09": each reading, begun and finished.
        var begun: [String] = [], ended: [String] = []
        for part in (columns.cell(row, "dates read") ?? "").split(separator: ",") {
            let days = part.split(separator: "-").compactMap { day(String($0)) }
            if days.count > 1, let first = days.first { begun.append(first) }
            if let last = days.last { ended.append(last) }
        }
        if book.state != .wantToRead { book.startedOn = begun.max() }
        if book.state == .finished || book.state == .gaveUp {
            let last = columns.cell(row, "last date read").flatMap(day) ?? ended.max()
            book.finishedOn = last
            book.earlier = Array(ended.filter { $0 != last }.sorted().suffix(Book.maxEarlier))
        }
        book.halfStars = stars(columns.cell(row, "star rating"))
        book.opinion = Book.words(columns.cell(row, "review").map(plainWords))
        book.format = columns.cell(row, "format").flatMap(format)
        book.isbn = columns.cell(row, "isbn/uid", "isbn").flatMap(BookISBN.clean)
        return book
    }

    /// Inglenook's own, which has every detail, and a spreadsheet's with a title and whatever else it has.
    private static func table(_ row: [String], _ columns: Columns) -> Book? {
        guard let title = columns.cell(row, "title") else { return nil }
        let finished = columns.cell(row, "finished", "date read", "date finished").flatMap(day)
        let started = columns.cell(row, "started", "date started").flatMap(day)
        let given = stated(ProfileText.folded(columns.cell(row, "status", "state", "shelf") ?? ""))
        let likely: BookState = finished != nil ? .finished : started != nil ? .reading : .wantToRead
        var book = Book(title: title, author: columns.cell(row, "author", "authors"), state: given ?? likely, startedOn: started, finishedOn: finished,
                        lentBy: columns.cell(row, "lent by"), recommendedBy: columns.cell(row, "recommended by"), series: columns.cell(row, "series"),
                        addedAt: added(columns.cell(row, "added")))
        book.earlier = (columns.cell(row, "finished before") ?? "").split(separator: " ").compactMap { day(String($0)) }
        book.halfStars = stars(columns.cell(row, "stars", "rating", "my rating"))
        book.opinion = Book.words(columns.cell(row, "what i thought", "review", "notes"))
        book.format = columns.cell(row, "format").flatMap(format)
        let quotes = (columns.cell(row, "quotes") ?? "").components(separatedBy: quoteMark).map { BookQuote(text: $0) }.filter { !$0.text.isEmpty }
        book.quotes = Array(quotes.prefix(Book.maxQuotes))
        book.isbn = columns.cell(row, "isbn", "isbn13").flatMap(BookISBN.clean)
        book.year = number(columns.cell(row, "year"))
        book.pages = number(columns.cell(row, "pages"))
        return book
    }

    private static func stars(_ text: String?) -> Int? { text.flatMap { Double($0) }.flatMap(BookStars.halves) }

    /// "The Quiet Harbour (Harbour, #2)" as its title and "Harbour, book 2".
    static func splitSeries(_ title: String) -> (title: String, series: String?) {
        guard let parts = BookAsk.groups(#"^(.+?) \(([^()]+?),? #(\d+(?:\.\d+)?)[^()]*\)$"#, title), parts.count == 3 else { return (title, nil) }
        return (parts[0], "\(parts[1]), book \(parts[2])")
    }

    private static func stated(_ words: String) -> BookState? {
        switch words.replacingOccurrences(of: "-", with: " ") {
        case "read", "finished": .finished
        case "currently reading", "reading": .reading
        case "to read", "want to read": .wantToRead
        case "did not finish", "dnf", "abandoned", "gave up", "stopped reading", "couldn't finish": .gaveUp
        default: nil
        }
    }

    private static func format(_ words: String) -> BookFormat? {
        let words = ProfileText.folded(words)
        if words.contains("audi") { return .audio }
        if words.contains("kindle") || words.contains("ebook") || words.contains("e-book") || words.contains("digital") { return .kindle }
        return words.contains("paper") || words.contains("hard") ? .paper : nil
    }

    private static func number(_ text: String?) -> Int? { text.flatMap { Double($0) }.flatMap { (1.0...20_000.0).contains($0) ? Int($0) : nil } }

    /// "2026/06/12", "2026-06-12" or "12/06/2026", as a stamp. Nil for anything that isn't a day.
    static func day(_ text: String) -> String? {
        let parts = text.trimmingCharacters(in: .whitespaces).split { $0 == "/" || $0 == "-" || $0 == "." }.compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let (year, month, day) = parts[0] > 31 ? (parts[0], parts[1], parts[2]) : (parts[2], parts[1], parts[0])
        guard (1900...2200).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let stamp = "\(year)-\(two(month))-\(two(day))"
        return MealDay.date(stamp, calendar: plainCalendar) == nil ? nil : stamp
    }

    private static let plainCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private static func added(_ text: String?) -> Date {
        text.flatMap(day).flatMap { MealDay.date($0, calendar: plainCalendar) } ?? Date()
    }

    /// Their words out of a web page's: a new line for each break, and the marks for bold and the rest gone.
    static func plainWords(_ text: String) -> String {
        var words = text.replacingOccurrences(of: #"(?i)<br\s*/?>|</p>|</div>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"</?[A-Za-z][^<>]{0,200}>"#, with: "", options: .regularExpression)
        for (code, letter) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            words = words.replacingOccurrences(of: code, with: letter)
        }
        return words.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: A list, and a shelf

    /// A list as people write them: a book on each line, with "by" or a dash before who wrote it. A line that is only
    /// "Reading" or "Want to read:" says what those under it are.
    public static func read(list text: String, shelf: MyBooks) throws -> BookImport {
        guard text.count <= maxCharacters else { throw Problem.tooLarge }
        if let header = text.split(whereSeparator: \.isNewline).first.map({ ProfileText.folded(String($0)) }), header.contains("title"),
           header.contains(",") || header.contains("\t") || header.contains(";"), let table = try? read(csv: text, shelf: shelf) { return table }
        var state = BookState.finished
        let found = text.split(whereSeparator: \.isNewline).prefix(maxListLines).compactMap { raw -> Book? in
            let line = ProfileText.oneLine(String(raw)).replacingOccurrences(of: #"^(?:[-*\x{2022}\x{00B7}\x{2013}]|\d{1,4}[.)])\s+"#, with: "", options: .regularExpression)
            if let heading = stated(ProfileText.folded(line.trimmingCharacters(in: CharacterSet(charactersIn: " :")))) {
                state = heading
                return nil
            }
            guard var book = listed(line) else { return nil }
            book.state = state
            return book
        }
        guard !found.isEmpty else { throw Problem.noBooks }
        return BookImport(from: .list, found: found, shelf: shelf)
    }

    private static func listed(_ line: String) -> Book? {
        let stars = BookStars.read(line)
        let words = (stars == nil ? line : BookStars.removed(from: line)).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:\t-\u{2013}\u{2014}"))
        guard words.contains(where: \.isLetter), words.count <= Book.maxTitle + 120 else { return nil }
        if let split = BookAsk.titleAndAuthor(words) { return Book(title: split.title, author: split.author, state: .finished, halfStars: stars) }
        for mark in ["\t", " \u{2013} ", " \u{2014} ", " - "] {
            guard let range = words.range(of: mark, options: .backwards) else { continue }
            let title = BookAsk.unquoted(String(words[..<range.lowerBound])), author = BookAsk.unquoted(String(words[range.upperBound...]))
            if !title.isEmpty, !author.isEmpty { return Book(title: title, author: author, state: .finished, halfStars: stars) }
        }
        return Book(title: BookAsk.unquoted(words), state: .finished, halfStars: stars)
    }

    /// Words on a spine that name nobody's book: who published it, and the shop's stickers.
    private static let notTitles: Set<String> = [
        "penguin", "penguin books", "vintage", "vintage classics", "picador", "faber", "faber and faber", "faber & faber", "virago", "bloomsbury", "puffin", "pan", "pan books",
        "harpercollins", "hodder", "headline", "orion", "sphere", "corgi", "arrow", "macmillan", "canongate", "granta", "abacus", "fiction", "a novel", "novel", "the bestseller",
        "bestseller", "no 1 bestseller", "sunday times bestseller", "half price", "3 for 2", "signed copy", "classics", "penguin classics"
    ]

    /// The words read from a photo of a shelf or a pile, a line at a time. A spine doesn't say which line is the title,
    /// so each is offered, and the person ticks, joins or puts them right.
    public static func read(shelfPhoto text: String, shelf: MyBooks) throws -> BookImport {
        let found = text.split(whereSeparator: \.isNewline).prefix(300).compactMap { raw -> Book? in
            let line = ProfileText.oneLine(String(raw)).trimmingCharacters(in: CharacterSet(charactersIn: " .,;:|*-\u{2022}"))
            guard line.filter(\.isLetter).count >= 3, line.count <= 120, !notTitles.contains(ProfileText.folded(line)), BookISBN.clean(line) == nil else { return nil }
            if let split = BookAsk.titleAndAuthor(line) { return Book(title: BookWords.tidied(split.title), author: split.author.map(BookWords.tidied), state: .finished) }
            return Book(title: BookWords.tidied(line), state: .finished)
        }
        guard !found.isEmpty else { throw Problem.noBooks }
        return BookImport(from: .photo, found: found, shelf: shelf)
    }

    // MARK: Taking them out

    private static let quoteMark = "\n\n"
    static let columns = ["Title", "Author", "Status", "Started", "Finished", "Finished before", "Stars", "What I thought", "Format", "Lent by", "Recommended by", "Quotes",
                          "ISBN", "Year", "Pages", "Series", "Added"]

    /// Every book and everything about it, for a spreadsheet, another app or Inglenook again.
    public static func csv(_ shelf: MyBooks) -> String {
        var lines = [columns.joined(separator: ",")]
        for book in shelf.books {
            let stars = book.halfStars.map { $0 % 2 == 0 ? "\($0 / 2)" : "\($0 / 2).5" } ?? ""
            let when = [book.state.label, book.startedOn ?? "", book.finishedOn ?? "", book.earlier.joined(separator: " "), stars]
            let theirs = [book.opinion ?? "", book.format?.label ?? "", book.lentBy ?? "", book.recommendedBy ?? "", book.quotes.map(\.text).joined(separator: quoteMark)]
            let details = [book.isbn ?? "", book.year.map(String.init) ?? "", book.pages.map(String.init) ?? "", book.series ?? "", MealDay.stamp(book.addedAt, calendar: plainCalendar)]
            let fields = [book.title, book.author ?? ""] + when + theirs + details
            lines.append(fields.map(GiftBook.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The same as plain words, in the order a person would look for them.
    public static func words(_ shelf: MyBooks, now: Date = Date(), calendar: Calendar = .current) -> String {
        let parts: [(String, [Book])] = [("Reading", shelf.reading), ("Finished", shelf.read), ("Want to read", shelf.wanted), ("Gave up", shelf.of(.gaveUp).filter { !$0.wasRead })]
        let sections = parts.filter { !$0.1.isEmpty }.map { name, books -> String in
            let entries = books.map { book -> String in
                let about = BookText.line(book, now: now, calendar: calendar, author: false)
                let quotes = book.quotes.map { "\u{201C}\($0.text)\u{201D}" }
                let lines = [book.named, about, book.opinion].compactMap { $0 } + quotes
                return lines.joined(separator: "\n")
            }
            return ([name] + entries).joined(separator: "\n\n")
        }
        return (["My books"] + sections).joined(separator: "\n\n\n")
    }
}
