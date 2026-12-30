import Foundation
import InglenookCore

/// My books (30 Dec 2026): one person's own, in the vault. What is said in the conversation is read here before any
/// brain is asked, and the turn stays on this device (`AskResult.staysHere`), as one about a child's firsts does.
extension AppModel {
    /// Started, and this person's: a copy opened on someone else's phone shows them nothing.
    var booksOpen: Bool { state == .unlocked && vault.booksOpen }

    var booksToday: String { MealDay.stamp(Date(), calendar: .current) }

    func startBooks() {
        guard state == .unlocked else { return }
        update { $0.startBooks() }
    }

    /// Changes the books and nothing else.
    func changeBooks(_ change: (inout MyBooks) -> Void) {
        guard booksOpen else { return }
        var books = vault.books
        change(&books)
        guard books != vault.books else { return }
        update { $0.books = books }
    }

    /// - Parameter daysAsGiven: from the form, where a day left out is left out. Said, no day means today.
    @discardableResult
    func logBook(_ book: Book, daysAsGiven: Bool = false) -> BookLogged? {
        var logged: BookLogged?
        let today = daysAsGiven ? nil : booksToday
        changeBooks { logged = $0.log(book, on: today) }
        return logged
    }

    /// Whether plain code answers this about books and keeps it here.
    func isAboutBooks(_ text: String) -> Bool {
        if BookAsk.opens(text) { return true }
        guard booksOpen else { return false }
        return BookAsk.read(text, shelf: vault.books, now: Date(), calendar: .current) != nil || (vault.booksMayGo(to: brain(for: .ask).kind) && BookBrief.isAbout(text))
    }

    // MARK: In the conversation

    /// "I've finished The Quiet Harbour, loved it", "What did I read last summer?" and what is said to "How was it?",
    /// with no brain. False for anything else, which goes on as usual.
    func answerBooks(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) -> Bool {
        func finish(_ words: String, _ turn: BooksTurn) -> Bool {
            answer(id, reply: words, web: nil, plainly: true)
            keepHere(id, books: turn)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
            return true
        }
        guard booksOpen else {
            guard BookAsk.opens(asked) else { return false }
            return vault.booksAreYours ? finish(BookAnswers.notStarted, .shelf) : finish(BookAnswers.notYours, .plain)
        }
        let now = Date(), calendar = Calendar.current, shelf = vault.books
        guard let ask = BookAsk.read(asked, shelf: shelf, asked: bookAskedAbout(before: id), now: now, calendar: calendar) else { return false }
        switch ask {
        case .log(let book, let sure):
            // A Shortcut can pass anyone's words, so those wait for a tap (rule 4).
            if handedOver { return finish(BookAnswers.handedOver(book), .maybe(book)) }
            guard sure else {
                _ = finish(staysNote + BookAnswers.isItABook(book), .maybe(book))
                // Inglenook's own data, and it can be taken back, so a yes in words is enough (rule 4).
                offer(SpokenOffer(.addBook), after: id, wasAsked: true) { _ in BookAnswers.leftOut } accept: { model, _, _ in
                    guard let logged = model.logBook(book) else { return .say(BookAnswers.couldNotKeep) }
                    return .sayThen(model.wordsForLogged(logged)) { model, turn in model.keepHere(turn, books: .logged(logged, asks: model.asksHowItWas(logged))) }
                }
                return true
            }
            guard let logged = logBook(book) else { return finish(BookAnswers.couldNotKeep, .shelf) }
            return finish(wordsForLogged(logged), .logged(logged, asks: asksHowItWas(logged)))
        case .thought(let book, let words, let halfStars):
            if handedOver { return finish(BookAnswers.handedOverWords, .book(book)) }
            var logged: BookLogged?
            changeBooks { logged = $0.keep(words: words, halfStars: halfStars, for: book) }
            guard let logged, let kept = vault.books.book(book) else { return finish(BookAnswers.couldNotKeep, .shelf) }
            return finish(BookAnswers.kept(kept, words: words, halfStars: halfStars), .logged(logged, asks: false))
        case .whatIThought(let id):
            guard let book = shelf.book(id) else { return false }
            return finish(BookAnswers.whatTheyThought(book, now: now, calendar: calendar), .book(id))
        case .notHere(let title): return finish(BookAnswers.notHere(title), .shelf)
        case .span(let span): return finish(BookAnswers.span(span, in: shelf), .shelf)
        case .by(let author): return finish(BookAnswers.by(author, in: shelf), .shelf)
        case .stars(let halves): return finish(BookAnswers.stars(atLeast: halves, in: shelf), .shelf)
        case .mentioning(let words): return finish(BookAnswers.mentioning(words, in: shelf), .shelf)
        case .next: return finish(BookAnswers.next(in: shelf), BookNext.picks(in: shelf).first.map { BooksTurn.book($0.book.id) } ?? .shelf)
        case .reading: return finish(BookAnswers.reading(in: shelf), .shelf)
        case .wanted: return finish(BookAnswers.wanted(in: shelf), .shelf)
        case .open: return finish(BookAnswers.here, .shelf)
        case .leaveIt: return finish(BookAnswers.leftOut, .plain)
        }
    }

    /// The book "How was it?" was just asked of, when that was the last thing said.
    private func bookAskedAbout(before id: Exchange.ID) -> Book.ID? {
        guard let index = exchanges.firstIndex(where: { $0.id == id }), index > 0, case .logged(let logged, asks: true)? = exchanges[index - 1].books else { return nil }
        return logged.id
    }

    /// Asked once, as a book is finished with nothing said about it, and never again.
    func asksHowItWas(_ logged: BookLogged) -> Bool {
        guard let book = vault.books.book(logged.id) else { return false }
        return book.state == .finished && logged.before?.state != .finished && book.opinion == nil && book.halfStars == nil
    }

    func wordsForLogged(_ logged: BookLogged) -> String {
        guard let book = vault.books.book(logged.id) else { return BookAnswers.couldNotKeep }
        return BookText.logged(book, wasHere: logged.before != nil, asks: asksHowItWas(logged))
    }

    // MARK: By a tap

    /// Puts a book on this person's own wish list. Says what happened.
    func wishFor(_ book: Book) -> String {
        guard booksOpen, let me = vault.profiles.owner else { return "Say who you are in Settings, People and invites, first." }
        var added = false
        update { added = $0.wishes.add(book.named, for: me) != nil }
        return added ? "It's on your wish list" : "It's on your wish list already"
    }

    /// An author they often like, offered for their own likes under the learning switch for My books.
    var bookHabit: (author: String, like: String)? {
        guard booksOpen, let me = vault.profiles.ownerProfile else { return nil }
        return BookHabits.offer(in: vault.books, likes: me.likes, learning: vault.policy.learning.mode(for: .books))
    }

    func keepBookHabit(_ like: String) {
        guard booksOpen, let me = vault.profiles.owner else { return }
        update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == me }) else { return }
            vault.profiles.people[index].likes.append(ProfileTag(text: like, source: .books))
        }
    }
}

/// What a turn about books has under it. In memory only.
enum BooksTurn: Equatable {
    /// Just kept, with Undo, and whether it asked how the book was.
    case logged(BookLogged, asks: Bool)
    /// Not kept yet: it may not be a book, or the words came from Siri or a Shortcut.
    case maybe(Book)
    case book(Book.ID)
    case shelf
    case plain
}

#if DEBUG
/// Invented books: "-InglenookSeedBooks" beside "-InglenookSeedBoard", in a UI test's throwaway vault only (rule 7).
/// They are Ella's. With "-InglenookSeedQuiet" she has started and has none. "-InglenookOpenSettings" opens `books`,
/// `book`, `newbook`, `bookshelf`, `bookimport`, `bookimported` or `booksettings`. Without this seed `books` is the
/// screen that starts it.
enum BooksSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedBooks")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        guard let ella = vault.profiles.people.first(where: { $0.name == "Ella" }) else { return vault }
        vault.profiles.owner = ella.id
        vault.startBooks()
        guard !BoardSeed.isQuiet else { return vault }
        func ago(_ days: Int) -> String { MealDay.stamp(calendar.date(byAdding: .day, value: -days, to: now) ?? now, calendar: calendar) }
        func when(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }
        vault.books.bringIn([
            Book(title: "Low Water", author: "Jo Reed", state: .reading, startedOn: ago(6), format: .kindle, addedAt: when(6)),
            Book(title: "The Quiet Harbour", author: "Nora Fell", state: .finished, startedOn: ago(30), finishedOn: ago(12), halfStars: 9,
                 opinion: "Slow to start, then I couldn't put it down. The lighthouse chapter made me cry on the train.", format: .paper, lentBy: "Gran",
                 quotes: [BookQuote(text: "The tide keeps no diary.")], year: 2019, pages: 312, series: "Harbour, book 1", addedAt: when(40)),
            Book(title: "A Winter of Small Birds", author: "Nora Fell", state: .finished, finishedOn: ago(70), halfStars: 8, addedAt: when(90)),
            Book(title: "Salt and Thread", author: "Nora Fell", state: .finished, finishedOn: ago(150), halfStars: 10, opinion: "My favourite of hers.", format: .audio, addedAt: when(170)),
            Book(title: "The Cartographer's Aunt", author: "Imran Vale", state: .gaveUp, finishedOn: ago(200), opinion: "Too many maps, not enough aunt.", addedAt: when(230)),
            Book(title: "The Salt Road", author: "Jo Reed", state: .wantToRead, lentBy: "Ottilie", addedAt: when(20)),
            Book(title: "Harbour Lights", author: "Nora Fell", state: .wantToRead, addedAt: when(15)),
            Book(title: "Nine Letters Home", state: .wantToRead, recommendedBy: "Robin", addedAt: when(4))
        ])
        return vault
    }

    /// Two lines off an invented shelf and one that is here already, for the table to look through.
    static let list = "The Quiet Harbour by Nora Fell\nThe Orchard Keeper's Map by Sana Holt\nTuesday's Lighthouse"
}
#endif
