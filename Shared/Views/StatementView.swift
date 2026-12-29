import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

// Read a bank statement, opened from Bills (roadmap stage 4, M8). The file is read on this device
// and held in this sheet's memory only: closing the sheet drops it. The month's totals are kept only if the
// person says so (`KeepTotalsSection`). Nothing is sent, and no brain sees a line or an amount (rules 1, 4 and 6).

/// A CSV or PDF statement the person chooses, added up by month and checked against Bills.
struct StatementView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    /// The family's bills and renewals, to check the statement against.
    let bills: [DueItem]

    @State private var sitting = StatementSitting()
    @State private var corrections: [String: MoneyCategory] = [:]
    @State private var keeping = KeepingTotals()
    @State private var moneySheet: MoneySheet?
    @State private var month: MoneyMonth?
    @State private var importing = false
    @State private var reading = false
    @State private var notice: String?
    @State private var error: String?
    @State private var naming: BillForm.Subject?

    /// The bills as they are now, so one just named here is known at once.
    private var listed: [DueItem] {
        let now = model.remindersOn ? DueRules.items(in: model.ticks.listed(model.reminders, now: Date()), extras: model.billNotes) : []
        return now.isEmpty ? bills : now
    }

    /// Every statement's lines, each payment counted once, transfers between the family's own
    /// accounts, by the names given to them, marked.
    private var payments: [Payment] {
        let accounts = (model.moneyMonths?.accounts ?? []) + keeping.names.values
        return PaymentDedupe.merge(sitting.statements.map { MoneyMonths.markingOwn($0, accounts: accounts) }.flatMap(Payment.from))
    }

    var body: some View {
        let payments = payments
        let months = MonthBreakdown.months(in: payments)
        let shown = month.flatMap { months.contains($0) ? $0 : nil } ?? months.last
        NavigationStack {
            List {
                choosing
                ForEach(Array(sitting.statements.enumerated()), id: \.offset) { index, statement in
                    statementSection(statement, number: index + 1)
                    KeepTotalsSection(statement: statement, index: index, corrections: corrections, keeping: $keeping, sheet: $moneySheet)
                }
                RegularPaymentsSection(found: RegularPayments.unnamed(in: payments, bills: listed) { model.moneyMonths?.isSettled($0) == true }) {
                    naming = BillForm.Subject(found: $0)
                }
                if let shown {
                    breakdown(MonthBreakdown.build(payments, month: shown, bills: listed, today: StatementDay(Date(), calendar: .current),
                                                   corrections: corrections, calendar: .current),
                              months: months, payments: payments)
                }
            }
            .lookPage()
            .navigationTitle("Bank statement")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $naming) { BillForm(subject: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.types, allowsMultipleSelection: true) { result in
                Task { await read(result) }
            }
            .moneySheet($moneySheet)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }

    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .pdf]

    // MARK: Sections

    private var choosing: some View {
        Section {
            if sitting.isEmpty {
                EmptyState(title: "No statement yet", systemImage: "doc.text.magnifyingglass",
                           message: "Choose a statement your bank or card gave you, as a CSV file or a PDF.")
            }
            Button(sitting.isEmpty ? "Choose a statement" : "Add another statement", systemImage: "doc.badge.plus") {
                importing = true
            }
            .disabled(reading)
            if reading { NoticeRow("Reading the statement.") }
            if let notice { NoticeRow(notice, kind: .done) }
            if let error { NoticeRow(error, kind: .problem) }
        } footer: {
            FooterText("Inglenook reads the statement on this device and holds it only while this is open. Closing it drops the statement, and only the monthly totals you choose to keep stay. Nothing is sent, and no AI sees it. Card numbers are cut to their last four digits.")
        }
        .lookRows()
    }

    private func statementSection(_ statement: Statement, number: Int) -> some View {
        let check = StatementCheck.addsUp(statement)
        return Section {
            Text(MoneyText.span(statement))
            Text(statement.layout).foregroundStyle(Brand.inkMuted)
            NoticeRow(check.text, kind: check == .addsUp ? .done : .warning)
        } header: {
            SectionHeader(statement.isCard ? "Card statement \(number)" : "Statement \(number)")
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
            Text("\(MoneyText.pounds(month.spent)) spent, \(MoneyText.pounds(month.moneyIn)) came in.")
            if let soFar = month.soFar { Text(soFar.text).foregroundStyle(Brand.inkMuted) }
            if let before = month.spentBefore {
                Text("\(MoneyText.pounds(before)) spent in \(month.month.previous.label).").foregroundStyle(Brand.inkMuted)
            }
        } header: {
            SectionHeader(month.month.label)
        } footer: {
            FooterText("Only the days the statements cover. Moves between your own accounts, such as paying off a card, aren't counted as spending.")
        }
        .lookRows()

        if !month.categories.isEmpty {
            Section {
                ForEach(month.categories) { total in
                    NavigationLink {
                        CategoryPayments(category: total.category, month: month.month, payments: payments, corrections: $corrections)
                    } label: {
                        Text(total.text(previous: month.month.previous))
                    }
                }
            } header: {
                SectionHeader("By category")
            } footer: {
                FooterText("Inglenook guesses each one from the shop's name. Open a category to change one; your change lasts until this closes.")
            }
            .lookRows()
        }

        let looks = worthALook(month) + Savings.smallAndOften(payments, in: month.month).map(\.text)
        if !looks.isEmpty {
            Section {
                ForEach(looks, id: \.self) { NoticeRow($0, kind: .warning) }
            } header: {
                SectionHeader("Worth a look")
            }
            .lookRows()
        }

        if !month.bills.matched.isEmpty {
            Section {
                ForEach(month.bills.matched) { match in
                    Text("\(title(match.expected)), \(MoneyText.day(match.found.day))")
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
        return payment.payee
    }

    /// Rises, payments taken twice, and where the statement and Bills disagree.
    private func worthALook(_ month: MonthBreakdown) -> [String] {
        return month.rises.map(\.text)
            + month.doubles.map(\.text)
            + month.bills.unsure.map { "\(title($0.expected)) and \($0.found.payee) on \(MoneyText.day($0.found.day)): \($0.text)" }
            + month.bills.neverAppeared.map { "\(title($0)) was due around \(MoneyText.day($0.day)) and isn't on the statement." }
    }

    // MARK: Reading

    private func read(_ result: Result<[URL], Error>) async {
        reading = true
        notice = nil
        error = nil
        defer { reading = false }
        do {
            var added = 0, again = 0
            for url in try result.get() {
                let opened = url.startAccessingSecurityScopedResource()
                defer { if opened { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                guard data.count <= CaptureHandover.maxFileBytes else { throw CaptureHandover.Problem.tooLarge }
                let statement = try await Self.statement(from: data, isPDF: UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true
                                                         || data.starts(with: Array("%PDF".utf8)))
                if sitting.add(statement) { added += 1 } else { again += 1 }
            }
            if again > 0 { notice = again == 1 ? "That statement was already read." : "\(again) statements were already read." }
            if added > 0 { month = nil }
        } catch let problem as CaptureHandover.Problem {
            error = problem.message
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The statement in a file, read here: the text of a PDF by PDFKit on this device, or a CSV's text.
    static func statement(from data: Data, isPDF: Bool) async throws -> Statement {
        if isPDF {
            #if canImport(PDFKit)
            return try StatementReader.read(pdfText: try await CapturePDFText.text(in: data))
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
    @Binding var corrections: [String: MoneyCategory]

    private func current(_ payment: Payment) -> MoneyCategory {
        corrections[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
    }

    var body: some View {
        let these = payments.filter { month.contains($0.day) && current($0) == category }
        List {
            Section {
                if these.isEmpty { Text("None now.") }
                ForEach(these) { payment in
                    Menu {
                        Picker("Category", selection: Binding(
                            get: { current(payment) },
                            set: { corrections[PaymentKey.payee(payment.payee)] = $0 })) {
                            ForEach(MoneyCategory.allCases) { Text($0.label).tag($0) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(payment.payee).foregroundStyle(Color.primary)
                            Text("\(MoneyText.payment(payment.pence)) · \(MoneyText.day(payment.day))")
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Changes its category until the statement closes")
                }
            } footer: {
                FooterText("A change applies to every payment to the same place, and lasts until the statement closes.")
            }
            .lookRows()
        }
        .lookPage()
        .pushedTitle(category.label)
    }
}
