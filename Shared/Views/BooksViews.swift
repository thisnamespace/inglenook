import InglenookCore
import SwiftUI

// My books (30 Dec 2026): one person's own list of what they read and what they thought. Reached from Home's More menu,
// Settings, People and What Inglenook knows, or by saying it. Nothing here counts days or sets a target, and nothing
// leaves but by a tap. Covers are drawn from the title: none is ever fetched.

/// Over home, with a way out.
struct BooksSheet: View {
    var body: some View {
        NavigationStack {
            BooksView().toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

/// What is being read, what is next and what was finished lately, each with one tap to move it on.
struct BooksView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var editing: BookForm.Subject?
    @State private var justFinished: Book.ID?

    var body: some View {
        List {
            if !model.vault.booksAreYours {
                Section { NoticeRow("The books on this device belong to \(model.vault.booksAreFrom ?? "someone else"), so they aren't shown here.") }.lookRows()
            } else if !model.booksOpen {
                start
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                let found = model.vault.books.search(query)
                Section {
                    if found.isEmpty { Text("Nothing with that in it").foregroundStyle(Brand.inkMuted) }
                    ForEach(found) { BookLink(book: $0) }
                }
                .lookRows()
            } else {
                shelf
            }
        }
        .modifier(SearchesBooks(query: $query, isOn: model.booksOpen && !model.vault.books.books.isEmpty))
        .sheet(item: $editing) { BookForm(subject: $0).talksInFront() }
        .pushedTitle("My books")
        .lookPage()
    }

    private var start: some View {
        Section {
            EmptyState(title: "Yours alone", systemImage: "books.vertical",
                       message: "Keep what you read and what you thought, in your own words. Nobody else in the family sees it, and neither does any AI unless you allow one.")
            Button("Start my books") { model.startBooks() }
                .accessibilityIdentifier("books-start")
        }
        .lookRows()
    }

    @ViewBuilder private var shelf: some View {
        let books = model.vault.books
        let reading = books.reading, wanted = books.wanted, read = books.read
        Section {
            if books.books.isEmpty {
                EmptyState(title: "No books yet", systemImage: "books.vertical", message: "Only the title is needed. You can bring in a list from Goodreads or StoryGraph too.")
            }
            Button("Add a book", systemImage: "plus") { editing = BookForm.Subject() }
                .accessibilityIdentifier("book-add")
        } footer: {
            TipText("Or say it: \u{201C}I've finished The Quiet Harbour, loved it.\u{201D}")
        }
        .lookRows()

        if let finished = justFinished.flatMap(books.book) {
            Section {
                Text("\(finished.title) is finished. How was it?")
                Button("Say what you thought", systemImage: "square.and.pencil") {
                    justFinished = nil
                    editing = BookForm.Subject(book: finished)
                }
                Button("Not now") { justFinished = nil }
            }
            .lookRows()
        }

        if !reading.isEmpty {
            Section {
                ForEach(reading) { book in
                    BookLink(book: book)
                    Button("Finished \(book.title)", systemImage: "checkmark") {
                        let today = model.booksToday
                        model.changeBooks { $0.change(book.id) { $0.finish(on: today) } }
                        if book.opinion == nil, book.halfStars == nil { justFinished = book.id }
                    }
                }
            } header: {
                SectionHeader("Reading now")
            }
            .lookRows()
        }

        if let next = BookNext.picks(in: books).first {
            Section {
                BookLink(book: next.book, note: next.why)
                Button("Start \(next.book.title)", systemImage: "book") {
                    let today = model.booksToday
                    model.changeBooks { $0.change(next.book.id) { $0.start(on: today) } }
                }
                if wanted.count > 1 { NavigationLink("All \(wanted.count) you want to read") { BookShelfView(shelf: .wanted) } }
            } header: {
                SectionHeader("Next, from your list")
            }
            .lookRows()
        }

        if !read.isEmpty || !books.of(.gaveUp).isEmpty {
            Section {
                ForEach(read.prefix(5)) { BookLink(book: $0) }
                NavigationLink("Everything you've read") { BookShelfView(shelf: .read) }
                if books.of(.gaveUp).contains(where: { !$0.wasRead }) { NavigationLink("Gave up on") { BookShelfView(shelf: .gaveUp) } }
            } header: {
                SectionHeader("Finished")
            } footer: {
                // Only once they have typed a number themselves.
                if let goal = books.goalLine(in: Calendar.current.component(.year, from: Date())) { FooterText(goal + ".") }
            }
            .lookRows()
        }

        if let habit = model.bookHabit {
            Section {
                Text("You often give \(habit.author) four stars or more. Add \u{201C}\(habit.like)\u{201D} to your likes?")
                Button("Add it") { model.keepBookHabit(habit.like) }
                Button("No thanks") { model.changeBooks { $0.passOver(habit.author) } }
            } footer: {
                FooterText("Your likes are in Settings, People, for you to change. An AI sees them only as far as Profiles allows.")
            }
            .lookRows()
        }

        Section {
            NavigationLink("Bring books in") { BooksImportView() }
            NavigationLink("Who can see them, and export") { BooksSettingsView() }
        }
        .lookRows()
    }
}

private struct SearchesBooks: ViewModifier {
    @Binding var query: String
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.searchable(text: $query, prompt: "Search titles, authors and what you thought") } else { content }
    }
}

/// A plain cover, drawn from the title.
struct BookCover: View {
    let title: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 32

    /// Dark enough for white letters in light and dark.
    private static let colours: [Color] = [
        Color(red: 0.16, green: 0.32, blue: 0.42), Color(red: 0.45, green: 0.18, blue: 0.20), Color(red: 0.18, green: 0.36, blue: 0.26),
        Color(red: 0.36, green: 0.24, blue: 0.44), Color(red: 0.44, green: 0.28, blue: 0.12), Color(red: 0.22, green: 0.26, blue: 0.46)
    ]

    var body: some View {
        let width = min(size, 52)
        RoundedRectangle(cornerRadius: 3)
            .fill(Self.colours[BookText.cover(title, of: Self.colours.count)])
            .frame(width: width, height: width * 1.45)
            .overlay {
                Text(BookText.initials(title))
                    .font(.system(size: width * 0.36, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// A book in a list, which opens it.
struct BookLink: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let book: Book
    /// Why it is offered, under the rest.
    var note: String?

    var body: some View {
        NavigationLink { BookView(bookID: book.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                if !typeSize.isAccessibilitySize { BookCover(title: book.title) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).foregroundStyle(Color.primary)
                    Text(BookText.line(book)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    if let note { Text(note).font(.footnote).foregroundStyle(Brand.tileInk) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// All of one kind, by year, by who wrote them or by stars.
struct BookShelfView: View {
    enum Shelf { case wanted, read, gaveUp }
    enum Order: String, CaseIterable, Identifiable {
        case when, author, stars
        var id: String { rawValue }
        var label: String {
            switch self {
            case .when: "When"
            case .author: "Author"
            case .stars: "Stars"
            }
        }
    }

    @Environment(AppModel.self) private var model
    let shelf: Shelf
    @State private var order = Order.when
    @State private var notice: String?

    private var books: [Book] {
        guard model.booksOpen else { return [] }
        return switch shelf {
        case .wanted: model.vault.books.wanted
        case .read: model.vault.books.read
        case .gaveUp: model.vault.books.of(.gaveUp).filter { !$0.wasRead }
        }
    }

    var body: some View {
        let shown = books
        List {
            if shown.isEmpty {
                Section { EmptyState(title: "Nothing here yet", systemImage: "books.vertical", message: "Books come here as you add them.") }.lookRows()
            } else {
                Section {
                    Picker("Sort by", selection: $order) {
                        ForEach(Order.allCases.filter { shelf != .wanted || $0 != .stars }) { Text($0.label).tag($0) }
                    }
                }
                .lookRows()
                ForEach(groups(shown), id: \.name) { group in
                    Section {
                        ForEach(group.books) { BookLink(book: $0) }
                    } header: {
                        SectionHeader(group.name)
                    }
                    .lookRows()
                }
                Section {
                    ShareLink("Show someone this list", item: BookText.share(shown, called: title))
                    if shelf == .wanted {
                        Button("Add them all to my wish list", systemImage: "gift") {
                            for book in shown { _ = model.wishFor(book) }
                            notice = "They're on your wish list"
                        }
                    }
                    if let notice { NoticeRow(notice, kind: .done) }
                } footer: {
                    FooterText("Only titles and authors, and only where you send it. What you thought and your stars stay here, and so does any book you've marked Only me.")
                }
                .lookRows()
            }
        }
        .pushedTitle(title)
        .lookPage()
    }

    private var title: String {
        switch shelf {
        case .wanted: "Want to read"
        case .read: "Books I've read"
        case .gaveUp: "Gave up on"
        }
    }

    private func groups(_ books: [Book]) -> [(name: String, books: [Book])] {
        switch order {
        case .when:
            guard shelf == .read else { return [(name: "In the order you added them", books: books)] }
            let years = Dictionary(grouping: books) { $0.finishes.last.map { String($0.prefix(4)) } ?? "" }
            return years.sorted { $0.key > $1.key }.map { (name: $0.key.isEmpty ? "No day kept" : $0.key, books: $0.value) }
        case .author:
            let authors = MyBooks(books: books).authors, nobody = books.filter { $0.author == nil }
            return authors + (nobody.isEmpty ? [] : [(name: "No author kept", books: nobody)])
        case .stars:
            let stars = Dictionary(grouping: books) { $0.halfStars ?? 0 }
            return stars.sorted { $0.key > $1.key }.map { (name: $0.key == 0 ? "No stars" : BookText.stars($0.key), books: $0.value) }
        }
    }
}

/// One book: what they thought first, and everything that can be done with it.
struct BookView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bookID: Book.ID
    @State private var editing: BookForm.Subject?
    @State private var notice: String?
    @State private var confirmingDelete = false

    var body: some View {
        if model.booksOpen, let book = model.vault.books.book(bookID) {
            page(book)
        } else {
            Text("This book has been taken out.").pushedTitle("My books")
        }
    }

    private func page(_ book: Book) -> some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    BookCover(title: book.title)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).font(.headline).foregroundStyle(Color.primary)
                        Text(BookText.line(book)).foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                if book.state != .reading { move("Start it", "book", to: .reading) }
                if book.state != .finished { move("Finished it", "checkmark", to: .finished) }
                if book.state == .reading { move("Gave up on it", "xmark", to: .gaveUp) }
            }
            .lookRows()

            Section {
                if let opinion = book.opinion { Text(opinion).textSelection(.enabled) }
                Button(book.opinion == nil ? "Say what you thought" : "Change or add to it", systemImage: "square.and.pencil") { editing = BookForm.Subject(book: book) }
                    .accessibilityIdentifier("book-edit")
            } header: {
                SectionHeader("What you thought")
            }
            .lookRows()

            if !book.quotes.isEmpty {
                Section {
                    ForEach(book.quotes) { Text("\u{201C}\($0.text)\u{201D}").textSelection(.enabled) }
                } header: {
                    SectionHeader("Quotes")
                }
                .lookRows()
            }

            let known = facts(book)
            if !known.isEmpty {
                Section {
                    ForEach(known, id: \.name) { ValueRow($0.name, value: $0.value) }
                } header: {
                    SectionHeader("Details")
                }
                .lookRows()
            }

            Section {
                ShareLink("Show someone the title", item: BookText.share(book, withWords: false))
                if book.opinion != nil || book.halfStars != nil { ShareLink("Show someone what I thought", item: BookText.share(book, withWords: true)) }
                if !book.wasRead { Button("Add to my wish list", systemImage: "gift") { notice = model.wishFor(book) } }
                if let notice { NoticeRow(notice, kind: .done) }
                Button("Delete", role: .destructive) { confirmingDelete = true }
                    .confirmationDialog("Delete \(book.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            model.changeBooks { $0.delete(bookID) }
                            dismiss()
                        }
                    } message: {
                        Text("What you thought of it goes too. It can't be put back.")
                    }
            } footer: {
                FooterText("Nobody sees any of this until you send it yourself.")
            }
            .lookRows()
        }
        .sheet(item: $editing) { BookForm(subject: $0).talksInFront() }
        .pushedTitle("Book")
        .lookPage()
    }

    private func move(_ title: String, _ systemImage: String, to state: BookState) -> some View {
        Button(title, systemImage: systemImage) {
            let today = model.booksToday
            model.changeBooks { $0.change(bookID) { $0.move(to: state, on: today) } }
        }
    }

    private func facts(_ book: Book) -> [(name: String, value: String)] {
        var known: [(name: String, value: String)] = []
        func add(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { known.append((name: name, value: value)) }
        }
        add("Started", book.startedOn.map { BookText.day($0) })
        add("Read before", book.earlier.map { BookText.day($0) }.joined(separator: ", "))
        add("Format", book.format?.label)
        add("Lent by", book.lentBy)
        add("Recommended by", book.recommendedBy)
        add("Series", book.series)
        add("First published", book.year.map { "\($0)" })
        add("Pages", book.pages.map { "\($0)" })
        add("ISBN", book.isbn)
        return known
    }
}

// MARK: The form

/// Adding a book, or changing one. Only the title is needed.
struct BookForm: View {
    struct Subject: Identifiable {
        let id = UUID()
        var book: Book?
        /// Said in the conversation, and not kept yet.
        var draft: Book?
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The one being changed, as it is in the vault. Nil for a new one.
    private let bookID: Book.ID?
    /// Told once it is kept, so the turn it came from can say so.
    private let onSaved: (() -> Void)?
    @State private var draft: Book
    @State private var started: Book
    @State private var found: [BookLookUp.Found] = []
    @State private var note: String?
    @State private var looking = false
    @State private var scanning = false
    @State private var confirmingDiscard = false
    @State private var watch = AwayWatch()

    init(subject: Subject, onSaved: (() -> Void)? = nil) {
        let today = MealDay.stamp(Date(), calendar: .current)
        let first = subject.book ?? subject.draft ?? Book(title: "", state: .finished, finishedOn: today)
        bookID = subject.book?.id
        self.onSaved = onSaved
        _draft = State(initialValue: first)
        _started = State(initialValue: first)
    }

    /// Put back after a lock, as it was left, with what a look-up found meanwhile.
    init(kept: KeptBook, found: [BookLookUp.Found] = []) {
        _found = State(initialValue: found)
        bookID = kept.bookID
        onSaved = nil
        _draft = State(initialValue: kept.book)
        // Whatever is on it was typed and not saved, so Cancel asks first.
        _started = State(initialValue: Book(id: kept.book.id, title: "", addedAt: kept.book.addedAt))
    }

    private var hasChanges: Bool { draft != started }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title, axis: .vertical)
                        .accessibilityIdentifier("book-title")
                    TextField("Author", text: words(\.author))
                        .accessibilityIdentifier("book-author")
                    Picker("Status", selection: Binding(get: { draft.state }, set: { setState($0) })) {
                        ForEach(BookState.allCases) { Text($0.label).tag($0) }
                    }
                    if draft.state == .finished || draft.state == .gaveUp { day(draft.state == .finished ? "Finished" : "Gave up", \.finishedOn) }
                    if draft.state != .wantToRead { day("Started", \.startedOn) }
                }
                .lookRows()

                Section {
                    TextField("In your own words", text: words(\.opinion), axis: .vertical)
                        .lineLimit(3...)
                        .accessibilityLabel("What you thought")
                        .accessibilityIdentifier("book-opinion")
                    Picker("Stars", selection: $draft.halfStars) {
                        Text("None").tag(Int?.none)
                        ForEach(Array((1...10).reversed()), id: \.self) { Text(BookText.stars($0)).tag(Int?.some($0)) }
                    }
                } header: {
                    SectionHeader("What you thought")
                } footer: {
                    TipText("Use the microphone on the keyboard to say it. It's kept word for word.")
                }
                .lookRows()

                Section {
                    Picker("Format", selection: $draft.format) {
                        Text("Not said").tag(BookFormat?.none)
                        ForEach(BookFormat.allCases) { Text($0.label).tag(BookFormat?.some($0)) }
                    }
                    TextField("Lent by", text: words(\.lentBy))
                    TextField("Recommended by", text: words(\.recommendedBy))
                    TextField("Series", text: words(\.series))
                } header: {
                    SectionHeader("If you like")
                }
                .lookRows()

                Section {
                    ForEach($draft.quotes) { $quote in
                        TextField("A quote", text: $quote.text, axis: .vertical)
                    }
                    .onDelete { draft.quotes.remove(atOffsets: $0) }
                    Button("Add a quote", systemImage: "text.quote") { draft.quotes.append(BookQuote(text: "")) }
                        .disabled(draft.quotes.count >= Book.maxQuotes)
                }
                .lookRows()

                details

                Section {
                    Toggle("Only me", isOn: Binding(get: { model.vault.books.isOnlyMe(draft) }, set: { draft.onlyMe = $0 }))
                } footer: {
                    FooterText("Only me keeps it out of any list you show someone, and from every AI off this device.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle(bookID == nil ? "Add a book" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: hasChanges, isAsking: $confirmingDiscard) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!hasTitle)
                }
            }
            .asksBeforeDiscarding(hasChanges, isAsking: $confirmingDiscard) { dismiss() }
            // A lock keeps the form as it is, to open again after Face ID.
            .keepsPlaceOnLock { place in
                if hasChanges { place.form = .book(KeptBook(bookID: bookID, book: draft)) }
            }
            #if os(iOS)
            .sheet(isPresented: $scanning) { BookScanner { scanned($0) } }
            #endif
        }
        .waitsWith(watch)
        .onDisappear { model.closeAwayBook(draft.id) }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }

    /// The barcode, and the one look-up there is.
    private var details: some View {
        Section {
            #if os(iOS)
            if BarcodeScanner.canScan { Button("Scan its barcode", systemImage: "barcode.viewfinder") { scanning = true } }
            #endif
            if model.bookDetailsOn {
                Button(looking ? "Looking up" : "Look up its details", systemImage: "magnifyingglass") { lookUp() }
                    .disabled(looking || (draft.isbn == nil && !hasTitle))
            } else {
                SourceSettingsLink(id: .bookDetails) { Text("Look up book details is off") }
            }
            if let note { NoticeRow(note) }
            ForEach(found) { book in
                Button {
                    draft.take(book)
                    found = []
                    note = "Added what was missing"
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title).foregroundStyle(Color.primary)
                        Text(book.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityHint("Fills in what is missing")
            }
        } footer: {
            FooterText("A look-up sends \(BookLookUp.name) the ISBN, or the title and author if there isn't one, and nothing else.")
        }
        .lookRows()
    }

    private var hasTitle: Bool { draft.title.contains { $0.isLetter || $0.isNumber } }

    /// A field over a detail that may not be there.
    private func words(_ detail: WritableKeyPath<Book, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: detail] ?? "" }, set: { draft[keyPath: detail] = $0.isEmpty ? nil : $0 })
    }

    @ViewBuilder private func day(_ label: String, _ detail: WritableKeyPath<Book, String?>) -> some View {
        if let stamp = draft[keyPath: detail] {
            DatePicker(label, selection: Binding(get: { MealDay.date(stamp, calendar: .current) ?? Date() },
                                                 set: { draft[keyPath: detail] = MealDay.stamp($0, calendar: .current) }), in: ...Date(), displayedComponents: .date)
            Button("Leave out the day it was \(label == "Started" ? "started" : "finished")") { draft[keyPath: detail] = nil }
        } else {
            Button("Add the day it was \(label == "Started" ? "started" : "finished")") { draft[keyPath: detail] = MealDay.stamp(Date(), calendar: .current) }
        }
    }

    /// Worked out from the book as it was, so looking through the choices leaves nothing behind.
    private func setState(_ state: BookState) {
        guard state != draft.state else { return }
        var moved = bookID.flatMap(model.vault.books.book) ?? Book(title: draft.title)
        let today = MealDay.stamp(Date(), calendar: .current)
        if state == .wantToRead, moved.state != .wantToRead { moved.want() } else if state != moved.state { moved.move(to: state, on: today) }
        draft.state = state
        draft.startedOn = moved.startedOn
        draft.finishedOn = moved.finishedOn
        draft.earlier = moved.earlier
    }

    private func scanned(_ digits: String) {
        scanning = false
        guard let isbn = BookISBN.clean(digits) else {
            note = "That isn't a book's barcode. It starts with 978 or 979."
            return
        }
        draft.isbn = isbn
        if let here = model.vault.books.books.first(where: { $0.isbn == isbn && $0.id != bookID }) {
            note = "\(here.title) is in your books already. Saving adds to it."
            if !hasTitle { draft.title = here.title }
        } else if model.bookDetailsOn {
            lookUp()
        } else {
            note = "Kept its number. Type the title, or switch on Look up book details."
        }
    }

    private func lookUp() {
        looking = true
        note = nil
        found = []
        Task {
            let answer = await model.lookUpBook(draft, changing: bookID, for: watch)
            found = answer.found
            note = answer.note
            looking = false
        }
    }

    private func save() {
        var book = Book(id: draft.id, title: draft.title, author: draft.author, state: draft.state, startedOn: draft.startedOn, finishedOn: draft.finishedOn,
                        earlier: draft.earlier, halfStars: draft.halfStars, opinion: draft.opinion)
        book.takeRest(of: draft)
        if let bookID {
            model.changeBooks { $0.change(bookID) { $0 = book } }
        } else {
            model.logBook(book, daysAsGiven: true)
        }
        onSaved?()
        dismiss()
    }
}

#if os(iOS)
/// The camera, for a book's barcode. Read on this device, and no picture is kept or sent.
private struct BookScanner: View {
    @Environment(\.dismiss) private var dismiss
    let found: (String) -> Void

    var body: some View {
        NavigationStack {
            BarcodeScanner(found: found)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) {
                    Text("Hold the barcode in view. It is read on this device.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
                .navigationTitle("Scan its barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
#endif
