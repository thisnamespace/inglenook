@testable import InglenookCore
import Testing

/// Card numbers cut to their last four digits. Every number here is a published test number or an
/// invented look-alike, never a real card or account.
@Suite("Money: card numbers") struct CardNumberTests {
    @Test func testRangeNumbersPassTheCheck() {
        for number in ["4111111111111111", "5555555555554444", "378282246310005", "6011111111111117"] {
            #expect(CardNumber.isCardNumber(number), "\(number) should be a card number")
        }
        #expect(!CardNumber.isCardNumber("4111111111111112"))
        #expect(!CardNumber.isCardNumber("41111111111"))
        #expect(!CardNumber.isCardNumber("40000000000000000002"), "20 digits is too long")
        #expect(!CardNumber.isCardNumber("4111 1111 1111 1111"), "only digits")
    }

    @Test func lastFourOfANumberOnItsOwn() {
        #expect(CardNumber.lastFour("4111 1111 1111 1111") == "1111")
        #expect(CardNumber.lastFour("5555-5555-5555-4444") == "4444")
        #expect(CardNumber.lastFour(" 378282246310005 ") == "0005")
        #expect(CardNumber.lastFour("4111 1111 1111 1112") == nil)
        #expect(CardNumber.lastFour("Card 4111 1111 1111 1111") == nil)
    }

    @Test func redactsEveryCardInALine() {
        #expect(CardNumber.redact("PUFFIN CARD 4111 1111 1111 1111 CORNER SHOP")
                == "PUFFIN CARD card ending 1111 CORNER SHOP")
        #expect(CardNumber.redact("Refund to 5555-5555-5555-4444, then 3782 822463 10005")
                == "Refund to card ending 4444, then card ending 0005")
        #expect(CardNumber.redact("4111111111111111") == "card ending 1111")
    }

    @Test func aDateAfterTheCardIsLeftAlone() {
        #expect(CardNumber.redact("4111 1111 1111 1111 12 Jan") == "card ending 1111 12 Jan")
        #expect(CardNumber.redact("12 4111 1111 1111 1111") == "12 card ending 1111")
    }

    @Test func sortCodesAccountsAndIBANsAreNotCards() {
        for text in [
            "Sort code 12-34-56, account 12345678",
            "To 20-45-77 41526398",
            "IBAN GB82HRTH60161331926819",
            "IBAN GB29 HRTH 4051 6212 3450 00",
            "Ref 1234567890123",
            "Order 4111111111111111X",
            "Account 4111 1111 1111 1112"
        ] {
            #expect(CardNumber.redact(text) == text, "\(text) was changed")
            #expect(!CardNumber.contains(text))
        }
    }

    @Test func aMaskedNumberIsLeftAsItIs() {
        #expect(CardNumber.redact("CARD **** **** **** 1111") == "CARD **** **** **** 1111")
    }
}
