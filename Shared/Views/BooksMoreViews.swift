import InglenookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// My books, the rest of it: bringing books in, who can see them, taking them out, and what goes under a turn in the
// conversation. A file, a list or a photo is read on this device and never kept: only the books ticked are.

/// A file from another app, a list or a photo of a shelf, made into a table to look through first.
struct BooksImportView: View {
    @Environment(AppModel.self) private var model
    @State private var pasted = ""
    @State private var choosingFile = false
    @State private var chosen: PhotosPickerItem?
    @State private var taking = false
    @State private var reading = false
    @State private var problem: String?
    @State private var found: BookImport?
    @State private var editing: RowEdit?
    @State private var notice: String?

    /// - Parameter found: a table already read, for a shot.
    init(found: BookImport? = nil) { _found = State(initialValue: found) }

    var body: some View {
        Form {
            if let found { table(found) } else { ways }
        }
        .onChange(of: chosen) { _, picked in
            guard let picked else { return }
            chosen = nil
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self) else { return problem = "Inglenook couldn't read that picture. Try another one." }
                await read(photo: data)
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { read(file: $0) }
        #if os(iOS)
        .fullScreenCover(isPresented: $taking) {
            PhotoTaker { data in
                taking = false
                if let data { Task { await read(photo: data) } }
            }
            .ignoresSafeArea()
        }
        #endif
        .sheet(item: $editing) { edit in
            BookRowForm(edit: edit) { title, author in found?.change(edit.id, title: title, author: author) }.talksInFront()
        }
        .pushedTitle("Bring books in")
        .lookPage()
    }

    // MARK: The ways in

    @ViewBuilder private var ways: some View {
        if let notice { Section { NoticeRow(notice, kind: .done) }.lookRows() }
        if let problem { Section { NoticeRow(problem, kind: .problem) }.lookRows() }
        Section {
            Button("Choose a file", systemImage: "doc.badge.plus") { choosingFile = true }
                .accessibilityIdentifier("books-choose-file")
        } header: {
            SectionHeader("From Goodreads or StoryGraph")
        } footer: {
            FooterText("On the Goodreads website: My Books, Import and export, Export library. In StoryGraph: Manage account, Export. Then choose the file here. Quarter stars become the nearest half.")
        }
        .lookRows()
        Section {
            TextField("A book on each line", text: $pasted, axis: .vertical)
                .lineLimit(3...10)
                .accessibilityIdentifier("books-paste")
            Button("Read the list") { read(list: pasted) }
                .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            SectionHeader("A list")
        } footer: {
            FooterText("Such as \u{201C}The Quiet Harbour by Nora Fell\u{201D}.")
        }
        .lookRows()
        Section {
            #if os(iOS)
            if PhotoTaker.canTake { Button("Take a photo", systemImage: "camera") { taking = true }.disabled(reading) }
            #endif
            PhotosPicker(selection: $chosen, matching: .images) {
                Label(reading ? "Reading" : "Choose a photo", systemImage: "photo.on.rectangle")
            }
            .disabled(reading)
        } header: {
            SectionHeader("A shelf or a pile")
        } footer: {
            FooterText("The words on the spines are read on this device. The photo isn't kept or sent.")
        }
        .lookRows()
    }

    // MARK: The table

    @ViewBuilder private func table(_ books: BookImport) -> some View {
        Section {
            Text(books.line)
            if books.joined > 0 { Text(books.joined == 1 ? "One was there twice, so it's joined." : "\(books.joined) were there more than once, so they're joined.").foregroundStyle(Brand.inkMuted) }
            if books.asksState {
                Picker("They are", selection: Binding(get: { books.rows.first?.book.state ?? .finished }, set: { found?.set($0) })) {
                    ForEach(BookState.allCases) { Text($0.label).tag($0) }
                }
            }
            let count = books.chosen.count
            Button(count == 1 ? "Add 1 book" : "Add \(count) books") { add(books) }
                .disabled(count == 0)
                .accessibilityIdentifier("books-add")
            Button("Start again", role: .destructive) { found = nil }
        } footer: {
            FooterText(books.from == .photo ? "A spine doesn't say which line is the title. Untick what isn't one, and touch and hold a line to join it to the one above."
                       : "Untick any you don't want. One that's here already gets only what it was missing.")
        }
        .lookRows()
        Section {
            ForEach(books.rows) { row in
                Toggle(isOn: Binding(get: { row.isIn }, set: { tick(row.id, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.book.title).foregroundStyle(Color.primary)
                        Text(row.isHere ? "Here already. " + BookText.line(row.book) : BookText.line(row.book)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
                .contextMenu {
                    Button("Put it right", systemImage: "pencil") { editing = RowEdit(id: row.id, title: row.book.title, author: row.book.author ?? "") }
                    if row.id != books.rows.first?.id {
                        Button("It's who wrote the one above", systemImage: "arrow.up") { found?.isAuthorOfOneAbove(row.id) }
                    }
                }
                .accessibilityAction(named: "Put it right") { editing = RowEdit(id: row.id, title: row.book.title, author: row.book.author ?? "") }
                .accessibilityAction(named: "It's who wrote the one above") { found?.isAuthorOfOneAbove(row.id) }
            }
        } header: {
            SectionHeader("What was found")
        }
        .lookRows()
    }

    private func tick(_ id: BookImport.Row.ID, _ isIn: Bool) {
        guard let index = found?.rows.firstIndex(where: { $0.id == id }) else { return }
        found?.rows[index].isIn = isIn
    }

    private func add(_ books: BookImport) {
        var result = (added: 0, joined: 0)
        model.changeBooks { result = $0.bringIn(books.chosen) }
        found = nil
        pasted = ""
        notice = result.joined == 0 ? "Added \(BookText.count(result.added))." : "Added \(BookText.count(result.added)), and put \(result.joined) with the ones here."
    }

    // MARK: Reading

    private func take(_ how: () throws -> BookImport) {
        problem = nil
        notice = nil
        do { found = try how() } catch { problem = error.localizedDescription }
    }

    private func read(list: String) { take { try BookFiles.read(list: list, shelf: model.vault.books) } }

    private func read(file: Result<URL, Error>) {
        take {
            let url = try file.get()
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard data.count <= CaptureHandover.maxFileBytes else { throw BookFiles.Problem.tooLarge }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
            return try BookFiles.read(list: text, shelf: model.vault.books)
        }
    }

    private func read(photo: Data) async {
        reading = true
        defer { reading = false }
        let mark = model.openMark
        do {
            let text = try await CaptureImageText.text(in: photo)
            guard model.stillOpen(mark) else { return }
            take { try BookFiles.read(shelfPhoto: text, shelf: model.vault.books) }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A row being put right.
private struct RowEdit: Identifiable {
    let id: BookImport.Row.ID
    var title: String
    var author: String
}

private struct BookRowForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    private let save: (String, String) -> Void

    init(edit: RowEdit, save: @escaping (String, String) -> Void) {
        _title = State(initialValue: edit.title)
        _author = State(initialValue: edit.author)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title, axis: .vertical)
                    TextField("Author", text: $author)
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Put it right")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(title, author)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 240)
        #endif
    }
}

/// Who can see them, a goal if they want one, and every way of taking them out.
struct BooksSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var goal = ""
    @State private var confirmingDelete = false

    private var year: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        let books = model.booksOpen ? model.vault.books : .empty
        Form {
            Section {
                Toggle("Only me", isOn: Binding(get: { books.keepsOnlyMe }, set: { on in model.changeBooks { $0.keepsOnlyMe = on } }))
                SourceSettingsLink(id: .myBooks) { Text("What an AI may see") }
                SourceSettingsLink(id: .bookDetails) { Text("Look up book details") }
            } header: {
                SectionHeader("Who can see them")
            } footer: {
                FooterText("With Only me on, no AI off this device sees any of them, whatever you allow. Nobody in the family sees them either way, until you send a list yourself. You can choose for one book on its own page.")
            }
            .lookRows()

            Section {
                TextField("None", text: $goal)
                    .accessibilityLabel("Books to read in \(String(year))")
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    .numberPadDone()
                    #endif
                    .onChange(of: goal) { _, typed in
                        let count = Int(typed.filter(\.isNumber)) ?? 0
                        model.changeBooks { $0.goal = count > 0 ? BookGoal(year: year, count: count) : nil }
                    }
            } header: {
                SectionHeader("A goal for \(String(year)), if you want one")
            } footer: {
                FooterText("Leave it empty and nothing is counted. Inglenook never reminds you about it.")
            }
            .lookRows()

            if !books.books.isEmpty {
                Section {
                    ShareLink("Export as a spreadsheet", item: BookFiles.csv(books))
                    ShareLink("Export as plain words", item: BookFiles.words(books))
                } header: {
                    SectionHeader("Take them out")
                } footer: {
                    FooterText("Everything you've kept, your opinions too, wherever you send it. The spreadsheet can come back in here.")
                }
                .lookRows()
            }

            Section {
                Button("Delete all my books", role: .destructive) { confirmingDelete = true }
                    .confirmationDialog("Delete every book and what you thought?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.update { $0.books = .empty } }
                    } message: {
                        Text("They can't be put back, except from an encrypted copy you saved.")
                    }
            }
            .lookRows()
        }
        .onAppear {
            if let kept = books.goal, kept.year == year { goal = String(kept.count) }
        }
        .pushedTitle("Who can see them")
        .lookPage()
    }
}

// MARK: Under a turn in the conversation

/// What goes under a turn about books: Undo, a book to add, or the way to it.
struct BooksTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: BooksTurn
    /// One added from here, since it was asked about first.
    @State private var added: BookLogged?
    @State private var isTakenBack = false
    @State private var form: BookForm.Subject?

    var body: some View {
        switch turn {
        case .logged(let logged, let asks): kept(logged, asks: asks)
        case .maybe(let book):
            if let added {
                kept(added, asks: false)
            } else {
                Button("Add it", systemImage: "plus") { added = model.logBook(book) }
                    .accessibilityHint("Puts \(book.title) in your books")
            }
        case .book(let id):
            if model.vault.books.book(id) != nil { NavigationLink("Open the book") { BookView(bookID: id) } }
        case .shelf: NavigationLink("Open My books") { BooksView() }
        case .plain: EmptyView()
        }
    }

    @ViewBuilder private func kept(_ logged: BookLogged, asks: Bool) -> some View {
        if isTakenBack {
            Text("Taken back").foregroundStyle(Brand.inkMuted)
        } else if let book = model.vault.books.book(logged.id) {
            // The sheet is this row's own: on the group it would be on every one of them.
            Button(asks ? "Say what you thought" : "Change it", systemImage: "square.and.pencil") { form = BookForm.Subject(book: book) }
                .sheet(item: $form) { BookForm(subject: $0).talksInFront() }
            Button("Undo", systemImage: "arrow.uturn.backward") {
                model.changeBooks { $0.undo(logged) }
                isTakenBack = true
            }
            .accessibilityHint("Puts your books back as they were")
        }
    }
}

// MARK: What Inglenook knows

/// What is kept, to see, change and delete (rule 6). Someone else's, from a copy, says only that it is here.
struct BooksKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        if model.vault.books != .empty {
            Section {
                if model.booksOpen {
                    NavigationLink { BooksView() } label: { ValueRow("My books", value: "\(model.vault.books.books.count)") }
                } else {
                    Text("Books that belong to \(model.vault.booksAreFrom ?? "someone else"), and are out of sight here")
                }
                Button("Delete all of it", role: .destructive) { confirmingDelete = true }
                    .confirmationDialog("Delete every book and what was thought of it?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.update { $0.books = .empty } }
                    } message: {
                        Text("They can't be put back, except from an encrypted copy you saved.")
                    }
            } header: {
                SectionHeader("Books")
            } footer: {
                FooterText("What you read, when, and what you thought of it, as you said it. Yours alone. An AI sees them only for a question about your books, and only if you allow it in Connections.")
            }
            .lookRows()
        }
    }
}

/// One of these screens as it is with something in it, for a shot (`SettingsScreen`).
struct BooksShot: View {
    enum Part { case book, newBook, imported }

    @Environment(AppModel.self) private var model
    let part: Part
    @State private var showing = true

    var body: some View {
        switch part {
        case .book:
            if let book = model.vault.books.books.first(where: { $0.opinion != nil }) { BookView(bookID: book.id) }
        case .newBook: BooksView().sheet(isPresented: $showing) { BookForm(subject: BookForm.Subject()).talksInFront() }
        case .imported:
            #if DEBUG
            BooksImportView(found: try? BookFiles.read(list: BooksSeed.list, shelf: model.vault.books))
            #else
            EmptyView()
            #endif
        }
    }
}
