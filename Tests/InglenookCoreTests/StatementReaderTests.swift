@testable import InglenookCore
import Testing

/// Reading statements. The four banks, every shop, person and figure here are invented, and the
/// one card number is a published test number.
@Suite("Money: reading a statement") struct StatementReaderTests {
    static func day(_ year: Int, _ month: Int, _ day: Int) -> StatementDay { StatementDay(year: year, month: month, day: day)! }

    /// Paid out and paid in columns, a type code, a running balance, oldest first.
    static let hearthstoneCSV = """
    Hearthstone Bank,Account ending 5678
    Date,Type,Description,Paid out,Paid in,Balance
    01/12/2026,BGC,ACME WIDGETS SALARY,,"2,500.00","3,500.00"
    02/12/2026,DD,HEARTHSTONE ENERGY,85.00,,"3,415.00"
    03/12/2026,DEB,"CORNER SHOP 4111 1111 1111 1111",12.40,,"3,402.60"
    05/12/2026,SO,RENT TO A LANDLORD,950.00,,"2,452.60"
    07/12/2026,FPO,PUFFIN CARD PAYMENT,200.00,,"2,252.60"
    09/12/2026,DEB,GREENGROCER REFUND,,4.50,"2,257.10"
    10/12/2026,CPT,CASH WITHDRAWAL,40.00,,"2,217.10"
    """

    /// One signed amount, a running balance, newest first, ISO dates, Windows line ends.
    static let kestrelCSV = "Transaction Date,Details,Amount,Running Balance\r\n"
        + "2026-12-20,Interest paid,1.25,5101.25\r\n"
        + "2026-12-15,Transfer to own account,-500.00,5100.00\r\n"
        + "2026-12-01,Transfer from own account,600.00,5600.00\r\n"

    /// Semicolons, a Debit or Credit column, named months, a counterparty and a reference, no balance.
    static let northgateCSV = """
    Date;Counter party;Reference;Debit/Credit;Amount (GBP)
    2 Dec 2026;Willow Lane Dentist;"Check-up; Sam";Debit;45.00
    4 Dec 2026;Streamly;Monthly;Debit;9.99
    6 Dec 2026;Alex Example;Dinner share;Credit;20.00
    """

    /// A credit card: spends written above zero, no balance.
    static let puffinCSV = """
    Date,Merchant,Amount
    03/12/2026,BOOKSHOP ON THE QUAY,18.99
    05/12/2026,PAYMENT RECEIVED - THANK YOU,-200.00
    12/12/2026,CAFE BY THE HARBOUR,6.40
    """

    /// A card statement's PDF text, with "CR" for money in and dates without a year.
    static let puffinPDF = """
    Puffin Card
    Statement 1 December 2026 to 31 December 2026
    Card number ending 1111
    Date      Description                         Amount
    Previous balance                               200.00
    03 Dec    BOOKSHOP ON THE QUAY                  18.99
    05 Dec    PAYMENT RECEIVED - THANK YOU         200.00 CR
    12 Dec    CAFE BY THE HARBOUR                    6.40
    14 Dec    CAFE BY THE HARBOUR REFUND             6.40CR
    New balance                                     18.99
    """

    /// A bank statement's PDF text: a description over two lines, a page break with the header again.
    static let hearthstonePDF = """
    Hearthstone Bank
    Your statement for 1 December 2026 to 31 December 2026
    Date          Payment type and details       Paid out    Paid in     Balance
    01 Dec 2026   BALANCE BROUGHT FORWARD                                1,000.00
    01 Dec 2026   BGC ACME WIDGETS SALARY                   2,500.00     3,500.00
    02 Dec 2026   DD HEARTHSTONE ENERGY           85.00                  3,415.00
    03 Dec 2026   DEB CORNER SHOP
                  4111 1111 1111 1111             12.40                  3,402.60
    Page 1 of 2
    Date          Payment type and details       Paid out    Paid in     Balance
    05 Dec 2026   SO RENT TO A LANDLORD          950.00                  2,452.60
                  DEB GREENGROCER                 2.50                  2,450.10
    31 Dec 2026   BALANCE CARRIED FORWARD                                2,450.10
    """

    // MARK: CSV

    @Test func hearthstoneBankCSV() throws {
        let statement = try StatementReader.read(csv: Self.hearthstoneCSV)
        #expect(statement.lines.count == 7)
        #expect(statement.lines.map(\.pence) == [250_000, -8_500, -1_240, -95_000, -20_000, 450, -4_000])
        #expect(statement.lines.map(\.kind) == [.moneyIn, .directDebit, .card, .standingOrder, .other, .refund, .cash])
        #expect(statement.first == Self.day(2026, 12, 1) && statement.last == Self.day(2026, 12, 10))
        #expect(statement.opening == 100_000 && statement.closing == 221_710)
        #expect(!statement.isCard)
        #expect(statement.layout == "Read from the columns Date, Type, Description, Paid out, Paid in and Balance.")
        #expect(StatementCheck.addsUp(statement) == .addsUp)
    }

    @Test func everyDescriptionHasItsCardNumberCut() throws {
        let statement = try StatementReader.read(csv: Self.hearthstoneCSV)
        #expect(statement.lines[2].description == "CORNER SHOP card ending 1111")
        #expect(!statement.lines.contains { CardNumber.contains($0.description) })
        let pdf = try StatementReader.read(pdfText: Self.hearthstonePDF)
        #expect(!pdf.lines.contains { $0.description.contains("4111 1111") })
    }

    @Test func kestrelBuildingSocietyNewestFirstIsTurnedRound() throws {
        let statement = try StatementReader.read(csv: Self.kestrelCSV)
        #expect(statement.lines.map(\.pence) == [60_000, -50_000, 125])
        #expect(statement.lines.map(\.id) == [0, 1, 2])
        #expect(statement.lines.map(\.description) == ["Transfer from own account", "Transfer to own account", "Interest paid"])
        #expect(statement.opening == 500_000 && statement.closing == 510_125)
        #expect(StatementCheck.addsUp(statement) == .addsUp)
        #expect(statement.lines[2].kind == .fee)
    }

    @Test func northgateWithADirectionColumnAndSemicolons() throws {
        let statement = try StatementReader.read(csv: Self.northgateCSV)
        #expect(statement.lines.map(\.pence) == [-4_500, -999, 2_000])
        #expect(statement.lines[0].description == "Willow Lane Dentist Check-up; Sam")
        #expect(statement.lines[1].day == Self.day(2026, 12, 4))
        #expect(statement.lines[2].kind == .moneyIn)
        #expect(StatementCheck.addsUp(statement) == .nothingToCheck)
    }

    @Test func puffinCardCSVSpendsAreMoneyOut() throws {
        let statement = try StatementReader.read(csv: Self.puffinCSV)
        #expect(statement.isCard)
        #expect(statement.lines.map(\.pence) == [-1_899, 20_000, -640])
        #expect(statement.lines.map(\.kind) == [.card, .moneyIn, .card])
        #expect(statement.moneyOut == 2_539)
        // Told it is a bank account, the signs are left as written.
        #expect(try StatementReader.read(csv: Self.puffinCSV, isCard: false).lines[0].pence == 1_899)
    }

    // MARK: PDF text

    @Test func puffinCardPDF() throws {
        let statement = try StatementReader.read(pdfText: Self.puffinPDF)
        #expect(statement.isCard)
        #expect(statement.lines.map(\.pence) == [-1_899, 20_000, -640, 640])
        #expect(statement.lines.map(\.kind) == [.card, .moneyIn, .card, .refund])
        #expect(statement.lines.map(\.day) == [Self.day(2026, 12, 3), Self.day(2026, 12, 5), Self.day(2026, 12, 12), Self.day(2026, 12, 14)])
        #expect(statement.opening == 20_000 && statement.closing == 1_899)
        #expect(StatementCheck.addsUp(statement) == .addsUp)
    }

    @Test func hearthstoneBankPDF() throws {
        let statement = try StatementReader.read(pdfText: Self.hearthstonePDF)
        #expect(statement.lines.map(\.pence) == [250_000, -8_500, -1_240, -95_000, -250])
        #expect(statement.lines.map(\.kind) == [.moneyIn, .directDebit, .card, .standingOrder, .card])
        #expect(statement.lines[2].description == "CORNER SHOP card ending 1111")
        #expect(statement.lines[4].day == Self.day(2026, 12, 5), "A line with no date is on the day above it")
        #expect(statement.opening == 100_000 && statement.closing == 245_010)
        #expect(StatementCheck.addsUp(statement) == .addsUp)
    }

    @Test func aYearlessDateRunsIntoTheNextYear() throws {
        let text = """
        Statement 15 December 2026 to 14 January 2027
        Date   Description   Amount
        28 Dec  BOOKSHOP ON THE QUAY  5.00
        03 Jan  CAFE BY THE HARBOUR  3.20
        """
        let statement = try StatementReader.read(pdfText: text)
        #expect(statement.lines.map(\.day) == [Self.day(2026, 12, 28), Self.day(2027, 1, 3)])
    }

    // MARK: Checks and failures

    @Test func aMisreadBalanceIsFound() throws {
        let wrong = Self.hearthstoneCSV.replacingOccurrences(of: "\"3,402.60\"", with: "\"3,412.60\"")
        let statement = try StatementReader.read(csv: wrong)
        #expect(StatementCheck.addsUp(statement) == .breaks(lineID: 2, expected: 340_260, found: 341_260))
        let card = Statement(layout: "", lines: try StatementReader.read(pdfText: Self.puffinPDF).lines, opening: 20_000, closing: 2_000, isCard: true)
        #expect(StatementCheck.addsUp(card) == .breaks(lineID: 3, expected: 1_899, found: 2_000))
    }

    @Test func notAStatement() {
        #expect(throws: StatementReader.Failure.noHeader) { try StatementReader.read(csv: "Name,Age\nAlex,40\n") }
        #expect(throws: StatementReader.Failure.noLines) { try StatementReader.read(csv: "Date,Description,Amount\nsoon,thing,lots\n") }
        #expect(throws: StatementReader.Failure.noHeader) { try StatementReader.read(pdfText: "Dear Alex,\nThank you for your letter.") }
        #expect(throws: StatementReader.Failure.tooLarge) {
            try StatementReader.read(csv: String(repeating: "x", count: StatementReader.maxCharacters + 1))
        }
    }

    @Test func amountsAreReadFromTheTextNotAsFractions() {
        #expect(Money.pence("1,234.56")?.pence == 123_456)
        #expect(Money.pence("£9.99")?.pence == 999)
        #expect(Money.pence("(12.00)")?.pence == -1_200)
        #expect(Money.pence("12.00 CR")?.signed == 1_200)
        #expect(Money.pence("12.00DR")?.signed == -1_200)
        #expect(Money.pence("0.1")?.pence == 10)
        #expect(Money.pence("12.345") == nil)
        #expect(Money.pence("twelve") == nil)
        #expect(Money.pence("") == nil)
    }

    @Test func datesInEachWay() {
        let second = Self.day(2026, 12, 2)
        for text in ["02/12/2026", "2/12/26", "2026-12-02", "2026-12-02T09:30:00", "02-12-2026", "02.12.2026", "2 Dec 2026", "02 December 26", "02 DEC 2026", "2-Dec-2026"] {
            #expect(Dates.day(text) == second, "\(text)")
        }
        #expect(Dates.day("31/02/2026") == nil)
        #expect(Dates.day("soon") == nil)
    }

    // MARK: Transfers

    @Test func payingOffACardIsATransferNotSpending() throws {
        let statement = try StatementReader.read(csv: Self.hearthstoneCSV)
        #expect(statement.moneyOut == 128_740)
        let marked = TransferRule.standard(and: ["Puffin Card"]).apply(to: statement)
        #expect(marked.lines[4].kind == .transfer)
        #expect(marked.moneyOut == 108_740)
        let card = TransferRule.standard.apply(to: try StatementReader.read(pdfText: Self.puffinPDF))
        #expect(card.lines[1].kind == .transfer)
        #expect(card.moneyIn == 640)
        let kestrel = TransferRule.standard.apply(to: try StatementReader.read(csv: Self.kestrelCSV))
        #expect(kestrel.lines.map(\.kind) == [.transfer, .transfer, .fee])
    }
}
