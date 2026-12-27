import Foundation

/// Reads a statement the person shares: a CSV file from their bank, or the text of a PDF statement
/// (read from the PDF on the device by the app, since PDFKit isn't on Linux). Plain code, no brain,
/// no network. The columns are found from the header's own words, so no bank's layout is built in,
/// and every description has any card number cut to its last four digits before anything reads it.
public enum StatementReader {
    /// Big enough for a year of a busy account, small enough that a wrong file fails quickly.
    public static let maxCharacters = 2_000_000
    public static let maxLines = 5_000

    public enum Failure: Error, Equatable, LocalizedError {
        case tooLarge
        /// No line that names a date column and an amount column.
        case noHeader
        /// A header, but no line under it could be read.
        case noLines

        public var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large to be a statement Inglenook can read."
            case .noHeader: "Inglenook couldn't find the columns for the date and the amount. Try the CSV file from your bank's website or app."
            case .noLines: "Inglenook found the columns but couldn't read a line under them."
            }
        }
    }

    // MARK: CSV

    /// A CSV, or semicolon or tab separated, statement. `isCard` says whether it is a credit
    /// card's, where a spend is often written above zero; nil lets the reader judge from the file.
    public static func read(csv text: String, isCard: Bool? = nil) throws -> Statement {
        guard text.count <= maxCharacters else { throw Failure.tooLarge }
        let separator = separator(in: text)
        let rows = Array(CSV.rows(text, separator: separator).prefix(maxLines + 20))
        guard let headerAt = rows.prefix(20).firstIndex(where: { Columns(header: $0) != nil }),
              let columns = Columns(header: rows[headerAt]) else { throw Failure.noHeader }

        var read: [(day: StatementDay, text: String, pence: Int, balance: Int?, type: String?)] = []
        for row in rows.dropFirst(headerAt + 1) {
            guard let day = columns.date.flatMap({ cell(row, $0) }).flatMap({ Dates.day($0) }),
                  let pence = columns.pence(row) else { continue }
            let text = columns.description(row)
            read.append((day, text, pence, columns.balance.flatMap { cell(row, $0) }.flatMap { Money.pence($0)?.pence },
                         columns.type.flatMap { cell(row, $0) }))
        }
        guard !read.isEmpty else { throw Failure.noLines }

        // A newest-first file is turned round, so every statement reads oldest first.
        if let first = read.first?.day, let last = read.last?.day, first > last { read.reverse() }

        // A card's file often writes a spend above zero, and gives no balance: more lines above zero than below says so.
        let card = isCard ?? (columns.balance == nil && columns.style == .signed
            && read.filter { $0.pence > 0 }.count * 2 > read.count)
        let lines = read.enumerated().map { index, line in
            let pence = card && columns.style == .signed ? -line.pence : line.pence
            return StatementLine(id: index, day: line.day, description: line.text, pence: pence, balance: line.balance,
                                 kind: Kinds.kind(code: line.type, description: line.text, pence: pence, isCard: card))
        }
        let opening = lines.first.flatMap { first in first.balance.map { $0 - (card ? -1 : 1) * first.pence } }
        return Statement(layout: columns.summary, lines: lines, opening: opening, closing: lines.last?.balance, isCard: card)
    }

    static func cell(_ row: [String], _ index: Int) -> String? {
        guard row.indices.contains(index) else { return nil }
        let value = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func separator(in text: String) -> Character {
        let lines = text.split(whereSeparator: \.isNewline).prefix(20)
        let counts: [(Character, Int)] = [",", ";", "\t"].map { mark in (mark, lines.reduce(0) { $0 + $1.filter { $0 == mark }.count }) }
        return counts.max { $0.1 < $1.1 }?.0 ?? ","
    }

    // MARK: PDF text

    /// The text of a PDF statement, a line of the statement on each line. The header line gives
    /// the layout: with a Balance column, each line's direction follows from the balance; without
    /// one, it is read as a card's statement, where "CR" marks money in.
    public static func read(pdfText text: String) throws -> Statement {
        guard text.count <= maxCharacters else { throw Failure.tooLarge }
        let all = text.split(whereSeparator: \.isNewline).map(String.init).prefix(maxLines * 2)
        guard let headerAt = all.firstIndex(where: PDFHeader.matches) else { throw Failure.noHeader }
        let header = PDFHeader(all[headerAt])
        var year = Dates.firstYear(in: text) ?? 2000

        var lines: [StatementLine] = []
        var opening: Int?, closing: Int?
        var day: StatementDay?
        var pending: String?
        var lastBalance: Int?

        for raw in all[(headerAt + 1)...] {
            var words = raw.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty, !PDFHeader.matches(raw) else { continue }
            if let (found, used) = Dates.leadingDay(words, year: year, after: day) {
                day = found
                year = found.year
                words.removeFirst(used)
                pending = nil
            }
            let amounts = Money.trailing(&words)
            let lowered = words.joined(separator: " ").lowercased()

            if PDFHeader.isOpening(lowered) {
                opening = amounts.last.map { header.isCard ? $0.pence : $0.signedForBalance }
                lastBalance = opening
                continue
            }
            if PDFHeader.isClosing(lowered) {
                closing = amounts.last.map { header.isCard ? $0.pence : $0.signedForBalance }
                continue
            }
            guard let day, !amounts.isEmpty else {
                // A date with words and no amounts starts a description that goes on below.
                if !words.isEmpty, day != nil { pending = ((pending.map { $0 + " " }) ?? "") + words.joined(separator: " ") }
                continue
            }

            words = (pending.map { $0.split(separator: " ").map(String.init) } ?? []) + words
            pending = nil
            var code: String?
            if let first = words.first, Kinds.isCode(first) { code = first; words.removeFirst() }
            let description = words.joined(separator: " ")

            let amount = amounts.count >= 2 && header.hasBalance ? amounts[amounts.count - 2] : amounts[amounts.count - 1]
            let balance = header.hasBalance && amounts.count >= 2 ? amounts.last?.signedForBalance : nil
            let pence: Int
            if header.isCard {
                pence = amount.marksMoneyIn ? amount.magnitude : -amount.magnitude
            } else if let balance, let before = lastBalance, abs(balance - before) == amount.magnitude {
                pence = balance - before
            } else if amount.pence < 0 || amount.marker == .debit {
                pence = -amount.magnitude
            } else {
                pence = Kinds.isMoneyIn(code: code, description: description) || amount.marker == .credit ? amount.magnitude : -amount.magnitude
            }
            if let balance { lastBalance = balance } else { lastBalance = lastBalance.map { $0 + pence } }
            lines.append(StatementLine(id: lines.count, day: day, description: description, pence: pence, balance: balance,
                                       kind: Kinds.kind(code: code, description: description, pence: pence, isCard: header.isCard)))
        }
        guard !lines.isEmpty else { throw Failure.noLines }
        if opening == nil, header.hasBalance, let first = lines.first, let balance = first.balance { opening = balance - first.pence }
        return Statement(layout: header.summary, lines: lines, opening: opening, closing: closing ?? (header.isCard ? nil : lines.last?.balance),
                         isCard: header.isCard)
    }
}

// MARK: Columns

/// Where each part of a line is, found from the header's words.
struct Columns {
    enum Style { case signed, outAndIn, withDirection }

    var date: Int?
    var descriptions: [Int] = []
    var amount: Int?
    var paidOut: Int?
    var paidIn: Int?
    var direction: Int?
    var balance: Int?
    var type: Int?
    var names: [String] = []

    static let dateWords = ["date", "transaction date", "posted", "posted date", "posting date", "value date", "date posted", "completed date"]
    static let descriptionWords = ["description", "details", "transaction description", "merchant", "payee", "counter party",
                                   "counterparty", "narrative", "name", "transaction details", "memo"]
    static let referenceWords = ["reference", "ref", "notes"]
    static let amountWords = ["amount", "value", "transaction amount", "amount gbp"]
    static let outWords = ["paid out", "money out", "debit", "debits", "debit amount", "out", "withdrawals", "spent"]
    static let inWords = ["paid in", "money in", "credit", "credits", "credit amount", "in", "deposits", "received"]
    static let directionWords = ["debit/credit", "credit/debit", "direction", "dr/cr", "cr/dr", "debit or credit", "in/out"]
    static let balanceWords = ["balance", "running balance", "balance gbp"]
    static let typeWords = ["type", "transaction type", "payment type"]

    init?(header row: [String]) {
        let cells = row.map(Columns.normalised)
        func find(_ words: [String]) -> Int? { cells.firstIndex { words.contains($0) } }
        date = find(Self.dateWords)
        amount = find(Self.amountWords)
        paidOut = find(Self.outWords)
        paidIn = find(Self.inWords)
        direction = find(Self.directionWords)
        balance = find(Self.balanceWords)
        type = find(Self.typeWords)
        descriptions = [find(Self.descriptionWords), find(Self.referenceWords)].compactMap { $0 }
        guard date != nil, amount != nil || paidOut != nil || paidIn != nil else { return nil }
        names = row.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    var style: Style {
        if amount == nil { return .outAndIn }
        return direction == nil ? .signed : .withDirection
    }

    /// "Read from the columns Date, Description, Paid out, Paid in and Balance."
    var summary: String {
        let used = ([date, type] + descriptions + [amount, paidOut, paidIn, direction, balance]).compactMap { $0 }
            .filter { names.indices.contains($0) }.map { names[$0] }
        guard let last = used.last else { return "" }
        let list = used.count == 1 ? last : used.dropLast().joined(separator: ", ") + " and " + last
        return "Read from the columns \(list)."
    }

    func pence(_ row: [String]) -> Int? {
        switch style {
        case .signed:
            return amount.flatMap { StatementReader.cell(row, $0) }.flatMap(Money.pence)?.signed
        case .withDirection:
            guard let value = amount.flatMap({ StatementReader.cell(row, $0) }).flatMap(Money.pence) else { return nil }
            let way = direction.flatMap { StatementReader.cell(row, $0) }?.lowercased() ?? ""
            if way.hasPrefix("d") || way == "out" { return -value.magnitude }
            if way.hasPrefix("c") || way == "in" { return value.magnitude }
            return value.signed
        case .outAndIn:
            let out = paidOut.flatMap { StatementReader.cell(row, $0) }.flatMap(Money.pence)?.magnitude ?? 0
            let into = paidIn.flatMap { StatementReader.cell(row, $0) }.flatMap(Money.pence)?.magnitude ?? 0
            guard out != 0 || into != 0 else { return nil }
            return into - out
        }
    }

    func description(_ row: [String]) -> String {
        descriptions.compactMap { StatementReader.cell(row, $0) }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "Paid out (£)" → "paid out".
    static func normalised(_ cell: String) -> String {
        var text = cell.lowercased()
        for mark in ["(£)", "(gbp)", "£", "\u{FEFF}"] { text = text.replacingOccurrences(of: mark, with: "") }
        return text.split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "\"" }).joined(separator: " ")
    }
}

/// A PDF statement's header line.
struct PDFHeader {
    let hasBalance: Bool
    let isCard: Bool
    let summary: String

    init(_ line: String) {
        let lowered = Columns.normalised(line)
        hasBalance = lowered.contains("balance")
        isCard = !hasBalance
        summary = hasBalance
            ? "Read from a statement with a balance on each line."
            : "Read as a card statement: amounts are spent unless marked CR."
    }

    static func matches(_ line: String) -> Bool {
        let lowered = Columns.normalised(line)
        guard lowered.hasPrefix("date") || lowered.contains(" date ") || lowered.hasPrefix("transaction date") else { return false }
        return ["balance", "amount", "paid out", "money out", "paid in"].contains { lowered.contains($0) }
    }

    static func isOpening(_ lowered: String) -> Bool {
        ["balance brought forward", "opening balance", "previous balance", "start balance", "balance from previous"].contains { lowered.contains($0) }
    }

    static func isClosing(_ lowered: String) -> Bool {
        ["balance carried forward", "closing balance", "new balance", "end balance"].contains { lowered.contains($0) }
    }
}

// MARK: Kinds

enum Kinds {
    static let codes: [String: PaymentKind] = [
        "dd": .directDebit, "ddr": .directDebit, "direct debit": .directDebit,
        "so": .standingOrder, "sto": .standingOrder, "standing order": .standingOrder,
        "deb": .card, "pos": .card, "card": .card, "card payment": .card, "vis": .card, "))))": .card, "contactless": .card,
        "cpt": .cash, "atm": .cash, "cash": .cash, "cash withdrawal": .cash,
        "tfr": .transfer, "transfer": .transfer,
        "chg": .fee, "fee": .fee, "int": .fee, "interest": .fee, "charge": .fee,
        "fpo": .other, "faster payment": .other, "bp": .other, "bill payment": .other, "chq": .other, "cheque": .other,
        "fpi": .moneyIn, "bgc": .moneyIn, "bacs": .moneyIn, "cr": .moneyIn, "credit": .moneyIn, "dep": .moneyIn
    ]

    static func isCode(_ word: String) -> Bool {
        word.count <= 4 && word == word.uppercased() && codes[word.lowercased()] != nil || word == "))))"
    }

    static func isMoneyIn(code: String?, description: String) -> Bool {
        if let code, codes[code.lowercased()] == .moneyIn { return true }
        let lowered = description.lowercased()
        return ["refund", "salary", "wages", "interest paid", "payment received"].contains { lowered.contains($0) }
    }

    static func kind(code: String?, description: String, pence: Int, isCard: Bool) -> PaymentKind {
        let lowered = description.lowercased()
        if pence > 0, lowered.contains("refund") { return .refund }
        if let code, let kind = codes[code.lowercased().trimmingCharacters(in: .whitespaces)] {
            if kind == .card, pence > 0 { return .refund }
            if kind == .moneyIn, pence < 0 { return .other }
            return kind
        }
        if lowered.contains("direct debit") { return .directDebit }
        if lowered.contains("standing order") { return .standingOrder }
        if lowered.contains("cash withdrawal") || lowered.hasPrefix("atm") || lowered.contains(" atm ") { return .cash }
        if lowered.contains("interest") || lowered.contains(" fee") || lowered.hasPrefix("fee") { return .fee }
        if pence > 0 { return .moneyIn }
        return isCard ? .card : .other
    }
}

// MARK: Amounts

enum Money {
    enum Marker { case credit, debit }

    struct Amount: Equatable {
        /// As written: below zero when it has a minus or brackets.
        let pence: Int
        let marker: Marker?
        var magnitude: Int { abs(pence) }
        /// Above zero for money in.
        var signed: Int {
            switch marker {
            case .credit: magnitude
            case .debit: -magnitude
            case nil: pence
            }
        }
        /// A balance: "OD" or "DR" after it means overdrawn.
        var signedForBalance: Int { marker == .debit ? -magnitude : pence }
        var marksMoneyIn: Bool { marker == .credit || pence < 0 }
    }

    /// "1,234.56", "-12.00", "£9.99", "(12.00)", "12.00 CR", "12.00DR", "12". Nil when it isn't
    /// an amount. Read from the text, never through a floating point number.
    static func pence(_ text: String) -> Amount? {
        var value = text.trimmingCharacters(in: .whitespaces)
        var marker: Marker?
        for (suffix, mark) in [("CR", Marker.credit), ("DR", .debit), ("OD", .debit)] where value.uppercased().hasSuffix(suffix) {
            marker = mark
            value = String(value.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        var negative = false
        if value.hasPrefix("("), value.hasSuffix(")") { negative = true; value = String(value.dropFirst().dropLast()) }
        if value.hasPrefix("-") || value.hasPrefix("\u{2212}") { negative = true; value = String(value.dropFirst()) }
        if value.hasSuffix("-") { negative = true; value = String(value.dropLast()) }
        if value.hasPrefix("+") { value = String(value.dropFirst()) }
        value = value.replacingOccurrences(of: "£", with: "").replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("-") { negative = true; value = String(value.dropFirst()) }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !value.isEmpty, parts.count <= 2, let whole = parts.first, !whole.isEmpty, whole.count <= 9,
              whole.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        var pence = Int(whole)! * 100
        if parts.count == 2 {
            let fraction = parts[1]
            guard (1...2).contains(fraction.count), fraction.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            pence += Int(fraction)! * (fraction.count == 1 ? 10 : 1)
        }
        return Amount(pence: negative ? -pence : pence, marker: marker)
    }

    /// Takes the amounts off the end of a PDF line's words: those with pence, such as "12.00",
    /// "1,234.56" or "12.00 CR", so a shop number or a year in the words is never one.
    static func trailing(_ words: inout [String]) -> [Amount] {
        var found: [Amount] = []
        while let last = words.last {
            var word = last
            var used = 1
            if ["CR", "DR", "OD"].contains(last.uppercased()), words.count >= 2 {
                word = words[words.count - 2] + last
                used = 2
            }
            guard looksLikeMoney(word), let amount = pence(word) else { break }
            found.insert(amount, at: 0)
            words.removeLast(used)
            if found.count == 3 { break }
        }
        return found
    }

    static func looksLikeMoney(_ word: String) -> Bool {
        var core = word.uppercased()
        for suffix in ["CR", "DR", "OD"] where core.hasSuffix(suffix) { core = String(core.dropLast(2)) }
        core = core.trimmingCharacters(in: CharacterSet(charactersIn: "()-+£"))
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[1].count == 2 && !parts[0].isEmpty
    }
}

// MARK: Dates

enum Dates {
    static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                          "october", "november", "december"]

    /// "02/12/2026", "2/12/26", "2026-12-02", "02-12-2026", "02.12.2026", "2 Dec 2026", "02 December
    /// 26", with any time after it. Days come before months: these are UK statements.
    static func day(_ text: String) -> StatementDay? {
        let first = text.split(whereSeparator: { $0 == "T" || $0.isWhitespace }).first.map(String.init) ?? text
        if let numeric = numericDay(first) { return numeric }
        let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map(String.init)
        guard words.count >= 3 else { return nil }
        return named(words[0], words[1], words[2])
    }

    private static func numericDay(_ text: String) -> StatementDay? {
        for mark: Character in ["/", "-", "."] {
            let parts = text.split(separator: mark).map(String.init)
            guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { continue }
            let numbers = parts.compactMap { Int($0) }
            if parts[0].count == 4 { return StatementDay(year: numbers[0], month: numbers[1], day: numbers[2]) }
            return StatementDay(year: fullYear(numbers[2], digits: parts[2].count), month: numbers[1], day: numbers[0])
        }
        return nil
    }

    private static func named(_ day: String, _ month: String, _ year: String?) -> StatementDay? {
        guard let dayNumber = Int(day.filter { $0.isNumber }), day.first?.isNumber == true, day.count <= 4,
              let monthNumber = monthNumber(month) else { return nil }
        guard let year, year.count == 2 || year.count == 4, let yearNumber = Int(year) else { return nil }
        return StatementDay(year: fullYear(yearNumber, digits: year.count), month: monthNumber, day: dayNumber)
    }

    static func monthNumber(_ word: String) -> Int? {
        let lowered = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        guard lowered.count >= 3 else { return nil }
        if lowered == "sept" { return 9 }
        return months.firstIndex { $0.hasPrefix(lowered) }.map { $0 + 1 }
    }

    private static func fullYear(_ year: Int, digits: Int) -> Int { digits == 2 ? 2000 + year : year }

    /// The first four-figure year in the text from 1990 to 2999, for dates written without one.
    static func firstYear(in text: String) -> Int? {
        for word in text.split(whereSeparator: { !$0.isNumber }).prefix(2_000) where word.count == 4 {
            if let year = Int(word), (1990...2999).contains(year) { return year }
        }
        return nil
    }

    /// A day at the start of a PDF line, and how many words it took: "02 Dec 2026", "02 Dec 26",
    /// "02/12/2026", or "02 Dec" in `year`. A day without a year that falls well before the one
    /// above it is in the next year, as December runs into January.
    static func leadingDay(_ words: [String], year: Int, after previous: StatementDay?) -> (StatementDay, Int)? {
        guard let first = words.first else { return nil }
        if let day = numericDay(first) { return (day, 1) }
        guard words.count >= 2, monthNumber(words[1]) != nil else { return nil }
        if words.count >= 3, words[2].count == 4 || words[2].count == 2, Int(words[2]) != nil,
           // "02 Dec 26 TESCO 12.00": a two-figure year only when a description follows it.
           words[2].count == 4 || words.count > 3,
           let day = named(words[0], words[1], words[2]) {
            return (day, 3)
        }
        guard var day = named(words[0], words[1], String(year)) else { return nil }
        if let previous, day.month + 6 < previous.month, let next = StatementDay(year: year + 1, month: day.month, day: day.day) {
            day = next
        }
        return (day, 2)
    }
}

// MARK: CSV rows

enum CSV {
    /// Rows of cells, with quoted cells that may hold the separator, doubled quotes or a new line.
    static func rows(_ text: String, separator: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var quoted = false
        var iterator = text.makeIterator()
        var pendingQuote = false
        while let character = iterator.next() {
            if quoted {
                if pendingQuote {
                    pendingQuote = false
                    if character == "\"" { cell.append("\""); continue }
                    quoted = false
                } else if character == "\"" {
                    pendingQuote = true
                    continue
                } else {
                    cell.append(character)
                    continue
                }
            }
            if character == "\"" && cell.trimmingCharacters(in: .whitespaces).isEmpty {
                quoted = true
                cell = ""
            } else if character == separator {
                row.append(cell)
                cell = ""
            } else if character.isNewline {
                row.append(cell)
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
                row = []
                cell = ""
            } else {
                cell.append(character)
            }
        }
        if pendingQuote { quoted = false }
        row.append(cell)
        if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        return rows
    }
}
