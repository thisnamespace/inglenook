import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

// Read a bank statement, opened from Bills (roadmap stage 4, M8). The file is read on this device
// and held in this sheet's memory only: closing the sheet drops it. One still being read when Inglenook locks goes on,
// and waits on Home (`AppModel.readStatements`). The month's totals are kept only if the
// person says so (`KeepTotalsSection`). Nothing is sent, and no brain sees a line or an amount (rules 1, 4 and 6).

/// A CSV or PDF statement the person chooses, added up by month and checked against Bills.
struct StatementView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    /// The family's bills and renewals, to check the statement against.
    let bills: [DueItem]

    @State private var sitting: StatementSitting
    @State private var corrections: [String: MoneyCategory] = [:]
    @State private var keeping = KeepingTotals()
    @State private var month: MoneyMonth?
    @State private var importing = false
    @State private var reading = false
    @State private var notice: String?
    @State private var error: String?
    @State private var naming: BillForm.Subject?
    @State private var work = StatementWork.empty
    @State private var watch = AwayWatch()

    /// `reading` is what a test starts with, in place of choosing files.
    init(bills: [DueItem], reading: [Statement] = []) {
        self.bills = bills
        var sitting = StatementSitting()
        for statement in reading { sitting.add(statement) }
        _sitting = State(initialValue: sitting)
    }

    /// The bills as they are now, so one just named here is known at once.
    private var listed: [DueItem] {
        let now = model.remindersOn ? DueRules.items(in: model.ticks.stillToDo(model.reminders), extras: model.billNotes) : []
        return now.isEmpty ? bills : now
    }

    /// What the screen shows is worked out from. A change to any of it works it out again.
    private struct Asked: Hashable {
        var read: Int
        var names: [Int: String]
        var corrections: [String: MoneyCategory]
        var kept: MoneyMonths?
        var bills: [DueItem]
        var month: MoneyMonth?
    }

    /// Off the main thread, since years of statements are thousands of lines.
    private func workOut(_ asked: Asked) async {
        // Covered, and with the prices and the person's choices out of reach: what was worked out waits underneath.
        guard !model.moneyIsLocked else { return }
        // A name being typed settles first.
        if !work.payments.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        guard !Task.isCancelled else { return }
        let statements = sitting.statements
        let made = await Task.detached(priority: .userInitiated) {
            StatementWork(statements: statements, accounts: Array(asked.names.values), kept: asked.kept ?? .empty, corrections: asked.corrections,
                          bills: asked.bills, month: asked.month, today: StatementDay(Date(), calendar: .current))
        }.value
        if !Task.isCancelled { work = made }
    }

    var body: some View {
        let asked = Asked(read: sitting.statements.count, names: keeping.names, corrections: corrections, kept: model.moneyMonths, bills: listed, month: month)
        let accounts = StatementAccounts.grouped(sitting.statements)
        NavigationStack {
            List {
                choosing
                if sitting.statements.count <= 3 {
                    ForEach(Array(sitting.statements.enumerated()), id: \.offset) { index, statement in
                        statementSection(statement, number: index + 1)
                    }
                } else {
                    readSection
                }
                ForEach(accounts, id: \.self) { places in
                    KeepTotalsSection(statements: places.map { sitting.statements[$0] }, index: places[0], isOnly: accounts.count == 1,
                                      corrections: work.categories, keeping: $keeping)
                }
                RegularPaymentsSection(found: work.regular) { naming = BillForm.Subject(found: $0) }
                if !work.unsorted.isEmpty {
                    Section {
                        ForEach(work.unsorted.prefix(12)) { StatementPlaceRow(place: $0, sort: sort) }
                        NavigationLink { PlaceSortingView(places: work.unsorted, payments: work.payments, use: sort) } label: {
                            Label("Ask AI to suggest", systemImage: "sparkles")
                        }
                        .accessibilityIdentifier("places-suggest")
                        if work.unsorted.count > 12 { Text("\(work.unsorted.count - 12) more, once these are done.").foregroundStyle(Brand.inkMuted) }
                    } header: {
                        SectionHeader("What kind of place is this?")
                    } footer: {
                        FooterText("Choose once and it knows the place from then on.")
                    }
                    .lookRows()
                }
                if let shown = work.month { breakdown(shown, months: work.months, payments: work.payments) }
                Section { HowThisWorksLink(paragraphs: Self.facts) }.lookRows()
            }
            .task(id: asked) { await workOut(asked) }
            .lookPage()
            .coversMoney()
            .navigationTitle("Bank statement")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
            .sheet(item: $naming) { BillForm(subject: $0).talksInFront() }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
                Task { await read(result) }
            }
        }
        .waitsWith(watch)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }

    private static let facts = [
        "Closing this drops the statement, and only what you choose to keep stays. Leave while it is still reading and it waits on Home, for three days at most.",
        "Card numbers are cut to their last four digits, and the file and account numbers are never kept.",
        "Keep the monthly totals keeps one figure for each category in each month, the name you give the account, the days it covers and a scrambled mark that knows this statement again. With the money lock on, each payment is kept too, so you can look into any month later.",
        "Name an account as your statements write it, so money moved between your own isn't counted as spending.",
        "Moves between your own accounts include paying off a card.",
        "The list of payments goes when this closes. What you keep of them is in Months and budgets."
    ]

    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .pdf]

    // MARK: Sections

    private var choosing: some View {
        Section {
            if sitting.isEmpty {
                EmptyState(title: "No statement yet", systemImage: "doc.text.magnifyingglass",
                           message: "Choose what your bank or card gave you, as CSV files or PDFs. Choose as many at once as you like: the further back they go, the better Inglenook knows what is usual.")
            }
            Button(sitting.isEmpty ? "Choose statements" : "Add more statements", systemImage: "doc.badge.plus") {
                importing = true
            }
            .disabled(reading)
            if reading { NoticeRow(sitting.isEmpty ? "Reading." : "Reading. \(sitting.statements.count) so far.") }
            if let notice { NoticeRow(notice, kind: .done) }
            if let error { NoticeRow(error, kind: .problem) }
        } footer: {
            FooterText("Read on this device, and dropped when you close it: only what you choose to keep stays. Nothing is sent, and no AI sees it unless you ask one what kind of place a name is.")
        }
        .lookRows()
    }

    /// Many statements, a line each: the days it covers, and a warning where its balances don't add up.
    private var readSection: some View {
        Section {
            Text("\(sitting.statements.count) statements read.")
            ForEach(Array(sitting.statements.enumerated()), id: \.offset) { _, statement in
                let check = StatementCheck.addsUp(statement)
                if case .breaks = check {
                    NoticeRow(model.moneyWords(MoneyText.span(statement) + " " + check.text), kind: .warning)
                } else {
                    Text(model.moneyWords(MoneyText.span(statement))).foregroundStyle(Brand.inkMuted)
                }
            }
        } header: {
            SectionHeader("Statements")
        }
        .lookRows()
    }

    /// Its category from now on, in every month read and on later statements (`MoneyMonths.sort`).
    private func sort(_ place: String, as category: MoneyCategory) {
        sort([place: category])
    }

    private func sort(_ places: [String: MoneyCategory]) {
        corrections.merge(places) { $1 }
        do { try model.sortPlaces(places, bills: listed) } catch { self.error = error.localizedDescription }
    }

    private func statementSection(_ statement: Statement, number: Int) -> some View {
        let check = StatementCheck.addsUp(statement)
        return Section {
            Text(model.moneyWords(MoneyText.span(statement)))
            Text(model.moneyWords(statement.layout)).foregroundStyle(Brand.inkMuted)
            NoticeRow(model.moneyWords(check.text), kind: check == .addsUp ? .done : .warning)
        } header: {
            SectionHeader(model.moneyWords(statement.isCard ? "Card statement \(number)" : "Statement \(number)"))
        }
        .lookRows()
    }

    @ViewBuilder
    private func breakdown(_ month: MonthBreakdown, months: [MoneyMonth], payments: [Payment]) -> some View {
        Section {
            if months.count > 1 {
                Picker("Month", selection: Binding(get: { month.month }, set: { self.month = $0 })) {
                    ForEach(months) { Text($0.label).tag($0) }
                }
            }
            Text(model.moneyWords(month.headline))
            if let soFar = month.soFar { Text(model.moneyWords(soFar.text)).foregroundStyle(Brand.inkMuted) }
            if let before = month.spentBefore {
                Text(model.moneyWords("\(MoneyText.pounds(before)) spent in \(month.month.previous.label).")).foregroundStyle(Brand.inkMuted)
            }
        } header: {
            SectionHeader(month.month.label)
        } footer: {
            FooterText("Only the days the statements cover. Moves between your own accounts aren't counted.")
        }
        .lookRows()

        if !month.categories.isEmpty {
            Section {
                ForEach(month.categories) { total in
                    NavigationLink {
                        CategoryPayments(category: total.category, month: month.month, payments: payments, categories: work.categories, sort: sort)
                    } label: {
                        Marked(PlaceFace(total.category)) { Text(model.moneyWords(total.text(previous: month.month.previous))) }
                    }
                }
            } header: {
                SectionHeader("By category")
            } footer: {
                FooterText("Open a category to change one, and it's remembered.")
            }
            .lookRows()
        }

        if !work.places.isEmpty {
            Section {
                ForEach(work.places.prefix(5)) { place in
                    Marked(PlaceFace(place)) { ValueRow(model.moneyWords(place.name), value: model.moneyWords(place.text)) }
                }
                if work.places.count > 5 {
                    NavigationLink("Every place") { PlacesView(month: month.month, places: work.places, sort: sort) }
                }
            } header: {
                SectionHeader("Where it went")
            }
            .lookRows()
        }

        let looks = worthALook(month) + work.often.map(\.text)
        if !looks.isEmpty {
            Section {
                ForEach(looks, id: \.self) { NoticeRow(model.moneyWords($0), kind: .warning) }
            } header: {
                SectionHeader("Worth a look")
            }
            .lookRows()
        }

        if !month.bills.matched.isEmpty {
            Section {
                ForEach(month.bills.matched) { match in
                    Marked(face(match.expected)) { Text(model.moneyWords("\(title(match.expected)), \(MoneyText.day(match.found.day))")) }
                }
            } header: {
                SectionHeader("Bills found on the statement")
            }
            .lookRows()
        }
    }

    /// A bill by its own name, not the statement's words for it.
    private func title(_ payment: Payment) -> String {
        if case let .bill(id) = payment.origin, let item = listed.first(where: { $0.id == id }) { return item.title }
        return payment.place
    }

    private func face(_ payment: Payment) -> PlaceFace {
        if case let .bill(id) = payment.origin, let item = listed.first(where: { $0.id == id }) { return PlaceFace(item) }
        return PlaceFace(payee: payment.payee)
    }

    /// Rises, payments taken twice, and where the statement and Bills disagree.
    private func worthALook(_ month: MonthBreakdown) -> [String] {
        return month.rises.map(\.text)
            + month.doubles.map(\.text)
            + month.bills.unsure.map { "\(title($0.expected)) and \($0.found.place) on \(MoneyText.day($0.found.day)): \($0.text)" }
            + month.bills.neverAppeared.map { "\(title($0)) was due around \(MoneyText.day($0.day)) and isn't on the statement." }
    }

    // MARK: Reading

    private func read(_ result: Result<[URL], Error>) async {
        reading = true
        notice = nil
        error = nil
        defer { reading = false }
        var files: [StatementFile] = []
        var unread: [String] = []
        do {
            // All of them off the disk first: once the phone is locked, no more can be.
            for url in try result.get() {
                let opened = url.startAccessingSecurityScopedResource()
                defer { if opened { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    guard data.count <= CaptureHandover.maxFileBytes else { throw CaptureHandover.Problem.tooLarge }
                    let isPDF = UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true || data.starts(with: Array("%PDF".utf8))
                    files.append(StatementFile(name: url.lastPathComponent, data: data, isPDF: isPDF))
                } catch {
                    let why = (error as? CaptureHandover.Problem)?.message ?? error.localizedDescription
                    unread.append("\(url.lastPathComponent): \(why)")
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        var added = 0, again = 0
        if !files.isEmpty {
            // Locked or closed meanwhile: they are on Home.
            guard let read = await model.readStatements(files, for: watch) else { return }
            for statement in read.statements { if sitting.add(statement) { added += 1 } else { again += 1 } }
            unread += read.unread
        }
        if again > 0 { notice = again == 1 ? "That statement was already read." : "\(again) statements were already read." }
        if !unread.isEmpty { error = unread.joined(separator: "\n") }
        if added > 0 { month = nil }
    }

    /// The statement in a file, read here: the text of a PDF by PDFKit on this device, or a CSV's text.
    static func statement(from data: Data, isPDF: Bool) async throws -> Statement {
        if isPDF {
            #if canImport(PDFKit)
            return try StatementReader.read(pdfText: try await CapturePDFText.text(in: data, wholeUpTo: 60))
            #else
            throw StatementReader.Failure.noHeader
            #endif
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1) ?? ""
        return try StatementReader.read(csv: text)
    }
}

/// One category's payments in a month, each with its category to change for this sitting.
private struct CategoryPayments: View {
    let category: MoneyCategory
    let month: MoneyMonth
    let payments: [Payment]
    let categories: [String: MoneyCategory]
    let sort: (String, MoneyCategory) -> Void

    private func current(_ payment: Payment) -> MoneyCategory {
        categories[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
    }

    var body: some View {
        let these = payments.filter { month.contains($0.day) && current($0) == category }
        List {
            Section {
                if these.isEmpty { Text("None now.") }
                ForEach(these) { payment in
                    CategoryMenu(face: PlaceFace(payee: payment.payee, category: current(payment)), name: payment.place,
                                 detail: "\(MoneyText.payment(payment.pence, from: current(payment))) · \(MoneyText.day(payment.day))", category: current(payment)) {
                        sort(PaymentKey.payee(payment.payee), $0)
                    }
                }
            } footer: {
                FooterText("A change applies to every payment to the same place.")
            }
            .lookRows()
        }
        .lookPage()
        .coversMoney()
        .pushedTitle(category.label)
    }
}

/// Where a month's money went, the most first.
private struct PlacesView: View {
    let month: MoneyMonth
    let places: [PlaceTotal]
    let sort: (String, MoneyCategory) -> Void

    var body: some View {
        List {
            Section {
                ForEach(places) { StatementPlaceRow(place: $0, sort: sort) }
            } footer: {
                FooterText("Refunds are taken off.")
            }
            .lookRows()
        }
        .lookPage()
        .coversMoney()
        .pushedTitle(month.label)
    }
}

/// One place, what went there and its category, to change.
private struct StatementPlaceRow: View {
    let place: PlaceTotal
    let sort: (String, MoneyCategory) -> Void

    var body: some View {
        CategoryMenu(face: PlaceFace(place), name: place.name, detail: "\(place.text) · \(place.category.label)", category: place.category) { sort(place.key, $0) }
    }
}

private struct CategoryMenu: View {
    @Environment(AppModel.self) private var model
    let face: PlaceFace
    let name: String
    let detail: String
    let category: MoneyCategory
    let choose: (MoneyCategory) -> Void

    var body: some View {
        Menu {
            Picker("Category", selection: Binding(get: { category }, set: { choose($0) })) {
                ForEach(MoneyCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            Marked(face) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.moneyWords(name)).foregroundStyle(Color.primary)
                    Text(model.moneyWords(detail)).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Changes its category")
        // A menu is an element of its own, which the cover over the screen doesn't reach (`MoneyCovered`).
        .accessibilityHidden(model.moneyIsLocked)
    }
}
