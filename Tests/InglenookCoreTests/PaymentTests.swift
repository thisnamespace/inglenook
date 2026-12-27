@testable import InglenookCore
import Testing

/// One shape for every payment, and reading a statement once per sitting. Everything is invented.
@Suite("Money: payments") struct PaymentTests {
    @Test func statementLinesBecomePayments() throws {
        let statement = try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV)
        let payments = Payment.from(statement)
        #expect(payments.count == 7)
        #expect(payments.allSatisfy { $0.origin.isStatement })
        #expect(payments[1].pence == -8_500 && payments[1].kind == .directDebit)
        #expect(payments[2].payee == "CORNER SHOP card ending 1111")
        #expect(Set(payments.map(\.id)).count == 7)
    }

    @Test func payeesAreComparedByTheirPlainWords() {
        #expect(PaymentKey.payee("DD HEARTHSTONE ENERGY LTD REF 12345") == "hearthstone energy")
        #expect(PaymentKey.payee("Hearthstone Energy") == "hearthstone energy")
        #expect(PaymentKey.payee("CARD PAYMENT TO CORNER SHOP card ending 1111") == "corner shop")
        #expect(PaymentKey.payee("STREAMLY.COM/BILL") == "streamly bill")
        #expect(PaymentKey.payee("12345") == "")
    }

    @Test func theSameStatementHasTheSameFingerprintWhicheverWayItCame() throws {
        let csv = try StatementReader.read(csv: StatementReaderTests.puffinCSV)
        let again = try StatementReader.read(csv: StatementReaderTests.puffinCSV)
        #expect(StatementFingerprint(csv) == StatementFingerprint(again))
        let other = try StatementReader.read(csv: StatementReaderTests.northgateCSV)
        #expect(StatementFingerprint(csv) != StatementFingerprint(other))
        #expect(StatementFingerprint(csv).value.count == 64)
    }

    @Test func theFingerprintCarriesNoWordsOrAmounts() throws {
        let statement = try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV)
        let value = StatementFingerprint(statement).value
        #expect(value.allSatisfy { $0.isHexDigit })
        for word in ["HEARTHSTONE", "8500", "1111"] { #expect(!value.contains(word)) }
    }

    @Test func aStatementSharedTwiceInOneSittingIsReadOnce() throws {
        var sitting = StatementSitting()
        #expect(sitting.isEmpty)
        let hearthstone = try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV)
        let again = try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV)
        let kestrel = try StatementReader.read(csv: StatementReaderTests.kestrelCSV)
        let first = sitting.add(hearthstone), second = sitting.add(again), third = sitting.add(kestrel)
        #expect(first && !second && third)
        #expect(sitting.statements.count == 2)
        #expect(sitting.payments.count == 10)
        // A new sitting knows nothing of the last.
        var next = StatementSitting()
        let fresh = next.add(again)
        #expect(fresh)
    }
}
